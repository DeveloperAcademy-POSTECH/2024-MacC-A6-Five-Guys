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
    func deleteBook(by id: UUID) async throws

    // MARK: - Filtering Operations
    func getCompletedBooks() async throws -> [FGUserBook]
    func getReadingBooks() async throws -> [FGUserBook]

    // MARK: - Partial Update Operations
    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws
    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws
}

enum RepoError: Error {
    case notFound
    case saveFailed
    case updateFailed
    case deleteFailed
    case fetchFailed
}
