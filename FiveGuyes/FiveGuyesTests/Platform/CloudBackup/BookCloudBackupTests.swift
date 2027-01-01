//
//  BookCloudBackupTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("iCloud 백업: 기기 한 대")
@MainActor
struct BookCloudBackupTests {
    private let server = FakeBackupServer()

    // MARK: - 업로드와 복원

    @Test("백업을 쓰기 전부터 있던 책을 모두 올리고, 새로 설치한 기기에서 되찾는다")
    func existingBooks_areUploadedAndRestored() async throws {
        let books = (0..<25).map { CloudBackupFixture.book(title: "책 \($0)") }
        let oldPhone = try BackupTestDevice(server: server, books: books)
        await oldPhone.sync()

        let newPhone = try BackupTestDevice(server: server)
        await newPhone.sync()

        #expect(server.records.count == 25)
        let expected = Dictionary(uniqueKeysWithValues: try oldPhone.books().map { ($0.id, $0) })
        let restored = Dictionary(uniqueKeysWithValues: try newPhone.books().map { ($0.id, $0) })
        #expect(restored == expected)
        #expect(newPhone.libraryChangeCount == 1)
        #expect(newPhone.backup.status.libraryRevision == 1)
        #expect(newPhone.backup.status.lastBackupDate == oldPhone.backup.status.lastBackupDate)
        #expect(newPhone.backup.status.lastBackupDate != nil)
    }

    @Test("바뀐 것이 없으면 다시 켜도 올리지 않는다")
    func unchangedBooks_areNotUploadedAgain() async throws {
        let device = try BackupTestDevice(server: server, books: [CloudBackupFixture.book()])
        await device.sync()

        device.relaunch()
        await device.sync()

        #expect(server.savedCount == 1)
        #expect(device.engine.pendingIDs.isEmpty)
    }

    @Test("저장소가 다듬은 값 때문에 다음 실행에서 다시 올리지 않는다")
    func normalizedBook_isUploadedOnce() async throws {
        let device = try BackupTestDevice(server: server)
        // 목표 20쪽인 날 25쪽을 읽었다. 저장소는 이날 목표를 25쪽으로 바꿔 저장한다.
        try await device.repo.addBook(CloudBackupFixture.book())
        await device.sync()

        device.relaunch()
        await device.sync()

        #expect(server.savedCount == 1)
    }

    @Test("받은 책을 저장한 일은 다시 올리지 않는다")
    func restoredBooks_areNotUploadedBack() async throws {
        let book = CloudBackupFixture.book()
        try await BackupTestDevice(server: server, books: [book]).sync()
        let device = try BackupTestDevice(server: server)

        await device.sync()
        device.relaunch()
        await device.sync()

        #expect(server.savedCount == 1)
    }

    @Test("저장한 직후 앱이 꺼져 적지 못한 변경을 다음 실행에서 올린다")
    func changeMissedByLedger_isFoundOnLaunch() async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        try await device.localRepo.updateCompletionStatus(
            bookId: book.id,
            status: FGCompletionStatus(isCompleted: true, reviewAfterCompletion: "꺼지기 직전")
        )
        device.relaunch()
        await device.sync()

