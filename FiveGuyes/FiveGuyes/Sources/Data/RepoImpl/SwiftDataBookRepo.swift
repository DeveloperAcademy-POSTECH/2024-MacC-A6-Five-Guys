//
//  SwiftDataBookRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/8/25.
//

import Foundation
import SwiftData

@MainActor
final class SwiftDataBookRepo: BookRepo {
    typealias SDUserBook = UserBookSchemaV2.UserBookV2

    // MARK: - Properties

    static let migrationCompletionVersionKey = "readingRecordKeyMigrationV1Completed"
    private static let settingsDateKeyMigrationVersionKey = "settingsDateKeyMigrationV1Completed"

    /// context만 쥐고 있으면 컨테이너가 먼저 해제될 때 앱이 종료된다.
    private let modelContainer: ModelContainer
    private(set) var modelContext: ModelContext
    private let migrationUserDefaults: UserDefaults
    private let migrationCompletionKey: String
    private let settingsDateKeyMigrationCompletionKey: String
    private let migrationLogger: any MigrationDiagnosticLogging

    // MARK: - Initial Methods

    convenience init(modelContainer: ModelContainer) {
        self.init(
            modelContainer: modelContainer,
            migrationUserDefaults: .standard,
            migrationCompletionKey: Self.migrationCompletionVersionKey,
            migrationLogger: SystemMigrationDiagnosticLogger()
        )
    }

    init(
        modelContainer: ModelContainer,
        migrationUserDefaults: UserDefaults,
        migrationCompletionKey: String,
        migrationLogger: any MigrationDiagnosticLogging = SystemMigrationDiagnosticLogger()
    ) {
        self.modelContainer = modelContainer
        self.modelContext = modelContainer.mainContext
        // 모든 쓰기는 직접 저장한다. 저장에 실패해 버린 변경이 나중에 자동으로 저장되지 않게 한다.
        modelContainer.mainContext.autosaveEnabled = false
        self.migrationUserDefaults = migrationUserDefaults
        self.migrationCompletionKey = migrationCompletionKey
        self.settingsDateKeyMigrationCompletionKey = "\(migrationCompletionKey).\(Self.settingsDateKeyMigrationVersionKey)"
        self.migrationLogger = migrationLogger
    }

    // MARK: - Basic CRUD Operations

    func fetchBook(by id: UUID) async throws -> FGUserBook {
        try migrateStorageIfNeeded()
        let book = try await findSwiftDataBook(by: id)
        return book.toFGUserBook()
    }

    func addBook(_ book: FGUserBook) async throws {
        let swiftDataBook = book.toUserBookV2()
        modelContext.insert(swiftDataBook)

        do {
            try modelContext.save()
        } catch {
            discardChanges()
            throw RepoError.saveFailed
        }
    }

    func updateBook(_ book: FGUserBook) async throws {
        let swiftDataBook = try await findSwiftDataBook(by: book.id)

        updateSwiftDataModel(swiftDataBook, with: book)

        do {
            try modelContext.save()
        } catch {
            discardChanges()
            throw RepoError.updateFailed
        }
    }

    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        guard try self.book(id: book.id) == original else { return }
        try await updateBook(book)
    }

    func deleteBook(by id: UUID) async throws {
        let swiftDataBook = try await findSwiftDataBook(by: id)

        do {
            modelContext.delete(swiftDataBook)
            try modelContext.save()
        } catch {
            discardChanges()
            throw RepoError.deleteFailed
        }
    }

    // MARK: - Filtering Operations

    func getCompletedBooks() async throws -> [FGUserBook] {
        let fetchDescriptor: FetchDescriptor<SDUserBook> = .init(
            predicate: #Predicate { book in
                book.completionStatus.isCompleted == true
            }
        )

        do {
            try migrateStorageIfNeeded()
            let swiftDataBooks = try modelContext.fetch(fetchDescriptor)
            return swiftDataBooks.map { $0.toFGUserBook() }
        } catch {
            throw RepoError.fetchFailed
        }
    }

    func getReadingBooks() async throws -> [FGUserBook] {
        let fetchDescriptor: FetchDescriptor<SDUserBook> = .init(
            predicate: #Predicate { book in
                book.completionStatus.isCompleted == false
            }
        )

        do {
            try migrateStorageIfNeeded()
            let swiftDataBooks = try modelContext.fetch(fetchDescriptor)
            return swiftDataBooks.map { $0.toFGUserBook() }
        } catch {
            throw RepoError.fetchFailed
        }
    }

    // MARK: - Partial Update Operations

    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        let swiftDataBook = try await findSwiftDataBook(by: bookId)

        swiftDataBook.userSettings = settings.toUserSettings()

        do {
            try modelContext.save()
        } catch {
            discardChanges()
            throw RepoError.updateFailed
        }
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        let swiftDataBook = try await findSwiftDataBook(by: bookId)

        swiftDataBook.completionStatus = status.toCompletionStatus()

        do {
            try modelContext.save()
        } catch {
            discardChanges()
            throw RepoError.updateFailed
        }
    }

    // MARK: - Helper Methods

    /// 저장하지 못한 변경을 버린다. `rollback()`을 쓰면 iOS 26에서 그 책을 다시 읽을 때 앱이 죽으므로 context를 새로 만든다.
    func discardChanges() {
        modelContext = ModelContext(modelContainer)
    }

    func prewarmReadingRecordKeyMigrationIfNeeded() throws {
        try migrateStorageIfNeeded()
    }

    private func migrateStorageIfNeeded() throws {
        try Self.runMigrationPipelineIfNeeded(using: makeMigrationDependencies())
    }

    private func makeMigrationDependencies() -> MigrationDependencies {
        MigrationDependencies(
            modelContext: modelContext,
            migrationUserDefaults: migrationUserDefaults,
            migrationCompletionKey: migrationCompletionKey,
            settingsDateKeyMigrationCompletionKey: settingsDateKeyMigrationCompletionKey,
            migrationLogger: migrationLogger
        )
    }

    /// UserBook으로 기존 SwiftData 모델을  업데이트
    func updateSwiftDataModel(_ existingBook: SDUserBook, with book: FGUserBook) {
        existingBook.userSettings = book.userSettings.toUserSettings()
        existingBook.readingProgress = book.readingProgress.toReadingProgress()
        existingBook.completionStatus = book.completionStatus.toCompletionStatus()
    }

    /// 특정 ID로 SwiftData 모델을 조회
    private func findSwiftDataBook(by id: UUID) async throws -> SDUserBook {
        var fetchDescriptor: FetchDescriptor<SDUserBook> = .init(
            predicate: #Predicate { book in
                book.id == id
            }
        )
        fetchDescriptor.fetchLimit = 1

        do {
            let books = try modelContext.fetch(fetchDescriptor)
            guard let book = books.first else {
                throw RepoError.notFound
            }
            return book
        } catch is RepoError {
            throw RepoError.notFound
        } catch {
            throw RepoError.fetchFailed
        }
    }

    struct MigrationDependencies {
        let modelContext: ModelContext
        let migrationUserDefaults: UserDefaults
        let migrationCompletionKey: String
        let settingsDateKeyMigrationCompletionKey: String
        let migrationLogger: any MigrationDiagnosticLogging
    }
}
