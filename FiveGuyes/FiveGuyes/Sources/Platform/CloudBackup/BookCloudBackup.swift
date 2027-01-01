//
//  BookCloudBackup.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation
import OSLog

/// 책을 사용자의 iCloud에 백업하고 되찾는다. CloudKit을 직접 부르는 일은 `BookBackupEngine`이 맡는다.
///
/// 로그에는 책 제목이나 소감을 남기지 않는다.
@MainActor
final class BookCloudBackup {
    private static let restoringTimeLimit: Duration = .seconds(30)

    private let engine: any BookBackupEngine
    private let repo: any BookBackupRepo
    private let ledgerStore: any BookBackupLedgerStoring
    private let settingsStore: any CloudBackupSettingsStoring
    private let backgroundTime: any BackgroundTimeProviding
    private let now: () -> Date
    private let logger = Logger(subsystem: "FiveGuyes", category: "CloudBackup")

    private var ledger: BookBackupLedger
    private var isLedgerSaveScheduled = false
    /// 보내는 중인 책의 장부 기록
    private var sendingEntries: [UUID: BookBackupLedger.Entry] = [:]
    /// 받은 변경을 저장하지 못했다. 다시 시작할 때까지 가져온 위치를 저장하지 않아 같은 변경을 다시 받는다.
    private var didFailToApply = false
    private var hasRetriedZoneCreation = false
    private var fetchTask: Task<Void, Never>?
    private var notificationTask: Task<Void, Never>?
    private var backgroundUpload: Task<Void, Never>?
    private var endBackgroundTime: (@MainActor () -> Void)?
    /// 뒤에서 올리는 동안 또 고쳤다.
    private var didChangeDuringUpload = false
    private var didTimeExpire = false

    private var isAccountAvailable = true
    private var startedAccountCheck = 0
    /// 이 번호까지의 계정 확인은 더 새로운 답이나 계정 이벤트가 반영됐으므로, 늦게 온 답을 버린다.
    private var appliedAccountCheck = 0
    private var isStorageFull = false
    private var isRestoring = false
    private var libraryRevision = 0
    private var lastPublishedStatus: CloudBackupStatus?
    private var continuations: [UUID: AsyncStream<CloudBackupStatus>.Continuation] = [:]

    /// iCloud에서 받은 변경을 저장한 뒤 부른다.
    var onLibraryChange: (@MainActor () async -> Void)?

    init(
        engine: any BookBackupEngine,
        repo: any BookBackupRepo,
        ledgerStore: any BookBackupLedgerStoring,
        settingsStore: any CloudBackupSettingsStoring,
        backgroundTime: any BackgroundTimeProviding,
        now: @escaping () -> Date = Date.init
    ) {
        self.engine = engine
        self.repo = repo
        self.ledgerStore = ledgerStore
        self.settingsStore = settingsStore
        self.backgroundTime = backgroundTime
        self.now = now
        self.ledger = ledgerStore.load()
    }

    /// 화면이 책을 고치기 전에 불러야 한다. 그래야 예전부터 있던 책을 방금 고친 책으로 잘못 적지 않는다.
    func start() {
        do {
            try ledger.reconcile(with: repo.allBooks(), now: now())
        } catch {
            logger.error("Failed to reconcile ledger: \(error)")
        }
        saveLedger()
        startEngineIfEnabled()
    }

    private func startEngineIfEnabled() {
        guard settingsStore.fetchCloudBackupEnabled() else { return }

        didFailToApply = false
        engine.start(state: ledger.engineState, handler: self)
        if ledger.engineState == nil {
            engine.createZone()
        }
        enqueueUnsent()
    }

    private func enqueueUnsent() {
        engine.enqueue(saving: ledger.unsentIDs, deleting: Array(ledger.deletedIDs))
    }

    // MARK: - Ledger

    private func saveLedger() {
        do {
            try ledgerStore.save(ledger)
        } catch {
            logger.error("Failed to save ledger: \(error)")
        }
    }

