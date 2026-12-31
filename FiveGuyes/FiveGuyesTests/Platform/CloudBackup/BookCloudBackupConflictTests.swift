//
//  BookCloudBackupConflictTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("iCloud 백업: 두 기기")
@MainActor
struct BookCloudBackupConflictTests {
    private let server = FakeBackupServer()
    private let book = CloudBackupFixture.book()

    /// 같은 책을 가진 두 기기
    private func makeDevices() async throws -> (phone: BackupTestDevice, pad: BackupTestDevice) {
        let phone = try BackupTestDevice(server: server, books: [book])
        await phone.sync()
        let pad = try BackupTestDevice(server: server)
        await pad.sync()
        return (phone, pad)
    }

    @Test("늦게 고친 쪽이 남는다. 먼저 올렸는지는 상관없다", arguments: [true, false])
    func laterEditWins(laterDeviceSyncsFirst: Bool) async throws {
        let (phone, pad) = try await makeDevices()
        phone.now += 10
        pad.now += 20
        try await phone.editReview(book.id, "먼저")
        try await pad.editReview(book.id, "나중")

        for device in laterDeviceSyncsFirst ? [pad, phone, pad] : [phone, pad, phone] {
            await device.sync()
        }

        #expect(try phone.book(book.id)?.completionStatus.reviewAfterCompletion == "나중")
        #expect(try pad.book(book.id)?.completionStatus.reviewAfterCompletion == "나중")
        #expect(try server.payload(of: book.id)?.review == "나중")
    }

    @Test("가져오지 않고 바로 보내다 충돌해도 늦게 고친 쪽이 남는다", arguments: [true, false])
    func conflictOnSend_laterEditWins(isLocalLater: Bool) async throws {
        let (phone, pad) = try await makeDevices()
        phone.now += isLocalLater ? 20 : 10
        pad.now += isLocalLater ? 10 : 20
        try await pad.editReview(book.id, "패드")
        await pad.sync()
        try await phone.editReview(book.id, "폰")

        await phone.engine.send()
        await phone.engine.send()

        #expect(try server.payload(of: book.id)?.review == (isLocalLater ? "폰" : "패드"))
        #expect(try phone.book(book.id)?.completionStatus.reviewAfterCompletion == (isLocalLater ? "폰" : "패드"))
    }

    @Test("언제 고쳤는지 모르는 예전 책은 서버의 책을 덮지 않는다")
    func unknownModifiedDate_respectsServer() async throws {
        let edited = CloudBackupFixture.book(id: book.id, review: "서버의 새 기록")
        _ = server.save(try CloudBackupFixture.record(for: edited, modifiedAt: Date(timeIntervalSince1970: 1)))
        let device = try BackupTestDevice(server: server, books: [book])

        await device.sync()

        #expect(try device.book(book.id)?.completionStatus.reviewAfterCompletion == "서버의 새 기록")
        #expect(server.savedCount == 1)
    }

    @Test("오래 안 쓴 기기를 열어 목표만 다시 나눠도 다른 기기의 새 기록을 덮지 않는다")
    func redistribution_doesNotBeatNewerRecord() async throws {
        let (phone, pad) = try await makeDevices()
        pad.now += 10
        try await pad.editReview(book.id, "새 기록")
        await pad.sync()

        phone.now += 1_000
        try await phone.repo.updateBook(CloudBackupFixture.redistributed(book, targetPages: 77))
        await phone.sync()

        #expect(try server.payload(of: book.id)?.review == "새 기록")
        #expect(try phone.book(book.id)?.completionStatus.reviewAfterCompletion == "새 기록")
    }

    @Test("두 기기가 받은 책의 목표를 서로 다르게 나눠도 올리기를 되풀이하지 않는다")
    func redistribution_doesNotPingPong() async throws {
        let (phone, pad) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "기록")
        await phone.sync()
        let savedCount = server.savedCount

        for round in 0..<3 {
            await pad.sync()
            let padBook = try #require(try pad.book(book.id))
            try await pad.repo.updateBook(CloudBackupFixture.redistributed(padBook, targetPages: 40 + round, timeZoneID: "Europe/Paris"))
            await pad.sync()
            await phone.sync()
        }

