//
//  CloudBackupSettingsStoring.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

protocol CloudBackupSettingsStoring: Sendable {
    /// 저장한 값이 없으면 true다.
    func fetchCloudBackupEnabled() -> Bool
    func saveCloudBackupEnabled(_ isEnabled: Bool)
}