    /// 앱이 여러 책의 목표를 다시 나눌 때 파일을 여러 번 쓰지 않도록 모아서 저장한다.
    private func scheduleLedgerSave() {
        guard !isLedgerSaveScheduled else { return }
        isLedgerSaveScheduled = true
        Task {
            isLedgerSaveScheduled = false
            saveLedger()
        }
    }

    // MARK: - Fetch

    private func fetchChanges() async {
        if let fetchTask {
            await fetchTask.value
            return
        }

        let task = Task {
            let isInitialFetch = !ledger.hasCompletedInitialFetch
            if isInitialFetch { setRestoring(true) }
            let timeLimit = Task {
                try await Task.sleep(for: Self.restoringTimeLimit)
                setRestoring(false)
            }

            do {
                try await engine.syncNow()
                if !didFailToApply {
                    ledger.hasCompletedInitialFetch = true
                    saveLedger()
                }
            } catch {
                logger.error("Failed to fetch changes: \(error)")
            }
            timeLimit.cancel()
            setRestoring(false)
            // 기다리던 쪽이 먼저 깨어나 끝난 동기화에 합쳐지지 않도록 여기서 비운다.
            fetchTask = nil
        }
        fetchTask = task
        await task.value
    }

    private func setRestoring(_ isRestoring: Bool) {
        self.isRestoring = isRestoring
        publishStatus()
    }

    // MARK: - Background upload

    private var hasUnsentChange: Bool {
        !ledger.unsentIDs.isEmpty || !ledger.deletedIDs.isEmpty
    }

    private func finishBackgroundUpload() {
        endBackgroundTime?()
        endBackgroundTime = nil
        backgroundUpload = nil
    }

    /// 시간이 다 된 직후 다시 요청하면 iOS가 만료를 알리지 않고 앱을 종료할 수 있다. 그때는 다음에 앱을 열거나 나갈 때 올린다.
    private func uploadIfInBackground() {
        guard backgroundTime.isInBackground, !didTimeExpire else { return }
        uploadBeforeSuspension()
    }

    private func cancelBackgroundUpload() {
        backgroundUpload?.cancel()
        finishBackgroundUpload()
    }

    // MARK: - Server changes

    private func apply(_ records: [BookBackupRecord], deletedIDs: [UUID]) {
        do {
            var ledger = ledger
            let localBooks = Dictionary(uniqueKeysWithValues: try repo.allBooks().map { ($0.id, $0) })
            var accepted: [(record: BookBackupRecord, book: FGUserBook)] = []

            for record in records {
                let localBook = localBooks[record.bookID]
                guard ledger.resolve(record, hasLocalBook: localBook != nil) == .takeServer else { continue }
                do {
                    let payload = try JSONDecoder().decode(BookBackupPayload.self, from: record.payload)
                    accepted.append((record, try payload.makeBook(id: record.bookID, existing: localBook)))
                } catch {
                    logger.error("Skipped unreadable backup")
                    ledger.replaceUnreadableServerRecord(record)
                }
            }

            // 책은 저장한 순서대로 화면에 놓인다. 서버가 주는 순서는 뜻이 없으므로 시작일 순으로 넣는다.
            let changedBooks = accepted.map(\.book)
                .filter { localBooks[$0.id] != $0 }
                .sorted { ($0.userSettings.startDateKey, $0.id.uuidString) < ($1.userSettings.startDateKey, $1.id.uuidString) }
            let removedIDs = deletedIDs.filter { ledger.acceptServerDeletion(of: $0) && localBooks[$0] != nil }

            var storedBooks = localBooks
            if !changedBooks.isEmpty || !removedIDs.isEmpty {
                // 저장소에 쓴 뒤 장부를 적기 전에 앱이 꺼져도, 받은 책을 사용자가 고친 책으로 보지 않게 먼저 표시해 둔다.
                self.ledger.applyingIDs = Set(changedBooks.map(\.id))
                saveLedger()
                for book in try repo.applyBackup(saving: changedBooks, deleting: removedIDs) {
                    storedBooks[book.id] = book
                }
            }
            for (record, book) in accepted {
                try ledger.acceptServer(record, storedBook: storedBooks[record.bookID] ?? book)
            }

            ledger.recordBackupDates(of: records)
            self.ledger = ledger
            saveLedger()
            publishStatus()
            enqueueUnsent()
            if !changedBooks.isEmpty || !removedIDs.isEmpty {
                notifyLibraryChange()
            }
        } catch {
            didFailToApply = true
            self.ledger.applyingIDs = []
            saveLedger()
            logger.error("Failed to apply fetched books: \(error)")
        }
    }

