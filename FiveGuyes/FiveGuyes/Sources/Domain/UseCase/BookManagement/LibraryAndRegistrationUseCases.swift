//
//  LibraryAndRegistrationUseCases.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-02-16.
//

import Foundation

struct ReadingLibrarySnapshot {
    let readingBooks: [FGUserBook]
    let completedBooks: [FGUserBook]
    /// 읽는 책 중 마지막으로 다룬 책
    var currentBookID: UUID?
}

protocol ReadingLibraryUsing: Sendable {
    func fetchLibrarySnapshot() async throws -> ReadingLibrarySnapshot
    func deleteBook(id: UUID) async throws
    func rescheduleOnAppOpen(bookId: UUID) async throws
    func today() -> Date
}

protocol BookRegistrationUsing: Sendable {
    func registerBook(_ input: RegisterBookInput) async throws -> FGUserBook
}

struct ReadingLibraryUseCase: ReadingLibraryUsing {
    private let fetchReadingBooksUseCase: FetchReadingBooksUseCase
    private let fetchCompletedBooksUseCase: FetchCompletedBooksUseCase
    private let deleteBookUseCase: DeleteBookUseCase
    private let rescheduleOnAppOpenUseCase: RescheduleOnAppOpenUseCase
    private let todayProvider: any ReadingDateProviding

    init(
        fetchReadingBooksUseCase: FetchReadingBooksUseCase,
        fetchCompletedBooksUseCase: FetchCompletedBooksUseCase,
        deleteBookUseCase: DeleteBookUseCase,
        rescheduleOnAppOpenUseCase: RescheduleOnAppOpenUseCase,
        todayProvider: any ReadingDateProviding
    ) {
        self.fetchReadingBooksUseCase = fetchReadingBooksUseCase
        self.fetchCompletedBooksUseCase = fetchCompletedBooksUseCase
        self.deleteBookUseCase = deleteBookUseCase
        self.rescheduleOnAppOpenUseCase = rescheduleOnAppOpenUseCase
        self.todayProvider = todayProvider
    }

    func fetchLibrarySnapshot() async throws -> ReadingLibrarySnapshot {
        let readingBooks = try await fetchReadingBooksUseCase.execute()
        let completedBooks = try await fetchCompletedBooksUseCase.execute()
        let currentBook = await fetchReadingBooksUseCase.currentBook(in: readingBooks)

        return ReadingLibrarySnapshot(
            readingBooks: readingBooks,
            completedBooks: completedBooks,
            currentBookID: currentBook?.id
        )
    }

    func deleteBook(id: UUID) async throws {
        try await deleteBookUseCase.execute(id: id)
    }

    func rescheduleOnAppOpen(bookId: UUID) async throws {
        let today = todayProvider.today()
        try await rescheduleOnAppOpenUseCase.execute(bookId: bookId, today: today)
    }

    func today() -> Date {
        todayProvider.today()
    }
}

struct BookRegistrationUseCase: BookRegistrationUsing {
    private let registerBookUseCase: RegisterBookUseCase

    init(registerBookUseCase: RegisterBookUseCase) {
        self.registerBookUseCase = registerBookUseCase
    }

    func registerBook(_ input: RegisterBookInput) async throws -> FGUserBook {
        try await registerBookUseCase.execute(input)
    }
}

struct FetchReadingBooksUseCase {
    let repo: BookRepo

    func execute() async throws -> [FGUserBook] {
        try await repo.getReadingBooks()
    }

    func currentBook(in readingBooks: [FGUserBook]) async -> FGUserBook? {
        await repo.currentReadingBook(in: readingBooks)
    }
}

struct FetchCompletedBooksUseCase {
    let repo: BookRepo

    func execute() async throws -> [FGUserBook] {
        try await repo.getCompletedBooks()
    }
}

struct RescheduleOnAppOpenUseCase {
    let repo: BookRepo
    let scheduleCalculator: ReadingScheduleCalculator
    let timeZoneProvider: any ReadingTimeZoneProviding

    func execute(bookId: UUID, today: Date) async throws {
        let currentBook = try await repo.fetchBook(by: bookId)

        let updatedProgress = try scheduleCalculator.rescheduleOnAppOpen(
            settings: currentBook.userSettings,
            progress: currentBook.readingProgress,
            today: today,
            activeTimeZoneID: timeZoneProvider.currentTimeZoneID()
        )

        guard updatedProgress != currentBook.readingProgress else {
            return
        }

        let updatedBook = FGUserBook(
            id: currentBook.id,
            bookMetaData: currentBook.bookMetaData,
            userSettings: currentBook.userSettings,
            readingProgress: updatedProgress,
            completionStatus: currentBook.completionStatus
        )

        // 계산하는 사이 iCloud에서 새 기록을 받았을 수 있다.
        try await repo.updateBook(updatedBook, ifUnchangedFrom: currentBook)
    }
}

struct RegisterBookUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling
    let scheduleCalculator: ReadingScheduleCalculator
    let timeZoneProvider: any ReadingTimeZoneProviding
    let analyticsLogger: any AnalyticsEventLogging

    func execute(_ input: RegisterBookInput) async throws -> FGUserBook {
        let initialProgress = try scheduleCalculator.createInitialSchedule(
            settings: input.userSettings,
            activeTimeZoneID: timeZoneProvider.currentTimeZoneID()
        )

        let bookWithSchedule = FGUserBook(
            id: UUID(),
            bookMetaData: input.bookMetaData,
            userSettings: input.userSettings,
            readingProgress: initialProgress,
            completionStatus: FGCompletionStatus(isCompleted: false, reviewAfterCompletion: "")
        )

        try await repo.addBook(bookWithSchedule)
        analyticsLogger.log(.bookRegistered(
            isbn13: input.bookMetaData.isbn13,
            plannedPages: input.userSettings.targetEndPage - input.userSettings.startPage + 1,
            plannedDays: initialProgress.dailyReadingRecords.count
        ))
        await notificationScheduler.setupAllNotifications(bookWithSchedule)

        return bookWithSchedule
    }
}

struct DeleteBookUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling

    func execute(id: UUID) async throws {
        try await repo.deleteBook(by: id)

        if let nextReadingBook = try await repo.currentReadingBook() {
            await notificationScheduler.setupAllNotifications(nextReadingBook)
        } else {
            await notificationScheduler.clearRequests()
        }
    }
}
