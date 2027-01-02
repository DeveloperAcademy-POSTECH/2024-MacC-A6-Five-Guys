//
//  BookRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/8/25.
//

import Foundation

/// 책을 읽고 고쳐 저장하는 UseCase가 `@MainActor`에서 끊기지 않고 부르도록 메인 액터에 둔다.
@MainActor
protocol BookRepo: Sendable {
    // MARK: - Basic CRUD Operations
    func fetchBook(by id: UUID) async throws -> FGUserBook

    func addBook(_ book: FGUserBook) async throws
    func updateBook(_ book: FGUserBook) async throws
    /// 저장된 책이 `original`과 같을 때만 저장한다. 읽은 뒤 다른 변경이 저장됐으면 그 변경을 덮지 않고 그대로 둔다.
    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws
    func deleteBook(by id: UUID) async throws

    // MARK: - Filtering Operations
    func getCompletedBooks() async throws -> [FGUserBook]
    func getReadingBooks() async throws -> [FGUserBook]
    /// 읽는 책 중 마지막으로 다룬 책. 홈이 처음 보여 주고 독서 알림을 보내는 책이다.
    /// 목록과 따로 읽으면 그 사이 받은 iCloud 변경으로 어긋날 수 있어, 이미 읽은 목록에서 고른다.
    func currentReadingBook(in readingBooks: [FGUserBook]) -> FGUserBook?

    // MARK: - Partial Update Operations
    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws
    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws
}

extension BookRepo {
    func currentReadingBook(in readingBooks: [FGUserBook]) -> FGUserBook? {
        readingBooks.first
    }

    func currentReadingBook() async throws -> FGUserBook? {
        currentReadingBook(in: try await getReadingBooks())
    }
}

enum RepoError: Error {
    case notFound
    case saveFailed
    case updateFailed
    case deleteFailed
    case fetchFailed
}