        #expect(server.savedCount == savedCount)
    }

    @Test("다른 기기에서 지운 책은 지우고, 받은 기기가 목표만 다시 나눈 책도 지운다")
    func remoteDeletion_deletesBook() async throws {
        let (phone, pad) = try await makeDevices()
        try await pad.repo.updateBook(CloudBackupFixture.redistributed(book, targetPages: 50))

        try await phone.repo.deleteBook(by: book.id)
        await phone.sync()
        await pad.sync()

        #expect(try pad.books().isEmpty)
        #expect(server.records.isEmpty)
        #expect(pad.libraryChangeCount == 2)
    }

    @Test("다른 기기에서 지웠어도 아직 올리지 못한 수정이 있으면 남기고 다시 올린다", arguments: [true, false])
    func remoteDeletion_keepsUnsentEdit(sendsBeforeFetch: Bool) async throws {
        let (phone, pad) = try await makeDevices()
        try await phone.repo.deleteBook(by: book.id)
        await phone.sync()

        try await pad.editReview(book.id, "지우기 전에 고침")
        if sendsBeforeFetch { await pad.engine.send() }
        await pad.sync()
        await phone.sync()

        #expect(try pad.book(book.id)?.completionStatus.reviewAfterCompletion == "지우기 전에 고침")
        #expect(try phone.book(book.id)?.completionStatus.reviewAfterCompletion == "지우기 전에 고침")
    }

    @Test("받은 기록을 저장한 직후 앱이 꺼져도, 다시 켤 때 그 기록을 방금 고친 것으로 보지 않는다")
    func crashWhileApplying_doesNotBeatNewerEdit() async throws {
        let (phone, pad) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "먼저")
        await phone.sync()
        pad.ledgerStore.stopsWhileApplying = true
        await pad.sync()
        #expect(try pad.book(book.id)?.completionStatus.reviewAfterCompletion == "먼저")

        phone.now += 10
        try await phone.editReview(book.id, "나중")
        await phone.sync()
        pad.now += 1000
        pad.ledgerStore.stopsWhileApplying = false
        pad.relaunch()
        await pad.sync()

        #expect(try pad.book(book.id)?.completionStatus.reviewAfterCompletion == "나중")
        #expect(try server.payload(of: book.id)?.review == "나중")
    }

    @Test("보내는 동안 고쳤다가 되돌린 책도 마지막에 고친 시각으로 다시 올린다")
    func revertWhileSending_keepsLatestModifiedDate() async throws {
        let (phone, _) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "처음")
        try await phone.engine.send(whileSending: {
            phone.now += 10
            try await phone.editReview(book.id, "바꿈")
            try await phone.editReview(book.id, "처음")
        })
        await phone.sync()

        #expect(server.records[book.id]?.modifiedAt == phone.entry(book.id)?.modifiedAt)
        #expect(try #require(server.records[book.id]?.modifiedAt) >= phone.now)
    }

    @Test("보낼 묶음을 만드는 동안 고친 책은 이어서 다시 보낸다")
    func editWhileBatching_isSentNext() async throws {
        let (phone, _) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "처음")
        try await phone.engine.send(whileBatching: {
            phone.now += 10
            try await phone.editReview(book.id, "바꿈")
        })
        await phone.engine.send()

        #expect(try server.payload(of: book.id)?.review == "바꿈")
        #expect(phone.engine.pendingIDs.isEmpty)
    }

    @Test("백업이 알지 못한 수정도 서버의 이전 기록으로 덮지 않는다")
    func untrackedEdit_isNotOverwrittenByOlderRecord() async throws {
        let (phone, pad) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "이전")
        await phone.sync()
        pad.now += 20
        try await editWithoutTracking(pad, review: "놓친 수정")

        await pad.sync()

        #expect(try pad.book(book.id)?.completionStatus.reviewAfterCompletion == "놓친 수정")
        #expect(try server.payload(of: book.id)?.review == "놓친 수정")
    }

    @Test("장부가 모르는 내용을 올려도 같은 책을 되풀이해 올리지 않는다")
    func untrackedEditWhilePending_isSentOnce() async throws {
        let (phone, _) = try await makeDevices()
        try await phone.editReview(book.id, "대기")
        try await editWithoutTracking(phone, review: "놓친 수정")
        let savedCount = server.savedCount

        for _ in 0..<3 { await phone.engine.send() }

        #expect(server.savedCount == savedCount + 1)
        #expect(phone.engine.pendingIDs.isEmpty)
    }

    @Test("보내는 동안 고친 뒤 지운 책은 이어서 서버에서도 지운다")
    func editThenDeleteWhileSending_deletesNext() async throws {
        let (phone, _) = try await makeDevices()
        phone.now += 10
        try await phone.editReview(book.id, "처음")
        try await phone.engine.send(whileSending: {
            phone.now += 10
            try await phone.editReview(book.id, "바꿈")
            try await phone.repo.deleteBook(by: book.id)
        })
        await phone.engine.send()

        #expect(server.records[book.id] == nil)
    }

    private func editWithoutTracking(_ device: BackupTestDevice, review: String) async throws {
        try await device.localRepo.updateCompletionStatus(
            bookId: book.id,
            status: FGCompletionStatus(isCompleted: true, reviewAfterCompletion: review)
        )
    }

    @Test("사용자가 고친 시각은 저장하자마자 장부에 적는다")
    func userEdit_isRecordedImmediately() async throws {
        let (phone, _) = try await makeDevices()
        phone.now += 10

        try await phone.editReview(book.id, "소감")

        #expect(phone.entry(book.id)?.modifiedAt == phone.now)
    }

    @Test("로그아웃한 사이 다른 기기에서 지운 책은 다시 로그인하면 남고, 다시 올라간다")
    func remoteDeletionWhileSignedOut_restoresBook() async throws {
        let (phone, pad) = try await makeDevices()
        phone.engine.emit(.signedOut)
        try await pad.repo.deleteBook(by: book.id)
        await pad.sync()
        #expect(server.records[book.id] == nil)

        phone.engine.switchAccount()
        await phone.sync()

        #expect(try phone.book(book.id) != nil)
        #expect(server.records[book.id] != nil)
    }

    @Test("지운 표시가 남아 있으면 다른 기기가 고친 책이 와도 되살리지 않는다")
    func localDeletion_beatsRemoteEdit() async throws {
        let (phone, pad) = try await makeDevices()
        try await phone.repo.deleteBook(by: book.id)
        pad.now += 10
        try await pad.editReview(book.id, "패드 수정")
        await pad.sync()

        await phone.sync()
        await pad.sync()

        #expect(try phone.books().isEmpty)
        #expect(try pad.books().isEmpty)
    }

    @Test("한 기기에서 기록하고 다른 기기에서 이어 고쳐도 모든 변경이 오간다")
    func alternatingEdits_converge() async throws {
        let (phone, pad) = try await makeDevices()

        for round in 1...4 {
            let device = round.isMultiple(of: 2) ? phone : pad
            device.now += Double(round)
            try await device.editReview(book.id, "\(round)번째")
            await device.sync()
            await (device === phone ? pad : phone).sync()
        }

        #expect(try phone.book(book.id) == pad.book(book.id))
        #expect(try phone.book(book.id)?.completionStatus.reviewAfterCompletion == "4번째")
    }
}
