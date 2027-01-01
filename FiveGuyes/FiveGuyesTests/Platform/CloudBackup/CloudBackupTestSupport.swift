//
//  CloudBackupTestSupport.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import SwiftData

/// 메모리에만 있는 가짜 iCloud. 실제 CloudKit은 부르지 않는다.
@MainActor
final class FakeBackupServer {
    private(set) var records: [UUID: BookBackupRecord] = [:]
    private(set) var savedCount = 0
    var isZonePurged = false
    var isFull = false
    private var log: [UUID] = []

    var sequence: Int { log.count }

    func changes(since sequence: Int) -> (records: [BookBackupRecord], deletedIDs: [UUID]) {
        let ids = Set(log.dropFirst(sequence))
        // 처음부터 가져오면 서버는 이미 지워진 책을 알려 주지 않는다.
        return (ids.compactMap { records[$0] }, sequence == 0 ? [] : ids.filter { records[$0] == nil })
    }

    func save(_ record: BookBackupRecord) -> BookBackupRecord {
        var saved = record
        savedCount += 1
        saved.systemFields = Data("v\(savedCount)".utf8)
        saved.savedAt = Date(timeIntervalSince1970: 1_800_000_000 + Double(savedCount))
        records[record.bookID] = saved
        log.append(record.bookID)
        return saved
    }

    func delete(_ id: UUID) {
        records[id] = nil
        log.append(id)
    }

    /// iCloud 데이터가 통째로 없어진 상태
    func removeAll() {
        records = [:]
        log = []
    }

    func payload(of id: UUID) throws -> BookBackupPayload? {
        try records[id].map { try JSONDecoder().decode(BookBackupPayload.self, from: $0.payload) }
    }
}

/// `CKSyncEngine`처럼 처음 시작하면 로그인 이벤트를 먼저 보내고, 보낼 목록을 책마다 하나씩 갖는다.
@MainActor
final class FakeBackupEngine: BookBackupEngine {
    private enum Pending { case save, delete }

    let server: FakeBackupServer
    var isAvailable = true
    var fetchError: Error?
    /// 가져온 뒤 `syncNow()`가 끝나기 전에 할 일
    var whileSyncing: (() async throws -> Void)?
    /// 계정을 확인해 답을 정한 뒤 돌려주기 전에 할 일
    var whileCheckingAccount: (() async -> Void)?
    private(set) var isRunning = false
    private(set) var createZoneCount = 0
    private(set) var stopCount = 0
    private var isSending = false
    private weak var handler: (any BookBackupEngineHandling)?
    private var pending: [UUID: Pending] = [:]
    private var sequence = 0
    private var needsSignIn = false

    static let accountID = "내 계정"

    init(server: FakeBackupServer) {
        self.server = server
    }

    var pendingIDs: Set<UUID> { Set(pending.keys) }

    func start(state: Data?, handler: any BookBackupEngineHandling) {
        self.handler = handler
        isRunning = true
        pending = [:]
        sequence = state.flatMap { Int(String(bytes: $0, encoding: .utf8) ?? "") } ?? 0
        needsSignIn = state == nil
    }

    func stop() {
        stopCount += 1
        isRunning = false
        handler = nil
    }

    func createZone() {
        createZoneCount += 1
    }

    func enqueue(saving: [UUID], deleting: [UUID]) {
        guard isRunning else { return }
        saving.forEach { pending[$0] = .save }
        deleting.forEach { pending[$0] = .delete }
    }

    func isAccountAvailable() async -> Bool {
        let answer = isAvailable
        await whileCheckingAccount?()
        return answer
    }

    /// 가져오기만 한다. 보내는 시점은 테스트가 `send()`로 정한다.
    func syncNow() async throws {
        guard isRunning else { return }
        if let fetchError { throw fetchError }
        signInIfNeeded()
        let changes = server.changes(since: sequence)
        if !changes.records.isEmpty || !changes.deletedIDs.isEmpty {
            handler?.handle(.fetched(records: changes.records, deletedIDs: changes.deletedIDs))
        }
        sequence = server.sequence
        handler?.handle(.stateUpdated(Data("\(sequence)".utf8)))
        try await whileSyncing?()
    }

    func finishSending() async -> Bool {
        while isSending { await Task.yield() }
        return isRunning
    }

    /// 대기 중인 변경을 한 번 보낸다.
    func send() async {
        try? await send(whileBatching: {})
    }

