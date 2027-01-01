//
//  MockBookRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/1/25.
//

import Foundation

@MainActor
final class MockBookRepo: BookRepo {
    var books: [FGUserBook] = []

    nonisolated init() {}

    func fetchBook(by id: UUID) async throws -> FGUserBook {
        guard let book = books.first(where: { $0.id == id }) else {
            throw RepoError.notFound
        }
        return book
    }

    func addBook(_ book: FGUserBook) async throws {
        books.append(book)
    }

    func updateBook(_ book: FGUserBook) async throws {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else {
            throw RepoError.notFound
        }
        books[index] = book
    }

    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        guard try await fetchBook(by: book.id) == original else { return }
        try await updateBook(book)
    }

    func deleteBook(by id: UUID) async throws {
        books.removeAll { $0.id == id }
    }

    func getCompletedBooks() async throws -> [FGUserBook] {
        return books.filter { $0.completionStatus.isCompleted }
    }

    func getReadingBooks() async throws -> [FGUserBook] {
        return books.filter { !$0.completionStatus.isCompleted }
    }

    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        guard let index = books.firstIndex(where: { $0.id == bookId }) else {
            throw RepoError.notFound
        }
        var updatedBook = books[index]
        updatedBook.userSettings = settings
        books[index] = updatedBook
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        guard let index = books.firstIndex(where: { $0.id == bookId }) else {
            throw RepoError.notFound
        }
        var updatedBook = books[index]
        updatedBook.completionStatus = status
        books[index] = updatedBook
    }

    func setBooks(_ books: [FGUserBook]) {
        self.books = books
    }
}
