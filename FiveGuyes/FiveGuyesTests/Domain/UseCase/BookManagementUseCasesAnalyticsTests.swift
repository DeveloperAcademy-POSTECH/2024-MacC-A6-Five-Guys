//
//  BookManagementUseCasesAnalyticsTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 12/31/26.
//

@testable import FiveGuyes
import Foundation
import Testing

extension BookManagementUseCasesTests {
    @Test("책을 등록하면 계획한 쪽수와 날수로 이벤트를 한 번 남긴다")
    func registerBook_logsBookRegistered() async throws {
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeBookRegistrationUseCase(
            repo: MockBookRepo(),
            notificationScheduler: NotificationSchedulerSpy(),
            analyticsLogger: logger
        )
        let book = createTestBook(totalPages: 300)

        _ = try await useCase.registerBook(
            RegisterBookInput(bookMetaData: book.bookMetaData, userSettings: book.userSettings)
        )

        #expect(logger.events == [
            .bookRegistered(isbn13: "9781234567890", plannedPages: 300, plannedDays: 31)
        ])
    }

    @Test("독서를 기록하면 직전 기록보다 더 읽은 쪽수를 남긴다", arguments: [
        (lastReadPage: 0, pagesRead: 50, expected: 50),
        (lastReadPage: 50, pagesRead: 80, expected: 30),
        (lastReadPage: 50, pagesRead: 40, expected: 0)
    ])
    func recordReading_logsPagesAdvanced(lastReadPage: Int, pagesRead: Int, expected: Int) async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeDailyReadingUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-02")),
            analyticsLogger: logger
        )
        let book = makeBook(lastReadPage: lastReadPage)
        await repo.setBooks([book])

        _ = try await useCase.recordReading(bookId: book.id, pagesRead: pagesRead)

        #expect(logger.events == [.readingRecorded(pagesAdvanced: expected)])
    }

    @Test("시작 쪽보다 앞을 기록한 뒤에도 직전 기록부터 더 읽은 쪽수를 남긴다")
    func recordReading_previousRecordBeforeStartPage_logsFromPreviousRecord() async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeDailyReadingUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-02")),
            analyticsLogger: logger
        )
        var book = makeBook(lastReadPage: 30)
        book.userSettings = makeSettings(startPage: 50, startDate: "2025-01-01")
        await repo.setBooks([book])

        _ = try await useCase.recordReading(bookId: book.id, pagesRead: 60)

        #expect(logger.events == [.readingRecorded(pagesAdvanced: 30)])
    }

    @Test("시작일 전에 아주 작은 음수를 기록해도 더 읽은 쪽수는 0이다")
    func recordReading_minimumIntBeforeStartDate_logsZero() async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeDailyReadingUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-01")),
            analyticsLogger: logger
        )
        var book = makeBook(lastReadPage: 0)
        book.userSettings = makeSettings(startPage: 2, startDate: "2025-01-02")
        await repo.setBooks([book])

        _ = try await useCase.recordReading(bookId: book.id, pagesRead: .min)

        #expect(logger.events == [.readingRecorded(pagesAdvanced: 0)])
    }

    @Test("마지막 날 목표를 채우지 못해 기간이 늘어나도 독서 기록 이벤트를 남긴다")
    func recordReading_dateExtended_logsReadingRecorded() async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeDailyReadingUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-31")),
            analyticsLogger: logger
        )
        let book = makeBook(lastReadPage: 100)
        await repo.setBooks([book])

        _ = try await useCase.recordReading(bookId: book.id, pagesRead: 120)

        #expect(logger.events == [.readingRecorded(pagesAdvanced: 20)])
    }

    @Test("목표 쪽을 넘겨 저장되지 않은 기록은 이벤트를 남기지 않는다")
    func recordReading_exceedsTarget_logsNothing() async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeDailyReadingUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            analyticsLogger: logger
        )
        let book = createTestBook(totalPages: 300)
        await repo.setBooks([book])

        _ = try await useCase.recordReading(bookId: book.id, pagesRead: 301)

        #expect(logger.events.isEmpty)
    }

    @Test("완독 이벤트는 마지막 쪽까지 읽었는지로 종류를 나눈다", arguments: [
        (lastReadPage: 300, expected: AnalyticsEvent.CompletionType.finished),
        (lastReadPage: 120, expected: AnalyticsEvent.CompletionType.endedEarly)
    ])
    func completeBook_logsCompletionType(
        lastReadPage: Int,
        expected: AnalyticsEvent.CompletionType
    ) async throws {
        let repo = MockBookRepo()
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeBookCompletionUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-20")),
            analyticsLogger: logger
        )
        let book = makeBook(lastReadPage: lastReadPage)
        await repo.setBooks([book])

        try await useCase.completeBook(id: book.id, review: "")
        try await useCase.completeBook(id: book.id, review: "")

        #expect(logger.events == [
            .bookCompleted(isbn13: "9781234567890", type: expected, plannedPages: 300, readingDays: 1)
        ])
    }

    @Test("완독 상태를 저장한 뒤 설정 저장이 실패해 다시 완독 처리해도 이벤트는 한 번만 남는다")
    func completeBook_settingsUpdateFailsOnce_logsOnce() async throws {
        let book = makeBook(lastReadPage: 300)
        let repo = SettingsUpdateFailingOnceRepo(book: book)
        let logger = AnalyticsEventLoggerSpy()
        let useCase = makeBookCompletionUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-20")),
            analyticsLogger: logger
        )

        await #expect(throws: RepoError.self) {
            try await useCase.completeBook(id: book.id, review: "")
        }
        try await useCase.completeBook(id: book.id, review: "")

        #expect(logger.events == [
            .bookCompleted(isbn13: "9781234567890", type: .finished, plannedPages: 300, readingDays: 1)
        ])
    }

    private func makeSettings(startPage: Int, startDate: String) -> FGUserSetting {
        FGUserSetting(
            startPage: startPage,
            targetEndPage: 300,
            startDate: makeDate(startDate),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )
    }

    /// 1월 1일에 `lastReadPage`까지 읽은 300쪽 책을 만든다. 0이면 아직 읽지 않은 책이다.
    private func makeBook(lastReadPage: Int) -> FGUserBook {
        var book = createTestBook(totalPages: 300)
        guard lastReadPage > 0 else { return book }

        let readDate = makeDate("2025-01-01")
        book.readingProgress = FGReadingProgress(
            dailyReadingRecords: [
                readDate.readingDateKey.rawValue: ReadingRecord(
                    targetPages: lastReadPage,
                    pagesRead: lastReadPage
                )
            ],
            lastReadDate: readDate,
            lastReadPage: lastReadPage
        )
        return book
    }
}

/// 첫 번째 `updateSettings`만 실패하는 저장소.
@MainActor
private final class SettingsUpdateFailingOnceRepo: BookRepo {
    private var book: FGUserBook
    private var hasFailed = false

    nonisolated init(book: FGUserBook) {
        self.book = book
    }

    func fetchBook(by id: UUID) async throws -> FGUserBook { book }
    func addBook(_ book: FGUserBook) async throws {}
    func updateBook(_ book: FGUserBook) async throws {}
    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {}
    func deleteBook(by id: UUID) async throws {}
    func getCompletedBooks() async throws -> [FGUserBook] { [] }
    func getReadingBooks() async throws -> [FGUserBook] { [] }

    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        guard hasFailed else {
            hasFailed = true
            throw RepoError.updateFailed
        }
        book.userSettings = settings
    }

    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        book.completionStatus = status
    }
}