    /// - Parameters:
    ///   - whileBatching: 보낼 내용을 넘긴 뒤 대기 목록을 비우기 전에 할 일
    ///   - whileSending: 서버에 저장된 뒤 결과를 받기 전에 할 일
    func send(
        whileBatching: () async throws -> Void = {},
        whileSending: () async throws -> Void = {}
    ) async throws {
        guard isRunning else { return }
        signInIfNeeded()
        var saved: [BookBackupRecord] = []
        var deletedIDs: [UUID] = []
        var failures: [UUID: BookBackupEngineEvent.SaveFailure] = [:]

        let changes = pending
        for (id, change) in changes {
            switch change {
            case .delete:
                guard handler?.shouldDelete(id: id) == true else { continue }
                server.delete(id)
                deletedIDs.append(id)
            case .save:
                guard let record = handler?.recordToSave(id: id) else { continue }
                if server.isZonePurged {
                    failures[id] = .zonePurged
                } else if server.isFull {
                    failures[id] = .storageFull
                } else if let current = server.records[id], current.systemFields != record.systemFields {
                    failures[id] = .conflict(current)
                } else if server.records[id] == nil, record.systemFields != nil {
                    failures[id] = .recordMissing
                } else {
                    saved.append(server.save(record))
                }
            }
        }
        try await whileBatching()
        pending = [:]
        guard !changes.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        try await whileSending()
        handler?.handle(.sent(saved: saved, deletedIDs: deletedIDs, failures: failures))
    }

    func emit(_ event: BookBackupEngineEvent) {
        handler?.handle(event)
    }

    /// 다른 계정으로 바꾼다. 엔진은 대기 목록과 가져온 위치를 비운다.
    func switchAccount(to accountID: String = "다른 계정") {
        pending = [:]
        sequence = 0
        handler?.handle(.accountChanged(accountID: accountID))
    }

    private func signInIfNeeded() {
        guard needsSignIn else { return }
        needsSignIn = false
        switchAccount(to: Self.accountID)
    }
}

@MainActor
final class InMemoryBackupLedgerStore: BookBackupLedgerStoring {
    var ledger = BookBackupLedger()
    /// true면 받은 책을 저장하려는 순간까지만 적는다. 책을 저장한 직후 앱이 꺼진 것과 같다.
    var stopsWhileApplying = false

    func load() -> BookBackupLedger { ledger }

    func save(_ ledger: BookBackupLedger) {
        if stopsWhileApplying, !self.ledger.applyingIDs.isEmpty { return }
        self.ledger = ledger
    }
}

/// iOS가 주는 실행 시간. 반납하지 않은 시간이 있으면 `isHeld`가 true다.
@MainActor
final class FakeBackgroundTime: BackgroundTimeProviding {
    var isInBackground = false
    private(set) var beginCount = 0
    private var heldRequests: Set<Int> = []
    private var onExpiration: (@MainActor () -> Void)?

    var isHeld: Bool { !heldRequests.isEmpty }

    func begin(onExpiration: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        beginCount += 1
        let request = beginCount
        heldRequests.insert(request)
        self.onExpiration = onExpiration
        return { self.heldRequests.remove(request) }
    }

    func expire() {
        heldRequests = []
        onExpiration?()
    }

    func waitUntilReturned() async {
        while isHeld, !Task.isCancelled { await Task.yield() }
    }
}

final class CloudBackupSettingsStoreStub: CloudBackupSettingsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var isEnabled = true

    func fetchCloudBackupEnabled() -> Bool { lock.withLock { isEnabled } }
    func saveCloudBackupEnabled(_ isEnabled: Bool) { lock.withLock { self.isEnabled = isEnabled } }
}

/// 저장소와 장부를 따로 가진 기기 한 대. `relaunch()`는 앱을 다시 켠 것과 같다.
@MainActor
final class BackupTestDevice {
    let container: ModelContainer
    let localRepo: SwiftDataBookRepo
    let ledgerStore = InMemoryBackupLedgerStore()
    let settingsStore = CloudBackupSettingsStoreStub()
    let backgroundTime = FakeBackgroundTime()
    let server: FakeBackupServer
    var now: Date
    private(set) var engine: FakeBackupEngine
    private(set) var backup: BookCloudBackup
    private(set) var repo: BackupTrackingBookRepo
    private(set) var libraryChangeCount = 0

