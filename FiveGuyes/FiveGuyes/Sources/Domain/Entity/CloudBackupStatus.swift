//
//  CloudBackupStatus.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 화면에 보여 줄 iCloud 백업 상태
struct CloudBackupStatus: Equatable, Sendable {
    enum Problem: Equatable, Sendable {
        /// 기기가 iCloud에 로그인하지 않았거나 이 앱의 iCloud 사용이 꺼져 있다.
        case accountUnavailable
        case storageFull
    }

    /// iCloud 권한 없이 서명한 앱이면 false다.
    var isSupported: Bool
    var isEnabled: Bool
    var lastBackupDate: Date?
    var problem: Problem?
    /// 이 기기에서 처음으로 iCloud 기록을 가져오는 중인지
    var isRestoring: Bool
    /// iCloud에서 받은 변경으로 기기의 책이 바뀔 때마다 커진다.
    var libraryRevision: Int

    static let unsupported = CloudBackupStatus(
        isSupported: false,
        isEnabled: false,
        lastBackupDate: nil,
        problem: nil,
        isRestoring: false,
        libraryRevision: 0
    )
}
