//
//  BackupTrackingBookRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 책을 바꾸는 모든 저장을 백업에 알리는 `BookRepo`. 저장은 `base`가 하고, 성공한 변경만 알린다.
@MainActor
final class BackupTrackingBookRepo: BookRepo {
    private let base: any BookRepo & BookBackupRepo
    private let tracker: any BookChangeTracking

    init(base: any BookRepo & BookBackupRepo, tracker: any BookChangeTracking) {
        self.base = base
        self.tracker = tracker
    }

    func fetchBook(by id: UUID) async throws -> FGUserBook {
        try await base.fetchBook(by: id)
    }

    func getCompletedBooks() async throws -> [FGUserBook] {
        try await base.getCompletedBooks()
    }

    func getReadingBooks() async throws -> [FGUserBook] {
        try await base.getReadingBooks()
    }

    func addBook(_ book: FGUserBook) async throws {
        try await base.addBook(book)
        tracker.bookWasAdded(storedBook(id: book.id) ?? book)
    }

    func updateBook(_ book: FGUserBook) async throws {
        try await base.updateBook(book)
        trackStoredBook(id: book.id)
    }

    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        try await base.updateBook(book, ifUnchangedFrom: original)
        trackStoredBook(id: book.id)
    }

    func deleteBook(by id: UUID) async throws {
        tracker.bookWillBeDeleted(id: id)
        do {
            try await base.deleteBook(by: id)
        } catch {
            tracker.bookDeletionFailed(id: id)
            throw error
        }
    }

    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        try await base.updateSettings(bookId: bookId, settings: settings)
        trackStoredBook(id: bookId)
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        try await base.updateCompletionStatus(bookId: bookId, status: status)
        trackStoredBook(id: bookId)
    }

    /// 놓친 변경은 다음 실행 때 백업이 찾아낸다.
    private func trackStoredBook(id: UUID) {
        guard let book = storedBook(id: id) else { return }
        tracker.bookWasUpdated(book)
    }

    /// 저장소가 값을 다듬어 저장하므로 넘긴 값 대신 저장된 값을 읽는다. 저장은 끝났으므로 읽지 못해도 오류로 올리지 않는다.
    /// `fetchBook(by:)`은 부를 때마다 모든 책의 저장 형식을 검사해 느리므로 쓰지 않는다.
    private func storedBook(id: UUID) -> FGUserBook? {
        try? base.book(id: id)
    }
}
