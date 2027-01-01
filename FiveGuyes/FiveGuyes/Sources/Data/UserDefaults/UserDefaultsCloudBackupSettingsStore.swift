//
//  UserDefaultsCloudBackupSettingsStore.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

struct UserDefaultsCloudBackupSettingsStore: CloudBackupSettingsStoring {
    private static let key = "isCloudBackupEnabled"

    func fetchCloudBackupEnabled() -> Bool {
        UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
    }

    func saveCloudBackupEnabled(_ isEnabled: Bool) {
        UserDefaults.standard.set(isEnabled, forKey: Self.key)
    }
}
