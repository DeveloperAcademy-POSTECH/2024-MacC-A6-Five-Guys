//
//  CloudBackupUseCase.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

@MainActor
protocol CloudBackupUsing: Sendable {
    var status: CloudBackupStatus { get }
    func statusUpdates() -> AsyncStream<CloudBackupStatus>
    func setEnabled(_ isEnabled: Bool)
    func refresh() async
    func uploadBeforeSuspension()
}

struct CloudBackupUseCase: CloudBackupUsing {
    private let cloudBackup: any CloudBackupManaging

    init(cloudBackup: any CloudBackupManaging) {
        self.cloudBackup = cloudBackup
    }

    var status: CloudBackupStatus {
        cloudBackup.status
    }

    func statusUpdates() -> AsyncStream<CloudBackupStatus> {
        cloudBackup.statusUpdates()
    }

    func setEnabled(_ isEnabled: Bool) {
        cloudBackup.setEnabled(isEnabled)
    }

    func refresh() async {
        await cloudBackup.refresh()
    }

    func uploadBeforeSuspension() {
        cloudBackup.uploadBeforeSuspension()
    }
}

/// iCloud에서 받은 변경을 저장한 뒤 독서 알림을 지금 읽는 책에 맞춘다.
struct RefreshNotificationsAfterRestoreUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling

    func execute() async {
        do {
            if let readingBook = try await repo.currentReadingBook() {
                await notificationScheduler.setupAllNotifications(readingBook)
            } else {
                await notificationScheduler.clearRequests()
            }
        } catch {
            // 책을 읽지 못하면 이미 예약한 알림을 그대로 둔다.
        }
    }
}
