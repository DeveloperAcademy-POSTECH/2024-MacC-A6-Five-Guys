//
//  CloudKitBookBackupEngine.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import CloudKit
import OSLog

/// `CKSyncEngine`으로 개인 DB의 전용 zone에 책을 한 권씩 저장한다. CloudKit 타입은 이 파일 밖으로 나가지 않는다.
///
/// Production에 배포한 스키마의 필드는 지우거나 바꿀 수 없으므로, 책 정보가 늘어도 필드를 더하지 않고 `payload` 안에 넣는다.
@MainActor
final class CloudKitBookBackupEngine: BookBackupEngine {
    private enum Field {
        static let payload = "payload"
        static let payloadVersion = "payloadVersion"
        static let modifiedAt = "modifiedAt"
    }

    private static let recordType = "BookBackup"
    private static let zoneID = CKRecordZone.ID(zoneName: "Books")
    private static let containerInfoKey = "ICLOUD_BACKUP_CONTAINER"

    private let container: CKContainer
    private let logger = Logger(subsystem: "FiveGuyes", category: "CloudBackup")
    private var engine: CKSyncEngine?
    private var latestState: CKSyncEngine.State.Serialization?
    private var isSending = false
    private weak var handler: (any BookBackupEngineHandling)?

    /// iCloud 권한 없이 서명한 앱에서 `CKContainer`를 만들면 앱이 종료된다.
    /// 그런 빌드는 Info.plist의 컨테이너 이름이 비어 있으므로 nil을 돌려준다(`handbook/where/setup.md`).
    init?(bundle: Bundle) {
        guard let identifier = bundle.object(forInfoDictionaryKey: Self.containerInfoKey) as? String,
              !identifier.isEmpty else {
            return nil
        }
        container = CKContainer(identifier: identifier)
    }

    func start(state: Data?, handler: any BookBackupEngineHandling) {
        self.handler = handler
        latestState = state.flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        engine = makeEngine(automaticallySync: true)
    }

