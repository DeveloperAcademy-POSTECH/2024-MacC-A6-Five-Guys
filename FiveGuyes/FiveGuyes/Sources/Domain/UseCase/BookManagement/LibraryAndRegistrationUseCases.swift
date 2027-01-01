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
    private let latestDayStore: (any LatestReadingDayStoring)?

    init(
        fetchReadingBooksUseCase: FetchReadingBooksUseCase,
        fetchCompletedBooksUseCase: FetchCompletedBooksUseCase,
        deleteBookUseCase: DeleteBookUseCase,
        rescheduleOnAppOpenUseCase: RescheduleOnAppOpenUseCase,
        todayProvider: any ReadingDateProviding,
        latestDayStore: (any LatestReadingDayStoring)? = nil
    ) {
        self.fetchReadingBooksUseCase = fetchReadingBooksUseCase
        self.fetchCompletedBooksUseCase = fetchCompletedBooksUseCase
        self.deleteBookUseCase = deleteBookUseCase
        self.rescheduleOnAppOpenUseCase = rescheduleOnAppOpenUseCase
        self.todayProvider = todayProvider
        self.latestDayStore = latestDayStore
    }

    func fetchLibrarySnapshot() async throws -> ReadingLibrarySnapshot {
        let readingBooks = try await fetchReadingBooksUseCase.execute()
        let completedBooks = try await fetchCompletedBooksUseCase.execute()
        seedLatestDayOnce(from: readingBooks)

        return ReadingLibrarySnapshot(
            readingBooks: readingBooks,
            completedBooks: completedBooks
        )
    }

    func deleteBook(id: UUID) async throws {
        try await deleteBookUseCase.execute(id: id)
    }

    /// 이 규칙이 없던 버전에서 남긴 기록도 "이미 지낸 날"로 센다. 읽은 쪽이 있는 날만 본다.
    /// 그 뒤의 기록은 `today()`가 이미 기억한 날에 남는다. 매번 다시 찾으면 `today()`가 버린 앞선 날이 되살아나므로 한 번만 한다.
    private func seedLatestDayOnce(from books: [FGUserBook]) {
        guard let latestDayStore, !latestDayStore.hasSeededFromRecords() else { return }
        latestDayStore.markSeededFromRecords()
        let latestReadKey = books
            .flatMap { $0.readingProgress.dailyReadingRecords }
            .filter { $0.value.pagesRead > 0 }
            .compactMap { ReadingDateKey(parsing: $0.key) }
            .max()
        if let latestReadKey {
            latestDayStore.noteDay(latestReadKey)
        }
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

        let remainingReadingBooks = try await repo.getReadingBooks()
        if let nextReadingBook = remainingReadingBooks.first {
            await notificationScheduler.setupAllNotifications(nextReadingBook)
        } else {
            await notificationScheduler.clearRequests()
        }
    }
}
