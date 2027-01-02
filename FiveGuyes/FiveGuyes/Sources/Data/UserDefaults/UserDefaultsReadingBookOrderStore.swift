//
//  UserDefaultsReadingBookOrderStore.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/2/27.
//

import Foundation

struct UserDefaultsReadingBookOrderStore: ReadingBookOrderStoring {
    private enum Key {
        static let displayOrder = "readingBookDisplayOrder"
        static let recentBookIDs = "recentReadingBookIDs"
    }

    func displayOrder() -> [UUID] {
        ids(forKey: Key.displayOrder)
    }

    func saveDisplayOrder(_ ids: [UUID]) {
        save(ids, forKey: Key.displayOrder)
    }

    func recentBookIDs() -> [UUID] {
        ids(forKey: Key.recentBookIDs)
    }

    func saveRecentBookIDs(_ ids: [UUID]) {
        save(ids, forKey: Key.recentBookIDs)
    }

    private func ids(forKey key: String) -> [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:))
    }

    private func save(_ ids: [UUID], forKey key: String) {
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }
}