    private func notifyLibraryChange() {
        libraryRevision += 1
        publishStatus()

        let previousTask = notificationTask
        notificationTask = Task {
            await previousTask?.value
            await onLibraryChange?()
        }
    }

    // MARK: - Sent changes

    private func handleSent(
        saved: [BookBackupRecord],
        deletedIDs: [UUID],
        failures: [UUID: BookBackupEngineEvent.SaveFailure]
    ) {
        for record in saved {
            ledger.recordSent(record, sentEntry: sendingEntries.removeValue(forKey: record.bookID))
        }
        deletedIDs.forEach { ledger.recordSentDeletion(of: $0) }
        ledger.recordBackupDates(of: saved)
        if !saved.isEmpty || !deletedIDs.isEmpty {
            isStorageFull = false
            hasRetriedZoneCreation = false
        }

        var conflicts: [BookBackupRecord] = []
        var isZoneMissing = false
        var isRecordMissing = false
        for (id, failure) in failures {
            sendingEntries[id] = nil
            switch failure {
            case .conflict(let record):
                conflicts.append(record)
            case .recordMissing:
                ledger.recordMissingOnServer(id)
                isRecordMissing = true
            case .zoneMissing:
                isZoneMissing = true
            case .zonePurged:
                turnOffAfterPurge()
                return
            case .storageFull:
                isStorageFull = true
            case .other:
                // 엔진이 다시 시도하지 않는 오류여도 장부에 남아 있어 앱을 다시 열 때 보낸다.
                logger.error("Failed to save a book")
            }
        }

        saveLedger()
        publishStatus()
        // 보낼 묶음을 만드는 동안 고친 책은 엔진의 대기 목록에서 함께 빠질 수 있다.
        let savedIDs = Set(saved.map(\.bookID))
        engine.enqueue(
            saving: ledger.unsentIDs.filter { savedIDs.contains($0) && !ledger.deletedIDs.contains($0) },
            deleting: Array(ledger.deletedIDs.intersection(savedIDs))
        )
        if !conflicts.isEmpty {
            apply(conflicts, deletedIDs: [])
        }
        if isZoneMissing, !hasRetriedZoneCreation {
            hasRetriedZoneCreation = true
            uploadAllAgain()
        }
        if isRecordMissing {
            enqueueUnsent()
        }
        if isRecordMissing || !conflicts.isEmpty {
            Task { await fetchChanges() }
        }
    }

    private func uploadAllAgain() {
        ledger.forgetServerRecords()
        saveLedger()
        engine.createZone()
        enqueueUnsent()
    }

    /// 사용자가 iCloud 설정에서 백업을 지웠으므로 다시 올리지 않고 백업을 끈다. 기기의 책은 그대로 둔다.
    private func turnOffAfterPurge() {
        settingsStore.saveCloudBackupEnabled(false)
        cancelBackgroundUpload()
        engine.stop()
        ledger.forgetServerRecords()
        ledger.engineState = nil
        ledger.hasCompletedInitialFetch = false
        ledger.lastBackupDate = nil
        saveLedger()
        publishStatus()
    }

    // MARK: - Status

    private func publishStatus() {
        let status = status
        guard status != lastPublishedStatus else { return }
        lastPublishedStatus = status
        continuations.values.forEach { $0.yield(status) }
    }
}

