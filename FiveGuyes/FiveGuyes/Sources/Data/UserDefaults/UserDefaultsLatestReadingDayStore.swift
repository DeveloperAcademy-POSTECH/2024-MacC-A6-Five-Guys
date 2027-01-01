//
//  UserDefaultsLatestReadingDayStore.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

struct UserDefaultsLatestReadingDayStore: LatestReadingDayStoring {
    private enum Key {
        static let latestDayKey = "latestReadingDayKey"
        static let seededFromRecords = "latestReadingDaySeededFromRecords"
        static let loggedHeldMark = "loggedHeldTodayMark"
    }

    func latestDayKey() -> String? {
        UserDefaults.standard.string(forKey: Key.latestDayKey)
    }

    func saveLatestDayKey(_ key: String) {
        UserDefaults.standard.set(key, forKey: Key.latestDayKey)
    }

    func hasSeededFromRecords() -> Bool {
        UserDefaults.standard.bool(forKey: Key.seededFromRecords)
    }

    func markSeededFromRecords() {
        UserDefaults.standard.set(true, forKey: Key.seededFromRecords)
    }

    func loggedHeldMark() -> String? {
        UserDefaults.standard.string(forKey: Key.loggedHeldMark)
    }

    func saveLoggedHeldMark(_ mark: String) {
        UserDefaults.standard.set(mark, forKey: Key.loggedHeldMark)
    }
}
