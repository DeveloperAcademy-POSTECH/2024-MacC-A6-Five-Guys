//
//  BookBackupLedger.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 책마다 무엇을 백업했고 무엇이 남았는지 적은 장부. 충돌 규칙도 여기에 둔다.
///
/// 장부가 없거나 저장소와 어긋나도 책을 잃지 않아야 한다. 모르는 책은 고친 시각이 없는 책으로 다뤄 서버 값을 존중한다.
struct BookBackupLedger: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var modifiedAt: Date?
        var fingerprint: BookBackupFingerprint
        var systemFields: Data?
        var needsUpload = true
        /// 아직 올리지 못한 변경에 사용자가 고친 내용이 있는지
        var hasUnsentUserEdit = false
        /// 지금 내용이 서버에서 받은 것인지. 받은 책의 목표를 앱이 다시 나눈 결과는 올리지 않는다.
        /// 올리면 켜 둔 두 기기가 서로의 결과를 받아 다시 나누기를 되풀이한다.
        var isFromServer = false
        /// 이 앱이 읽지 못하는 새 버전의 백업이 서버에 있어 덮어쓰면 안 된다.
        var isBlockedByNewerVersion = false
    }

    enum Resolution: Equatable {
        case takeServer
        case keepLocal
        case ignore
    }

    private(set) var entries: [UUID: Entry] = [:]
    /// 이 기기에서 지웠지만 서버에서 지워졌는지 아직 확인하지 못한 책
    private(set) var deletedIDs: Set<UUID> = []
    /// 서버에서 받아 저장소에 쓰는 중인 책. 다 쓰고 나서 비운다.
    var applyingIDs: Set<UUID> = []
    var engineState: Data?
    /// 마지막으로 로그인한 iCloud 계정. 한 번도 로그인하지 않았으면 nil이다.
    private var accountID: String?
    /// 서버에 있는 책이 마지막으로 저장된 시각. 다른 기기가 올린 책도 포함한다.
    var lastBackupDate: Date?
    var hasCompletedInitialFetch = false
    private var payloadVersion = BookBackupPayload.currentVersion
    private var fingerprintVersion = BookBackupPayload.fingerprintVersion

    var unsentIDs: [UUID] {
        entries.filter { $0.value.needsUpload && !$0.value.isBlockedByNewerVersion }.map(\.key)
    }

    // MARK: - 기기의 변경

    /// 앱을 켤 때 장부를 저장소에 맞춘다. 저장 직후 앱이 꺼져 적지 못한 변경을 여기서 찾는다.
    mutating func reconcile(with books: [FGUserBook], now: Date) throws {
        if payloadVersion < BookBackupPayload.currentVersion {
            // 건너뛰었던 새 버전의 백업을 이제 읽을 수 있으므로 처음부터 다시 가져온다.
            engineState = nil
            for id in entries.keys { entries[id]?.isBlockedByNewerVersion = false }
        }
        payloadVersion = BookBackupPayload.currentVersion

        if fingerprintVersion != BookBackupPayload.fingerprintVersion {
            for book in books where entries[book.id] != nil {
                entries[book.id]?.fingerprint = try BookBackupFingerprint(book: book)
                entries[book.id]?.needsUpload = true
            }
            fingerprintVersion = BookBackupPayload.fingerprintVersion
        }

        for book in books where applyingIDs.contains(book.id) {
            // 받은 책을 저장한 직후 앱이 꺼졌다. 가져온 위치를 적기 전이라 서버가 같은 책을 다시 준다.
            let fingerprint = try BookBackupFingerprint(book: book)
            guard entries[book.id]?.fingerprint != fingerprint else { continue }
            entries[book.id]?.fingerprint = fingerprint
            entries[book.id]?.needsUpload = false
            entries[book.id]?.hasUnsentUserEdit = false
            entries[book.id]?.isFromServer = true
        }
        applyingIDs = []

        for book in books {
            deletedIDs.remove(book.id)
            try recordChange(of: book, isNew: false, now: now)
            if entries[book.id]?.systemFields == nil {
                entries[book.id]?.needsUpload = true
            }
        }

        let missingIDs = Set(entries.keys).subtracting(books.map(\.id))
        if missingIDs.contains(where: { entries[$0]?.systemFields != nil }) {
            // 지운 적이 없는데 저장소에 없는 책이다. 서버에 있으면 되찾도록 처음부터 다시 가져온다.
            engineState = nil
        }
        missingIDs.forEach { entries[$0] = nil }
    }

    mutating func recordChange(of book: FGUserBook, isNew: Bool, now: Date) throws {
        // CloudKit은 시각을 밀리초까지만 저장한다. 서버에 다녀온 값과 비교할 수 있게 맞춘다.
        let now = Date(timeIntervalSince1970: (now.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
        let fingerprint = try BookBackupFingerprint(book: book)

        guard var entry = entries[book.id] else {
            // 새로 등록한 책이 아니면 백업을 쓰기 전부터 있던 책이라 언제 고쳤는지 모른다.
            entries[book.id] = Entry(
                modifiedAt: isNew ? now : nil,
                fingerprint: fingerprint,
                hasUnsentUserEdit: isNew
            )
            return
        }
        guard entry.fingerprint != fingerprint else { return }

        if entry.fingerprint.userContent != fingerprint.userContent {
            // 기기 시계가 늦어도 방금 고친 내용이 직전 값보다 나중이 되게 한다.
            entry.modifiedAt = max(now, entry.modifiedAt.map { $0.addingTimeInterval(0.001) } ?? now)
            entry.needsUpload = true
            entry.hasUnsentUserEdit = true
            entry.isFromServer = false
        } else if !entry.isFromServer {
            entry.needsUpload = true
        }
        entry.fingerprint = fingerprint
        entries[book.id] = entry
    }

    /// 보낼 내용에 장부를 맞춘다. 언제 고쳤는지 모르므로 수정 시각은 바꾸지 않는다.
    mutating func matchFingerprint(to book: FGUserBook) throws {
        entries[book.id]?.fingerprint = try BookBackupFingerprint(book: book)
    }

    mutating func recordDeletion(of id: UUID) {
        deletedIDs.insert(id)
    }

    mutating func cancelDeletion(of id: UUID) {
        deletedIDs.remove(id)
    }

    // MARK: - 서버의 변경

    mutating func resolve(_ record: BookBackupRecord, hasLocalBook: Bool) -> Resolution {
        guard !deletedIDs.contains(record.bookID) else { return .ignore }

        guard record.payloadVersion <= BookBackupPayload.currentVersion else {
            entries[record.bookID]?.systemFields = record.systemFields
            entries[record.bookID]?.isBlockedByNewerVersion = true
            return .ignore
        }
        entries[record.bookID]?.isBlockedByNewerVersion = false

        guard hasLocalBook, let entry = entries[record.bookID], entry.needsUpload else { return .takeServer }

        let localDate = entry.modifiedAt ?? .distantPast
        guard localDate > record.modifiedAt ?? .distantPast else { return .takeServer }
        entries[record.bookID]?.systemFields = record.systemFields
        return .keepLocal
    }

    mutating func acceptServer(_ record: BookBackupRecord, storedBook: FGUserBook) throws {
        let fingerprint = try BookBackupFingerprint(book: storedBook)
        // 이 기기가 올린 책이 서버에서 되돌아온 것이면 받은 책으로 보지 않는다.
        let previousEntry = entries[record.bookID].flatMap { $0.fingerprint == fingerprint ? $0 : nil }
        entries[record.bookID] = Entry(
            modifiedAt: record.modifiedAt,
            fingerprint: fingerprint,
            systemFields: record.systemFields,
            needsUpload: false,
            isFromServer: previousEntry?.isFromServer ?? true
        )
    }

    /// 서버의 백업을 읽을 수 없으면 기기 값으로 고쳐 올린다.
    mutating func replaceUnreadableServerRecord(_ record: BookBackupRecord) {
        entries[record.bookID]?.systemFields = record.systemFields
        entries[record.bookID]?.needsUpload = true
    }

    /// - Returns: 기기에서도 지워야 하면 true. 아직 올리지 못한 사용자 수정이 있으면 남기고 다시 올린다.
    mutating func acceptServerDeletion(of id: UUID) -> Bool {
        deletedIDs.remove(id)
        guard let entry = entries[id] else { return false }

        guard entry.hasUnsentUserEdit else {
            entries[id] = nil
            return true
        }
        entries[id]?.systemFields = nil
        return false
    }

    // MARK: - 보낸 결과

    /// - Parameter sentEntry: 보낼 때의 기록. 보내는 동안 다시 고쳤으면, 같은 내용으로 되돌렸어도 남은 변경으로 둔다.
    mutating func recordSent(_ record: BookBackupRecord, sentEntry: Entry?) {
        guard var entry = entries[record.bookID] else { return }

        entry.systemFields = record.systemFields
        if entry.fingerprint == sentEntry?.fingerprint, entry.modifiedAt == sentEntry?.modifiedAt {
            entry.needsUpload = false
            entry.hasUnsentUserEdit = false
        }
        entries[record.bookID] = entry
    }

    mutating func recordBackupDates(of records: [BookBackupRecord]) {
        lastBackupDate = (records.compactMap(\.savedAt) + [lastBackupDate].compactMap { $0 }).max()
    }

    mutating func recordSentDeletion(of id: UUID) {
        deletedIDs.remove(id)
        entries[id] = nil
    }

    /// 고쳐 올리려던 책이 서버에 없다. 사용자가 고친 책만 새로 올리고, 나머지는 서버의 삭제가 도착하기를 기다린다.
    mutating func recordMissingOnServer(_ id: UUID) {
        guard let entry = entries[id] else { return }
        entries[id]?.systemFields = nil
        entries[id]?.needsUpload = entry.hasUnsentUserEdit
    }

    /// 지운 표시는 그때의 계정에만 보낸다. 다른 계정에 보내면 그 계정에 백업한 같은 책을 지운다.
    /// 로그인하기 전에 지운 책은 어느 계정의 것인지 모르므로 보내지 않는다.
    mutating func changeAccount(to accountID: String) {
        if self.accountID != accountID {
            deletedIDs.forEach { entries[$0] = nil }
            deletedIDs = []
        }
        self.accountID = accountID
    }

    /// 계정이 바뀌거나 서버의 백업이 통째로 없어졌다. 기기의 책을 모두 다시 맞출 대상으로 둔다.
    mutating func forgetServerRecords() {
        for id in entries.keys {
            entries[id]?.systemFields = nil
            entries[id]?.needsUpload = true
            entries[id]?.isBlockedByNewerVersion = false
        }
    }
}

@MainActor
protocol BookBackupLedgerStoring {
    /// 파일이 없거나 읽을 수 없으면 빈 장부를 준다.
    func load() -> BookBackupLedger
    func save(_ ledger: BookBackupLedger) throws
}

/// 앱을 지우면 함께 없어지는 파일에 장부를 저장한다.
struct BookBackupLedgerFile: BookBackupLedgerStoring {
    let url: URL

    func load() -> BookBackupLedger {
        guard let data = try? Data(contentsOf: url),
              let ledger = try? JSONDecoder().decode(BookBackupLedger.self, from: data) else {
            return BookBackupLedger()
        }
        return ledger
    }

    func save(_ ledger: BookBackupLedger) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(ledger).write(to: url, options: .atomic)
    }
}