extension BookCloudBackup: CloudBackupManaging {
    var status: CloudBackupStatus {
        let isEnabled = settingsStore.fetchCloudBackupEnabled()
        var problem: CloudBackupStatus.Problem?
        if isEnabled {
            if !isAccountAvailable {
                problem = .accountUnavailable
            } else if isStorageFull {
                problem = .storageFull
            }
        }

        return CloudBackupStatus(
            isSupported: true,
            isEnabled: isEnabled,
            lastBackupDate: ledger.lastBackupDate,
            problem: problem,
            isRestoring: isEnabled && isAccountAvailable && isRestoring,
            libraryRevision: libraryRevision
        )
    }

    func statusUpdates() -> AsyncStream<CloudBackupStatus> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            continuations[id] = continuation
            continuation.yield(status)
            continuation.onTermination = { _ in
                Task { @MainActor in self.continuations[id] = nil }
            }
        }
    }

    func setEnabled(_ isEnabled: Bool) {
        guard isEnabled != settingsStore.fetchCloudBackupEnabled() else { return }

        settingsStore.saveCloudBackupEnabled(isEnabled)
        if isEnabled {
            startEngineIfEnabled()
            Task {
                // 끄기 전에 시작한 동기화에 합쳐지면 새 엔진이 서버에 묻지 않는다.
                await fetchTask?.value
                await refresh()
            }
        } else {
            cancelBackgroundUpload()
            engine.stop()
            isStorageFull = false
        }
        publishStatus()
    }

    func refresh() async {
        guard settingsStore.fetchCloudBackupEnabled() else { return }

        startedAccountCheck += 1
        let check = startedAccountCheck
        let isAvailable = await engine.isAccountAvailable()
        guard !Task.isCancelled else { return }
        if check > appliedAccountCheck {
            appliedAccountCheck = check
            isAccountAvailable = isAvailable
        }
        publishStatus()
        if !isAccountAvailable { cancelBackgroundUpload() }
        guard isAccountAvailable, settingsStore.fetchCloudBackupEnabled() else { return }

        hasRetriedZoneCreation = false
        if didFailToApply {
            // 보내던 삭제의 결과를 받기 전에 멈추면, 다시 보내 다른 기기가 되살린 기록을 지울 수 있다.
            await fetchTask?.value
            guard await engine.finishSending(), isAccountAvailable, settingsStore.fetchCloudBackupEnabled(), !Task.isCancelled else { return }
        }
        if didFailToApply {
            engine.stop()
            startEngineIfEnabled()
        } else {
            enqueueUnsent()
        }
        let isJoining = fetchTask != nil
        await fetchChanges()
        // 이미 하고 있던 동기화는 방금 고친 책이나 다른 기기의 새 변경을 놓치고 끝날 수 있다. 뒤에서는 올릴 것이 남았을 때만 시간을 더 쓴다.
        if isJoining, hasUnsentChange || !backgroundTime.isInBackground, isAccountAvailable, !Task.isCancelled {
            enqueueUnsent()
            await fetchChanges()
        }
    }

    /// 자동 엔진은 변경을 조금 뒤에 보내므로, 그 전에 iOS가 앱을 멈추면 다음에 열 때까지 올라가지 않는다.
    func uploadBeforeSuspension() {
        // 올릴 것이 없어 바로 돌아가도, 뒤이어 끝나는 저장이 시간을 요청할 수 있게 먼저 되돌린다.
        didTimeExpire = false
        guard hasUnsentChange, isAccountAvailable, settingsStore.fetchCloudBackupEnabled() else { return }
        guard backgroundUpload == nil else {
            didChangeDuringUpload = true
            return
        }

        endBackgroundTime = backgroundTime.begin { [weak self] in
            self?.didTimeExpire = true
            self?.cancelBackgroundUpload()
        }
        backgroundUpload = Task {
            guard !Task.isCancelled else { return }
            repeat {
                didChangeDuringUpload = false
                await refresh()
            } while didChangeDuringUpload && hasUnsentChange && !Task.isCancelled

            // 취소됐으면 이미 반납했고, 그 뒤 새로 시작한 업로드가 있을 수 있다.
            if !Task.isCancelled { finishBackgroundUpload() }
        }
    }
}