    private func makeEngine(automaticallySync: Bool) -> CKSyncEngine {
        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: latestState,
            delegate: self
        )
        configuration.automaticallySync = automaticallySync
        isSending = false
        return CKSyncEngine(configuration)
    }

    func stop() {
        let stoppedEngine = engine
        engine = nil
        Task.detached { await stoppedEngine?.cancelOperations() }
    }

    func createZone() {
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
    }

    func enqueue(saving: [UUID], deleting: [UUID]) {
        let changes: [CKSyncEngine.PendingRecordZoneChange] =
            saving.map { .saveRecord(Self.recordID(for: $0)) } + deleting.map { .deleteRecord(Self.recordID(for: $0)) }
        guard !changes.isEmpty else { return }
        engine?.state.add(pendingRecordZoneChanges: changes)
    }

    /// 자동 엔진은 푸시를 받은 뒤에만 서버에 묻고, 보내다 충돌하면 다음 전송을 한참 미룬다.
    /// 그래서 잠시 수동 엔진으로 바꿔 바로 주고받고, 푸시와 백그라운드 전송을 맡는 자동 엔진으로 되돌린다.
    ///
    /// 이벤트를 처리하다 만든 Task에서 엔진을 부르면 `CKSyncEngine`이 앱을 종료하므로 detached로 실행한다.
    func syncNow() async throws {
        try await Task.detached { try await self.syncWithManualEngine() }.value
    }

    private func syncWithManualEngine() async throws {
        guard let manualEngine = await replaceEngine(automaticallySync: false) else { throw CancellationError() }

        let result: Result<Void, any Error>
        do {
            try await manualEngine.fetchChanges()
            result = .success(())
        } catch {
            result = .failure(error)
        }
        var isOffline = if case .failure(let error) = result { Self.isOfflineError(error) } else { false }

        // 보내다 충돌하면 다시 보낼 것이 생기므로 한 번 더 보낸다. 보내지 못한 책은 이벤트로 알린다.
        // 오프라인이면 보내 봐야 실패하므로 바로 끝내고, 연결된 뒤 자동 엔진이 보내게 둔다.
        for _ in 0..<2 where !isOffline && engine === manualEngine && !manualEngine.state.pendingRecordZoneChanges.isEmpty {
            do {
                try await manualEngine.sendChanges()
            } catch {
                isOffline = Self.isOfflineError(error)
            }
        }
        if engine === manualEngine {
            await replaceEngine(automaticallySync: true)
        }
        try result.get()
    }

    private static func isOfflineError(_ error: any Error) -> Bool {
        let code = (error as? CKError)?.code
        return code == .networkUnavailable || code == .networkFailure
    }

    /// 취소는 보내던 요청이 끝나기를 기다려 주지 않으므로 직접 기다린다.
    func finishSending() async -> Bool {
        guard let currentEngine = engine else { return false }
        for _ in 0..<100 where isSending && engine === currentEngine {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return engine === currentEngine && !isSending
    }

    /// 보내던 것의 결과를 받은 뒤 바꾼다. 그사이 백업을 껐거나 결과가 오지 않으면 바꾸지 않는다.
    @discardableResult
    private func replaceEngine(automaticallySync: Bool) async -> CKSyncEngine? {
        guard await finishSending(), let oldEngine = engine else { return nil }

        let newEngine = makeEngine(automaticallySync: automaticallySync)
        // 저장된 상태에는 이미 끝난 변경이 남아 있을 수 있다. 끝난 삭제를 다시 보내지 않도록 지금 목록으로 바꾼다.
        newEngine.state.remove(pendingDatabaseChanges: newEngine.state.pendingDatabaseChanges)
        newEngine.state.remove(pendingRecordZoneChanges: newEngine.state.pendingRecordZoneChanges)
        newEngine.state.add(pendingDatabaseChanges: oldEngine.state.pendingDatabaseChanges)
        newEngine.state.add(pendingRecordZoneChanges: oldEngine.state.pendingRecordZoneChanges)
        engine = newEngine
        await oldEngine.cancelOperations()
        return newEngine
    }

    func isAccountAvailable() async -> Bool {
        switch try? await container.accountStatus() {
        case .noAccount, .restricted:
            return false
        default:
            // 잠시 확인하지 못한 상태는 로그아웃으로 안내하지 않는다.
            return true
        }
    }

    // MARK: - Records

    private static func recordID(for bookID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: bookID.uuidString, zoneID: zoneID)
    }

    private static func makeCKRecord(from record: BookBackupRecord) -> CKRecord {
        let ckRecord = record.systemFields.flatMap(decodeSystemFields)
            ?? CKRecord(recordType: recordType, recordID: recordID(for: record.bookID))
        ckRecord[Field.payload] = record.payload
        ckRecord[Field.payloadVersion] = record.payloadVersion
        ckRecord[Field.modifiedAt] = record.modifiedAt
        return ckRecord
    }

    private static func makeRecord(from ckRecord: CKRecord) -> BookBackupRecord? {
        guard ckRecord.recordType == recordType, ckRecord.recordID.zoneID.zoneName == zoneID.zoneName,
              let bookID = UUID(uuidString: ckRecord.recordID.recordName) else {
            return nil
        }
        return BookBackupRecord(
            bookID: bookID,
            payload: ckRecord[Field.payload] as? Data ?? Data(),
            payloadVersion: ckRecord[Field.payloadVersion] as? Int ?? BookBackupPayload.currentVersion,
            modifiedAt: ckRecord[Field.modifiedAt] as? Date,
            systemFields: encodeSystemFields(of: ckRecord),
            savedAt: ckRecord.modificationDate
        )
    }

    private static func encodeSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        return archiver.encodedData
    }

    private static func decodeSystemFields(_ data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        return CKRecord(coder: unarchiver)
    }

    private static func makeFailure(from error: CKError) -> BookBackupEngineEvent.SaveFailure {
        switch error.code {
        case .serverRecordChanged:
            return error.serverRecord.flatMap(makeRecord).map { .conflict($0) } ?? .other
        case .unknownItem:
            return .recordMissing
        case .zoneNotFound:
            return .zoneMissing
        case .userDeletedZone:
            return .zonePurged
        case .quotaExceeded:
            return .storageFull
        default:
            return .other
        }
    }
}

