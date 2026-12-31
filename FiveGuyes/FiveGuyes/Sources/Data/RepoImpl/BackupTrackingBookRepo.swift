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
        trackUpdate(id: book.id, savedBook: book)
    }

    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        try await base.updateBook(book, ifUnchangedFrom: original)
        // 저장하지 않았을 수 있으므로 읽지 못하면 알리지 않는다. 앱이 다시 나눈 목표라 놓쳐도 기록을 잃지 않는다.
        if let storedBook = storedBook(id: book.id) {
            tracker.bookWasUpdated(storedBook)
        }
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
        var book = storedBook(id: bookId)
        try await base.updateSettings(bookId: bookId, settings: settings)
        book?.userSettings = settings
        trackUpdate(id: bookId, savedBook: book)
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        var book = storedBook(id: bookId)
        try await base.updateCompletionStatus(bookId: bookId, status: status)
        book?.completionStatus = status
        trackUpdate(id: bookId, savedBook: book)
    }

    /// - Parameter savedBook: 저장한 뒤 읽지 못할 때 대신 알릴 책. 알리지 않으면 다른 기기의 이전 기록에 덮일 수 있다.
    private func trackUpdate(id: UUID, savedBook: FGUserBook?) {
        guard let book = storedBook(id: id) ?? savedBook else { return }
        tracker.bookWasUpdated(book)
    }

    /// 저장소가 값을 다듬어 저장하므로 넘긴 값 대신 저장된 값을 읽는다. 읽지 못해도 저장의 오류로 올리지 않는다.
    /// `fetchBook(by:)`은 부를 때마다 모든 책의 저장 형식을 검사해 느리므로 쓰지 않는다.
    private func storedBook(id: UUID) -> FGUserBook? {
        try? base.book(id: id)
    }
}
