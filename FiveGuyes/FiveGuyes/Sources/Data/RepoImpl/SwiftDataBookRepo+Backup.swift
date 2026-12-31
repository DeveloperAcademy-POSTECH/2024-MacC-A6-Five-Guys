//
//  SwiftDataBookRepo+Backup.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation
import SwiftData

extension SwiftDataBookRepo: BookBackupRepo {
    func allBooks() throws -> [FGUserBook] {
        try modelContext.fetch(FetchDescriptor<SDUserBook>()).map { $0.toFGUserBook() }
    }

    func book(id: UUID) throws -> FGUserBook? {
        try storedBook(id: id)?.toFGUserBook()
    }

    func applyBackup(saving books: [FGUserBook], deleting ids: [UUID]) throws -> [FGUserBook] {
        do {
            for book in books {
                if let existingBook = try storedBook(id: book.id) {
                    updateSwiftDataModel(existingBook, with: book)
                } else {
                    modelContext.insert(book.toUserBookV2())
                }
            }
            for id in ids {
                if let existingBook = try storedBook(id: id) {
                    modelContext.delete(existingBook)
                }
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }

        // 받은 기록도 앱이 읽을 때와 같은 값으로 정리한 뒤 돌려준다. 실패해도 저장은 끝났고 다음에 읽을 때 다시 정리한다.
        try? prewarmReadingRecordKeyMigrationIfNeeded()
        return try books.map { try storedBook(id: $0.id)?.toFGUserBook() ?? $0 }
    }

    private func storedBook(id: UUID) throws -> SDUserBook? {
        var descriptor = FetchDescriptor<SDUserBook>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