    init(server: FakeBackupServer, now: Date = Date(timeIntervalSince1970: 1_800_000_000), books: [FGUserBook] = []) throws {
        let schema = Schema([UserBookSchemaV2.UserBookV2.self])
        container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        guard let userDefaults = UserDefaults(suiteName: "BackupTestDevice.\(UUID().uuidString)") else {
            fatalError("Failed to create UserDefaults suite")
        }
        localRepo = SwiftDataBookRepo(
            modelContainer: container,
            migrationUserDefaults: userDefaults,
            migrationCompletionKey: "migration"
        )
        _ = try localRepo.applyBackup(saving: books, deleting: [])
        self.server = server
        self.now = now
        engine = FakeBackupEngine(server: server)
        backup = BookCloudBackup(
            engine: engine,
            repo: localRepo,
            ledgerStore: ledgerStore,
            settingsStore: settingsStore,
            backgroundTime: backgroundTime
        )
        repo = BackupTrackingBookRepo(base: localRepo, tracker: backup)
        relaunch()
    }

    func relaunch() {
        engine.stop()
        engine = FakeBackupEngine(server: server)
        backup = BookCloudBackup(
            engine: engine,
            repo: localRepo,
            ledgerStore: ledgerStore,
            settingsStore: settingsStore,
            backgroundTime: backgroundTime,
            now: { [weak self] in self?.now ?? Date() }
        )
        backup.onLibraryChange = { [weak self] in self?.libraryChangeCount += 1 }
        repo = BackupTrackingBookRepo(base: localRepo, tracker: backup)
        backup.start()
    }

    /// 가져온 뒤 보낸다. 충돌로 다시 보낼 것이 생기므로 두 번 한다.
    func sync() async {
        for _ in 0..<2 {
            await backup.refresh()
            await engine.send()
        }
        // 모아서 저장하는 장부가 저장될 때까지 기다린다.
        await Task.yield()
    }

    func books() throws -> [FGUserBook] {
        try localRepo.allBooks()
    }

    func book(_ id: UUID) throws -> FGUserBook? {
        try localRepo.book(id: id)
    }

    func entry(_ id: UUID) -> BookBackupLedger.Entry? {
        ledgerStore.ledger.entries[id]
    }

    /// 소감을 고친다. 사용자가 책을 고치는 가장 짧은 방법이다.
    func editReview(_ id: UUID, _ review: String) async throws {
        try await repo.updateCompletionStatus(
            bookId: id,
            status: FGCompletionStatus(isCompleted: true, reviewAfterCompletion: review)
        )
    }
}

enum CloudBackupFixture {
    static func book(id: UUID = UUID(), title: String = "백업 책", review: String = "") -> FGUserBook {
        FGUserBook(
            id: id,
            bookMetaData: FGBookMetaData(
                title: title,
                author: "작가",
                coverImageURL: "https://example.com/cover.jpg",
                isbn13: "9781234567890",
                totalPages: 320
            ),
            userSettings: FGUserSetting(
                startPage: 5,
                targetEndPage: 300,
                startDateKey: key("2027-01-01"),
                targetEndDateKey: key("2027-01-31"),
                excludedReadingDayKeys: [key("2027-01-10"), key("2027-01-03")]
            ),
            readingProgress: FGReadingProgress(
                dailyReadingRecords: [
                    "2027-01-01": ReadingRecord(targetPages: 20, pagesRead: 25, timeZoneID: "Asia/Seoul"),
                    "2027-01-02": ReadingRecord(targetPages: 35, pagesRead: 0, timeZoneID: "America/New_York")
                ],
                lastReadDate: Date(timeIntervalSince1970: 1_798_800_000.123_456),
                lastReadPage: 25
            ),
            completionStatus: FGCompletionStatus(isCompleted: !review.isEmpty, reviewAfterCompletion: review)
        )
    }

    static func key(_ rawValue: String) -> ReadingDateKey {
        guard let key = ReadingDateKey(parsing: rawValue) else { fatalError("Invalid key: \(rawValue)") }
        return key
    }

    /// 앱이 남은 날의 목표만 다시 나눈 책
    static func redistributed(_ book: FGUserBook, targetPages: Int, timeZoneID: String = "Asia/Seoul") -> FGUserBook {
        var records = book.readingProgress.dailyReadingRecords
        records["2027-01-02"] = ReadingRecord(targetPages: targetPages, pagesRead: 0, timeZoneID: timeZoneID)
        return FGUserBook(
            id: book.id,
            bookMetaData: book.bookMetaData,
            userSettings: book.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: records,
                lastReadDate: book.readingProgress.lastReadDate,
                lastReadPage: book.readingProgress.lastReadPage
            ),
            completionStatus: book.completionStatus
        )
    }

    static func record(for book: FGUserBook, modifiedAt: Date?, version: Int = BookBackupPayload.currentVersion) throws -> BookBackupRecord {
        BookBackupRecord(
            bookID: book.id,
            payload: try JSONEncoder().encode(BookBackupPayload(book: book)),
            payloadVersion: version,
            modifiedAt: modifiedAt,
            systemFields: nil
        )
    }
}
