//
//  BookBackupEngine.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 서버에 있거나 서버로 보낼 책 한 권
struct BookBackupRecord: Sendable, Equatable {
    let bookID: UUID
    let payload: Data
    let payloadVersion: Int
    /// 사용자가 마지막으로 고친 시각. 언제 고쳤는지 모르는 책이면 nil이다.
    let modifiedAt: Date?
    /// 서버가 충돌을 판단할 때 쓰는 값. 서버에 올린 적이 없으면 nil이다.
    var systemFields: Data?
    /// 서버에 저장된 시각
    var savedAt: Date?
}

enum BookBackupEngineEvent: Sendable {
    enum SaveFailure: Sendable {
        case conflict(BookBackupRecord)
        case recordMissing
        case zoneMissing
        /// 사용자가 iCloud 설정에서 이 앱의 데이터를 지웠다.
        case zonePurged
        case storageFull
        case other
    }

    case stateUpdated(Data)
    /// 로그인했거나 다른 계정으로 바뀌었다. 엔진은 대기 목록과 가져온 위치를 비운 상태다.
    case accountChanged(accountID: String)
    case signedOut
    case fetched(records: [BookBackupRecord], deletedIDs: [UUID])
    case zoneDeleted(isPurged: Bool)
    case zoneSaveFailed(isStorageFull: Bool)
    case sent(saved: [BookBackupRecord], deletedIDs: [UUID], failures: [UUID: SaveFailure])
}

/// 서버와 주고받는 일만 맡는다. 무엇을 남기고 덮을지는 `BookCloudBackup`이 정한다.
@MainActor
protocol BookBackupEngine: AnyObject {
    /// - Parameter state: 마지막 `stateUpdated`가 준 값. nil이면 서버의 모든 책을 처음부터 가져온다.
    func start(state: Data?, handler: any BookBackupEngineHandling)
    func stop()
    func createZone()
    func enqueue(saving: [UUID], deleting: [UUID])
    /// 서버의 변경을 모두 가져온 뒤 대기 중인 변경을 보낸다. 가져오지 못했을 때만 오류를 던진다.
    func syncNow() async throws
    /// 보내던 것의 결과를 받을 때까지 기다린다. 결과를 놓치면 이미 끝난 삭제를 다시 보내 다른 기기의 기록을 지울 수 있다.
    /// - Returns: 그사이 멈췄거나 결과가 오지 않으면 false
    func finishSending() async -> Bool
    func isAccountAvailable() async -> Bool
}

@MainActor
protocol BookBackupEngineHandling: AnyObject {
    func handle(_ event: BookBackupEngineEvent)
    /// 보내기 직전에 부른다. nil이면 보낼 필요가 없어진 책이다.
    func recordToSave(id: UUID) -> BookBackupRecord?
    /// 삭제를 보내기 직전에 부른다. 이미 끝난 삭제를 다시 보내면 다른 기기가 새로 올린 책을 지운다.
    func shouldDelete(id: UUID) -> Bool
}
