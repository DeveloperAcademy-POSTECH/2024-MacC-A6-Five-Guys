//
//  OrderedBookRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/2/27.
//

import Foundation

/// 읽는 책의 순서를 고정하고 마지막으로 다룬 책을 기억하는 `BookRepo`. 저장은 `base`가 한다.
/// `base`는 순서를 정하지 않고 돌려주므로, 책을 저장할 때마다 순서가 바뀔 수 있다.
@MainActor
final class OrderedBookRepo: BookRepo {
    private let base: any BookRepo
    private let orderStore: any ReadingBookOrderStoring

    init(base: any BookRepo, orderStore: any ReadingBookOrderStoring) {
        self.base = base
        self.orderStore = orderStore
    }

    func fetchBook(by id: UUID) async throws -> FGUserBook {
        try await base.fetchBook(by: id)
    }

    func getCompletedBooks() async throws -> [FGUserBook] {
        try await base.getCompletedBooks()
    }

    /// 자리를 모르는 책(이전 버전에서 등록했거나 iCloud에서 받은 책)은 시작일이 늦은 순으로 끝에 붙이고, 그 뒤로는 그 자리에 둔다.
    func getReadingBooks() async throws -> [FGUserBook] {
        let books = try await base.getReadingBooks()
        var order = orderStore.displayOrder()
        let newIDs = books
            .filter { !order.contains($0.id) }
            .sorted {
                let (lhs, rhs) = ($0.userSettings.startDate, $1.userSettings.startDate)
                return lhs == rhs ? $0.id.uuidString < $1.id.uuidString : lhs > rhs
            }
            .map(\.id)
        if !newIDs.isEmpty {
            order += newIDs
            orderStore.saveDisplayOrder(order)
        }
        return order.compactMap { id in books.first { $0.id == id } }
    }

    /// 마지막으로 다룬 책을 모르면 마지막 독서일이 가장 늦은 책, 같으면 앞에 있는 책이다.
    func currentReadingBook() async throws -> FGUserBook? {
        let books = try await getReadingBooks()
        for id in orderStore.recentBookIDs() {
            if let book = books.first(where: { $0.id == id }) { return book }
        }
        let latestReadDate = books.compactMap(\.readingProgress.lastReadDate).max()
        return books.first { $0.readingProgress.lastReadDate == latestReadDate }
    }

    func addBook(_ book: FGUserBook) async throws {
        // 기존 책의 자리를 먼저 정해야 새 책이 그 앞에 온다. 읽지 못해도 등록은 막지 않는다.
        _ = try? await getReadingBooks()
        try await base.addBook(book)
        orderStore.saveDisplayOrder([book.id] + orderStore.displayOrder().filter { $0 != book.id })
        markAsRecent(book.id)
    }

    func updateBook(_ book: FGUserBook) async throws {
        try await base.updateBook(book)
        markAsRecent(book.id)
    }

    /// 앱이 목표를 다시 나눈 저장이라 마지막으로 다룬 책으로 보지 않는다.
    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        try await base.updateBook(book, ifUnchangedFrom: original)
    }

    func deleteBook(by id: UUID) async throws {
        try await base.deleteBook(by: id)
        orderStore.saveDisplayOrder(orderStore.displayOrder().filter { $0 != id })
        orderStore.saveRecentBookIDs(orderStore.recentBookIDs().filter { $0 != id })
    }

    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        try await base.updateSettings(bookId: bookId, settings: settings)
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        try await base.updateCompletionStatus(bookId: bookId, status: status)
    }

    private func markAsRecent(_ id: UUID) {
        orderStore.saveRecentBookIDs([id] + orderStore.recentBookIDs().filter { $0 != id })
    }
}
