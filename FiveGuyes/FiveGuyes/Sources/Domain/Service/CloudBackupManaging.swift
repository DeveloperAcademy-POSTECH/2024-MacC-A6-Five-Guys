//
//  CloudBackupManaging.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

/// 책 기록을 사용자의 iCloud에 백업하고 되찾는 기능
@MainActor
protocol CloudBackupManaging: Sendable {
    var status: CloudBackupStatus { get }
    /// 지금 상태를 먼저 내보내고, 바뀔 때마다 최신 상태를 내보낸다.
    func statusUpdates() -> AsyncStream<CloudBackupStatus>
    func setEnabled(_ isEnabled: Bool)
    /// iCloud 계정 상태와 서버 변경을 다시 확인한다.
    func refresh() async
    /// 앱이 뒤로 갔을 때 부른다. 올리지 못한 변경이 있으면 iOS가 허락하는 시간 안에서 마저 올린다.
    func uploadBeforeSuspension() async
}

/// iCloud 권한이 없는 앱, 테스트, 프리뷰에서 쓰는 구현. 아무것도 백업하지 않는다.
struct UnsupportedCloudBackup: CloudBackupManaging {
    let status = CloudBackupStatus.unsupported

    func statusUpdates() -> AsyncStream<CloudBackupStatus> {
        AsyncStream { continuation in
            continuation.yield(status)
            continuation.finish()
        }
    }

    func setEnabled(_ isEnabled: Bool) {}
    func refresh() async {}
    func uploadBeforeSuspension() async {}
}
