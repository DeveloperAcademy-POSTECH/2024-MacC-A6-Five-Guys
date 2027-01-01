//
//  BookCloudBackupBackgroundTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("iCloud 백업: 앱이 뒤로 갈 때")
@MainActor
struct BookCloudBackupBackgroundTests {
    enum Obstacle: CaseIterable {
        case backupOff, signedOut, signedOutUnnoticed, offline
    }

    private let server = FakeBackupServer()
    private let book = CloudBackupFixture.book()

    @Test("올리지 못한 수정이 있으면 시간을 받아 올리고 반납한다", arguments: [true, false])
    func unsentEdit_isUploaded(isEditedInBackground: Bool) async throws {
        let device = try await makeSyncedDevice()
        device.engine.whileSyncing = {
            #expect(device.backgroundTime.isHeld)
            await device.engine.send()
        }

        device.backgroundTime.isInBackground = isEditedInBackground
        try await device.editReview(book.id, "나가는 순간")
        device.backgroundTime.isInBackground = true
        await device.backup.uploadBeforeSuspension()

        #expect(try server.payload(of: book.id)?.review == "나가는 순간")
        #expect(device.backgroundTime.beginCount == 1)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("뒤에서 지운 책도 서버에서 지우고 시간을 반납한다")
    func deletionInBackground_isSent() async throws {
        let device = try await makeSyncedDevice()
        device.engine.whileSyncing = { await device.engine.send() }

        device.backgroundTime.isInBackground = true
        try await device.repo.deleteBook(by: book.id)
        await device.backup.uploadBeforeSuspension()

        #expect(server.records.isEmpty)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("올릴 것이 없으면 시간을 요청하지 않는다")
    func nothingToUpload_doesNotRequestTime() async throws {
        let device = try await makeSyncedDevice()

        device.backgroundTime.isInBackground = true
        await device.backup.uploadBeforeSuspension()

        #expect(device.backgroundTime.beginCount == 0)
    }

    @Test("앱이 앞에 있을 때 고치면 시간을 요청하지 않는다")
    func editInForeground_doesNotRequestTime() async throws {
        let device = try await makeSyncedDevice()

        try await device.editReview(book.id, "앞에서")

        #expect(device.backgroundTime.beginCount == 0)
    }

    @Test("올릴 수 없으면 시간을 잡고 있지 않는다", arguments: Obstacle.allCases)
    func unavailable_doesNotHoldTime(obstacle: Obstacle) async throws {
        let device = try await makeSyncedDevice()
        switch obstacle {
        case .backupOff:
            device.backup.setEnabled(false)
        case .signedOut:
            device.engine.emit(.signedOut)
        case .signedOutUnnoticed:
            device.engine.isAvailable = false
        case .offline:
            device.engine.fetchError = URLError(.notConnectedToInternet)
        }

        try await device.editReview(book.id, "올리지 못함")
        device.backgroundTime.isInBackground = true
        await device.backup.uploadBeforeSuspension()

        #expect(!device.backgroundTime.isHeld)
        // 이미 아는 이유면 요청하지도 않는다.
        let isKnown = obstacle == .backupOff || obstacle == .signedOut
        #expect(device.backgroundTime.beginCount == (isKnown ? 0 : 1))
        #expect(device.entry(book.id)?.needsUpload == true)
    }

    @Test("올리는 동안 다시 고치면 그 내용까지 올린 뒤 반납한다")
    func editDuringUpload_isAlsoUploaded() async throws {
        let device = try await makeSyncedDevice()
        var hasEditedAgain = false
        device.engine.whileSyncing = {
            await device.engine.send()
            guard !hasEditedAgain else { return }
            hasEditedAgain = true
            try await device.editReview(book.id, "두 번째")
        }

        device.backgroundTime.isInBackground = true
        try await device.editReview(book.id, "첫 번째")
        await device.backup.uploadBeforeSuspension()

        #expect(try server.payload(of: book.id)?.review == "두 번째")
        #expect(device.backgroundTime.beginCount == 1)
        #expect(!device.backgroundTime.isHeld)
    }

    @Test("시간이 다 되면 올리기가 끝나지 않아도 반납하고, 다음에 뒤로 갈 때 다시 요청한다", .timeLimit(.minutes(1)))
    func expiration_releasesTime() async throws {
        let device = try await makeSyncedDevice()
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        device.engine.whileSyncing = {
            device.backgroundTime.expire()
            for await _ in gate {}
            await device.engine.send()
        }

        device.backgroundTime.isInBackground = true
        try await device.editReview(book.id, "오래 걸림")
        while device.backgroundTime.isHeld { await Task.yield() }
        #expect(device.entry(book.id)?.needsUpload == true)

        try await device.editReview(book.id, "다시 나감")
        #expect(device.backgroundTime.beginCount == 2)
        #expect(device.backgroundTime.isHeld)
        device.engine.whileSyncing = { await device.engine.send() }
        openGate.finish()
        await device.backup.uploadBeforeSuspension()

        #expect(try server.payload(of: book.id)?.review == "다시 나감")
        #expect(!device.backgroundTime.isHeld)
    }

    private func makeSyncedDevice() async throws -> BackupTestDevice {
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()
        return device
    }
}