extension BookCloudBackup: BookChangeTracking {
    func bookWasAdded(_ book: FGUserBook) {
        recordChange(of: book, isNew: true)
    }

    func bookWasUpdated(_ book: FGUserBook) {
        recordChange(of: book, isNew: false)
    }

    func bookWillBeDeleted(id: UUID) {
        ledger.recordDeletion(of: id)
        saveLedger()
        engine.enqueue(saving: [], deleting: [id])
        uploadIfInBackground()
    }

    func bookDeletionFailed(id: UUID) {
        ledger.cancelDeletion(of: id)
        saveLedger()
        // 삭제를 예약한 뒤이므로, 저장을 다시 예약해 삭제를 취소한다.
        engine.enqueue(saving: [id], deleting: [])
    }

    private func recordChange(of book: FGUserBook, isNew: Bool) {
        let previousModifiedAt = ledger.entries[book.id]?.modifiedAt
        do {
            try ledger.recordChange(of: book, isNew: isNew, now: now())
        } catch {
            logger.error("Failed to record a change: \(error)")
            return
        }
        if ledger.entries[book.id]?.modifiedAt != previousModifiedAt {
            // 고친 시각은 다시 알아낼 수 없으므로 바로 적는다.
            saveLedger()
        } else {
            scheduleLedgerSave()
        }
        if ledger.unsentIDs.contains(book.id) {
            engine.enqueue(saving: [book.id], deleting: [])
            uploadIfInBackground()
        }
    }
}

extension BookCloudBackup: BookBackupEngineHandling {
    func handle(_ event: BookBackupEngineEvent) {
        switch event {
        case .stateUpdated(let state):
            guard !didFailToApply else { return }
            ledger.engineState = state
            saveLedger()
        case .accountChanged(let accountID):
            isAccountAvailable = true
            appliedAccountCheck = startedAccountCheck
            ledger.changeAccount(to: accountID)
            ledger.hasCompletedInitialFetch = false
            ledger.lastBackupDate = nil
            uploadAllAgain()
            publishStatus()
            Task { await fetchChanges() }
        case .signedOut:
            isAccountAvailable = false
            appliedAccountCheck = startedAccountCheck
            cancelBackgroundUpload()
            ledger.forgetServerRecords()
            saveLedger()
            publishStatus()
        case .fetched(let records, let deletedIDs):
            apply(records, deletedIDs: deletedIDs)
        case .zoneDeleted(let isPurged):
            if isPurged {
                turnOffAfterPurge()
            } else {
                uploadAllAgain()
            }
        case .zoneSaveFailed(let isStorageFull):
            self.isStorageFull = self.isStorageFull || isStorageFull
            publishStatus()
        case .sent(let saved, let deletedIDs, let failures):
            handleSent(saved: saved, deletedIDs: deletedIDs, failures: failures)
        }
    }

    func shouldDelete(id: UUID) -> Bool {
        ledger.deletedIDs.contains(id)
    }

    func recordToSave(id: UUID) -> BookBackupRecord? {
        guard let entry = ledger.entries[id], entry.needsUpload, !entry.isBlockedByNewerVersion,
              !ledger.deletedIDs.contains(id) else {
            return nil
        }

        do {
            guard let book = try repo.book(id: id) else { return nil }
            // 장부가 저장된 내용과 어긋난 채 보내면, 보낸 뒤에도 남은 변경으로 보여 되풀이해 올린다.
            try ledger.matchFingerprint(to: book)
            sendingEntries[id] = ledger.entries[id]
            return BookBackupRecord(
                bookID: id,
                payload: try JSONEncoder().encode(BookBackupPayload(book: book)),
                payloadVersion: BookBackupPayload.currentVersion,
                modifiedAt: entry.modifiedAt,
                systemFields: entry.systemFields
            )
        } catch {
            logger.error("Failed to read a book to back up: \(error)")
            return nil
        }
    }
}