        #expect(try server.payload(of: book.id)?.review == "꺼지기 직전")
        #expect(device.entry(book.id)?.modifiedAt == device.now)
    }

    @Test("보내는 동안 다시 고친 내용도 이어서 올린다")
    func editWhileSending_isSentNext() async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        try await device.editReview(book.id, "첫 번째")
        try await device.engine.send(whileSending: {
            try await device.editReview(book.id, "두 번째")
        })
        #expect(try server.payload(of: book.id)?.review == "첫 번째")
        await device.sync()

        #expect(try server.payload(of: book.id)?.review == "두 번째")
        #expect(device.entry(book.id)?.needsUpload == false)
    }

    // MARK: - 삭제

    @Test("iCloud를 쓸 수 없을 때 지운 책은 나중에 되살아나지 않는다", arguments: [true, false])
    func deletionWhileOffline_isNotRestored(turnsBackupOff: Bool) async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        if turnsBackupOff { device.backup.setEnabled(false) } else { device.engine.stop() }
        try await device.repo.deleteBook(by: book.id)
        device.relaunch()
        if turnsBackupOff { device.backup.setEnabled(true) }
        await device.sync()

        #expect(try device.books().isEmpty)
        #expect(server.records.isEmpty)
        #expect(device.ledgerStore.ledger.deletedIDs.isEmpty)
    }

    @Test("서버에 알리지 못한 삭제는 같은 계정으로 다시 로그인하면 보내고, 다른 계정에는 보내지 않는다", arguments: [true, false])
    func unsentDeletion_isSentOnlyToSameAccount(returnsToSameAccount: Bool) async throws {
        // 다른 계정에도 같은 책이 백업되어 있다.
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        device.engine.emit(.signedOut)
        try await device.repo.deleteBook(by: book.id)
        device.engine.switchAccount(to: returnsToSameAccount ? FakeBackupEngine.accountID : "다른 계정")
        await device.sync()

        #expect(server.records.isEmpty == returnsToSameAccount)
        #expect(try device.books().isEmpty == returnsToSameAccount)
        #expect(device.ledgerStore.ledger.deletedIDs.isEmpty)
    }

    @Test("처음 로그인하기 전에 지운 책은 그 계정의 백업에서 지우지 않는다")
    func deletionBeforeFirstSignIn_isNotSent() async throws {
        let book = CloudBackupFixture.book()
        _ = server.save(try CloudBackupFixture.record(for: book, modifiedAt: nil))
        let device = try BackupTestDevice(server: server, books: [book])

        try await device.repo.deleteBook(by: book.id)
        await device.sync()

        #expect(server.records[book.id] != nil)
        #expect(try device.book(book.id) != nil)
    }

    @Test("지우지 못한 책은 서버에서도 지우지 않는다")
    func failedDeletion_isCancelled() async throws {
        let device = try BackupTestDevice(server: server, books: [CloudBackupFixture.book()])
        await device.sync()
        let missingID = UUID()

        await #expect(throws: (any Error).self) {
            try await device.repo.deleteBook(by: missingID)
        }

        #expect(device.ledgerStore.ledger.deletedIDs.isEmpty)
    }

    @Test("지운 적 없는 책이 저장소에서 사라졌으면 서버에서 지우지 않고 되찾는다")
    func bookMissingFromStore_isRestored() async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        try await device.localRepo.deleteBook(by: book.id)
        device.relaunch()
        await device.sync()

        #expect(try device.books().map(\.id) == [book.id])
        #expect(server.records.count == 1)
    }

    // MARK: - 계정과 zone

    @Test("로그아웃하거나 백업을 꺼도 기기의 책은 그대로다")
    func signOutAndTurnOff_keepBooks() async throws {
        let device = try BackupTestDevice(server: server, books: [CloudBackupFixture.book()])
        await device.sync()

        device.engine.emit(.signedOut)
        #expect(device.backup.status.problem == .accountUnavailable)
        device.backup.setEnabled(false)

        #expect(try device.books().count == 1)
        #expect(server.records.count == 1)
        #expect(device.backup.status.problem == nil)
        #expect(!device.engine.isRunning)
    }

    @Test("다른 계정으로 바꾸면 기기의 책과 새 계정의 책을 합친다")
    func switchAccount_mergesBooks() async throws {
        let mine = CloudBackupFixture.book(title: "기기 책")
        let device = try BackupTestDevice(server: server, books: [mine])
        await device.sync()

        let other = CloudBackupFixture.book(title: "새 계정 책")
        server.removeAll()
        _ = server.save(try CloudBackupFixture.record(for: other, modifiedAt: nil))
        device.engine.switchAccount()
        await device.sync()

        #expect(Set(try device.books().map(\.id)) == [mine.id, other.id])
        #expect(Set(server.records.keys) == [mine.id, other.id])
    }

    @Test("사용자가 iCloud 설정에서 백업을 지우면 백업을 끄고 기기의 책은 남긴다", arguments: [true, false])
    func purgedZone_turnsBackupOff(isFoundWhileSending: Bool) async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()

        server.removeAll()
        if isFoundWhileSending {
            server.isZonePurged = true
            try await device.editReview(book.id, "수정")
            await device.engine.send()
        } else {
            device.engine.emit(.zoneDeleted(isPurged: true))
        }
        device.relaunch()
        await device.sync()

        #expect(!device.backup.status.isEnabled)
        #expect(server.records.isEmpty)
        #expect(try device.books().count == 1)
    }

    @Test("암호화 초기화처럼 다른 이유로 zone이 없어지면 기기의 책을 다시 올린다")
    func deletedZone_isRebuilt() async throws {
        let device = try BackupTestDevice(server: server, books: [CloudBackupFixture.book(), CloudBackupFixture.book()])
        await device.sync()
        let createZoneCount = device.engine.createZoneCount

        server.removeAll()
        device.engine.emit(.zoneDeleted(isPurged: false))
        await device.sync()

        #expect(device.engine.createZoneCount == createZoneCount + 1)
        #expect(server.records.count == 2)
        #expect(device.backup.status.isEnabled)
    }

    // MARK: - 앱보다 새 버전, 읽을 수 없는 백업

    @Test("앱보다 새 버전의 백업은 받지도 덮지도 않는다")
    func newerVersion_isNotOverwritten() async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()
        var newer = try CloudBackupFixture.record(for: book, modifiedAt: .distantFuture, version: 99)
        newer.systemFields = nil
        let saved = server.save(newer)

        await device.sync()
        try await device.editReview(book.id, "예전 앱에서 고침")
        device.relaunch()
        await device.sync()

        #expect(server.records[book.id] == saved)
        #expect(try device.book(book.id)?.completionStatus.reviewAfterCompletion == "예전 앱에서 고침")
    }

    @Test("읽을 수 없는 백업은 기기의 책으로 고쳐 올린다")
    func unreadablePayload_isRepaired() async throws {
        let book = CloudBackupFixture.book()
        let device = try BackupTestDevice(server: server, books: [book])
        await device.sync()
        _ = server.save(
            BookBackupRecord(bookID: book.id, payload: Data("{".utf8), payloadVersion: 1, modifiedAt: .distantFuture)
        )

        await device.sync()

        let repaired = try #require(try server.payload(of: book.id))
        #expect(repaired == BookBackupPayload(book: try #require(try device.book(book.id))))
    }

    // MARK: - 화면에 보여 줄 상태

    @Test("저장 공간이 부족하면 알리고, 공간이 생기면 남은 기록을 올린다")
    func storageFull_isReportedAndRetried() async throws {
        server.isFull = true
        let device = try BackupTestDevice(server: server, books: [CloudBackupFixture.book()])
        await device.sync()
        #expect(device.backup.status.problem == .storageFull)

        server.isFull = false
        await device.sync()

        #expect(device.backup.status.problem == nil)
        #expect(device.backup.status.lastBackupDate != nil)
        #expect(server.records.count == 1)
    }

    @Test("처음 가져오는 동안만 복원 중으로 보이고, 실패해도 끝난다")
    func restoringStatus_endsEvenOnFailure() async throws {
        let device = try BackupTestDevice(server: server)
        var statuses = device.backup.statusUpdates().makeAsyncIterator()
        #expect(await statuses.next()?.isRestoring == false)

        device.engine.fetchError = URLError(.notConnectedToInternet)
        await device.backup.refresh()

        #expect(!device.backup.status.isRestoring)
        #expect(!device.ledgerStore.ledger.hasCompletedInitialFetch)
    }

    @Test("서울에서 백업한 책을 시간대가 다른 기기에서 복원해도 기록의 날짜가 그대로이고 다시 올리지 않는다")
    func restoreInAnotherTimeZone_keepsRecordDates() async throws {
        // 서울에서 1월 1일 오전에 읽은 시각은 뉴욕 시간대의 기기에서 12월 31일 저녁이다.
        let lastReadDate = Calendar.app.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20))
        let original = CloudBackupFixture.book()
        let book = FGUserBook(
            id: original.id,
            bookMetaData: original.bookMetaData,
            userSettings: original.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: original.readingProgress.dailyReadingRecords,
                lastReadDate: lastReadDate,
                lastReadPage: original.readingProgress.lastReadPage
            ),
            completionStatus: original.completionStatus
        )
        let server = FakeBackupServer()
        _ = server.save(try CloudBackupFixture.record(for: book, modifiedAt: Date(timeIntervalSince1970: 1_798_800_000)))

        let device = try BackupTestDevice(server: server)
        await device.sync()
        device.relaunch()
        await device.sync()

        let restoredRecords = try #require(try device.book(book.id)).readingProgress.dailyReadingRecords
        #expect(restoredRecords.mapValues(\.pagesRead) == ["2027-01-01": 25, "2027-01-02": 0])
        #expect(server.savedCount == 1)
    }

    @Test("컨테이너 이름이 비어 있는 빌드에서는 CloudKit을 부르지 않는다")
    func missingContainer_disablesBackup() {
        // 테스트 번들의 Info.plist에는 컨테이너 이름이 없다.
        #expect(CloudKitBookBackupEngine(bundle: Bundle(for: FakeBackupEngine.self)) == nil)
        #expect(!UnsupportedCloudBackup().status.isSupported)
    }

    @Test("장부 파일을 저장하고 다시 읽는다. 망가진 파일은 빈 장부로 본다")
    func ledgerFile_roundTripAndCorruption() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)/ledger.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = BookBackupLedgerFile(url: url)
        #expect(file.load() == BookBackupLedger())

        var ledger = BookBackupLedger()
        try ledger.recordChange(of: CloudBackupFixture.book(), isNew: true, now: Date())
        ledger.recordDeletion(of: UUID())
        ledger.engineState = Data([1, 2])
        try file.save(ledger)
        #expect(file.load() == ledger)

        try Data("{".utf8).write(to: url)
        #expect(file.load() == BookBackupLedger())
    }
}
