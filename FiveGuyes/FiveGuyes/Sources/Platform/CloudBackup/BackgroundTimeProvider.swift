//
//  BackgroundTimeProvider.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import UIKit

/// 앱이 뒤로 간 뒤에도 잠시 더 실행할 시간을 iOS에 요청한다.
@MainActor
protocol BackgroundTimeProviding {
    var isInBackground: Bool { get }
    /// - Parameter onExpiration: 시간이 다 됐을 때 부른다. 부른 뒤에는 시간을 이미 반납한 상태다.
    /// - Returns: 시간을 반납하는 함수. 여러 번 불러도 된다.
    func begin(onExpiration: @escaping @MainActor () -> Void) -> @MainActor () -> Void
}

struct ApplicationBackgroundTimeProvider: BackgroundTimeProviding {
    var isInBackground: Bool {
        UIApplication.shared.applicationState == .background
    }

    func begin(onExpiration: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        var taskID = UIBackgroundTaskIdentifier.invalid
        // 반납하지 않은 채 시간이 다 되면 iOS가 앱을 종료한다.
        let end: @MainActor () -> Void = {
            guard taskID != .invalid else { return }
            UIApplication.shared.endBackgroundTask(taskID)
            taskID = .invalid
        }
        taskID = UIApplication.shared.beginBackgroundTask(withName: "iCloud backup") {
            end()
            onExpiration()
        }
        return end
    }
}