extension CloudKitBookBackupEngine: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // 백업을 껐다 켜면 예전 엔진의 이벤트가 늦게 올 수 있다.
        guard syncEngine === engine else { return }

        switch event {
        case .stateUpdate(let update):
            latestState = update.stateSerialization
            guard let state = try? JSONEncoder().encode(update.stateSerialization) else { return }
            handler?.handle(.stateUpdated(state))
        case .accountChange(let change):
            switch change.changeType {
            case .signIn(let user), .switchAccounts(_, let user):
                handler?.handle(.accountChanged(accountID: user.recordName))
            case .signOut:
                handler?.handle(.signedOut)
            @unknown default:
                break
            }
        case .fetchedDatabaseChanges(let changes):
            guard let deletion = changes.deletions.first(where: { $0.zoneID.zoneName == Self.zoneID.zoneName }) else { return }
            handler?.handle(.zoneDeleted(isPurged: deletion.reason == .purged))
        case .fetchedRecordZoneChanges(let changes):
            handler?.handle(
                .fetched(
                    records: changes.modifications.compactMap { Self.makeRecord(from: $0.record) },
                    deletedIDs: changes.deletions
                        .filter { $0.recordType == Self.recordType }
                        .compactMap { UUID(uuidString: $0.recordID.recordName) }
                )
            )
        case .sentDatabaseChanges(let sent):
            guard let failure = sent.failedZoneSaves.first else { return }
            logger.error("Failed to create zone: \(failure.error.code.rawValue)")
            handler?.handle(.zoneSaveFailed(isStorageFull: failure.error.code == .quotaExceeded))
        case .sentRecordZoneChanges(let sent):
            isSending = false
            handleSent(sent)
        case .didSendChanges:
            isSending = false
        default:
            break
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) {
        if sent.failedRecordDeletes.values.contains(where: { $0.code == .userDeletedZone }) {
            handler?.handle(.zoneDeleted(isPurged: true))
            return
        }

        var failures: [UUID: BookBackupEngineEvent.SaveFailure] = [:]
        for failure in sent.failedRecordSaves {
            logger.error("Failed to save record: \(failure.error.code.rawValue)")
            guard let id = UUID(uuidString: failure.record.recordID.recordName) else { continue }
            failures[id] = Self.makeFailure(from: failure.error)
        }

        // 이미 없는 책을 지우려 했다면 지운 것과 같다.
        let missingIDs = sent.failedRecordDeletes.compactMap { recordID, error in
            [.unknownItem, .zoneNotFound].contains(error.code) ? recordID : nil
        }
        handler?.handle(
            .sent(
                saved: sent.savedRecords.compactMap(Self.makeRecord),
                deletedIDs: (sent.deletedRecordIDs + missingIDs).compactMap { UUID(uuidString: $0.recordName) },
                failures: failures
            )
        )
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }

        let scope = context.options.scope
        let pendingChanges = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        let finishedDeletions = pendingChanges.filter(isFinishedDeletion)
        syncEngine.state.remove(pendingRecordZoneChanges: finishedDeletions)
        let changes = pendingChanges.filter { !finishedDeletions.contains($0) }
        guard !changes.isEmpty else { return nil }

        isSending = true
        let batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            await self.recordToSave(recordID, syncEngine: syncEngine)
        }
        if batch == nil, syncEngine === engine { isSending = false }
        return batch
    }

    private func isFinishedDeletion(_ change: CKSyncEngine.PendingRecordZoneChange) -> Bool {
        guard case .deleteRecord(let recordID) = change, let bookID = UUID(uuidString: recordID.recordName) else { return false }
        return handler?.shouldDelete(id: bookID) != true
    }

    private func recordToSave(_ recordID: CKRecord.ID, syncEngine: CKSyncEngine) -> CKRecord? {
        // 예전 엔진이 늦게 물으면, 새 엔진이 보내는 중인 내용의 기록이 바뀌어 보내지 않은 수정을 보낸 것으로 적는다.
        guard syncEngine === engine else { return nil }
        guard let bookID = UUID(uuidString: recordID.recordName),
              let record = handler?.recordToSave(id: bookID) else {
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
        return Self.makeCKRecord(from: record)
    }
}
