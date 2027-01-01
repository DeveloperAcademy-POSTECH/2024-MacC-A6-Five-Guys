//
//  BookManagementUseCasesTestSupport.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("BookManagementUseCases 테스트")
struct BookManagementUseCasesTests {
    func createTestBook(
        id: UUID = UUID(),
        title: String = "테스트 책",
        author: String = "테스트 작가",
        totalPages: Int = 300,
        isCompleted: Bool = false
    ) -> FGUserBook {
        FGUserBook(
            id: id,
            bookMetaData: FGBookMetaData(
                title: title,
                author: author,
                coverImageURL: "https://example.com/cover.jpg",
                isbn13: "9781234567890",
                totalPages: totalPages
            ),
            userSettings: FGUserSetting(
                startPage: 1,
                targetEndPage: totalPages,
                startDate: makeDate("2025-01-01"),
                targetEndDate: makeDate("2025-01-31"),
                excludedReadingDays: []
            ),
            readingProgress: FGReadingProgress(
                dailyReadingRecords: [:],
                lastReadDate: nil,
                lastReadPage: 0
            ),
            completionStatus: FGCompletionStatus(
                isCompleted: isCompleted,
                reviewAfterCompletion: ""
            )
        )
    }

    func makeDate(_ dateString: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = Calendar.app.timeZone
        guard let date = formatter.date(from: dateString) else {
            fatalError("Invalid date string: \(dateString)")
        }
        return date.onlyDate
    }

    func makeReadingLibraryUseCase(
        repo: BookRepo,
        notificationScheduler: any ReadingNotificationScheduling,
        todayProvider: any ReadingDateProviding = ReadingDateProviderStub(todayValue: .distantPast),
        timeZoneProvider: any ReadingTimeZoneProviding = ReadingTimeZoneProviderStub(),
        latestDayStore: (any LatestReadingDayStoring)? = nil
    ) -> ReadingLibraryUseCase {
        ReadingLibraryUseCase(
            fetchReadingBooksUseCase: FetchReadingBooksUseCase(repo: repo),
            fetchCompletedBooksUseCase: FetchCompletedBooksUseCase(repo: repo),
            deleteBookUseCase: DeleteBookUseCase(
                repo: repo,
                notificationScheduler: notificationScheduler
            ),
            rescheduleOnAppOpenUseCase: RescheduleOnAppOpenUseCase(
                repo: repo,
                scheduleCalculator: ReadingScheduleCalculator(),
                timeZoneProvider: timeZoneProvider
            ),
            todayProvider: todayProvider,
            latestDayStore: latestDayStore
        )
    }

    func makeDailyReadingUseCase(
        repo: BookRepo,
        notificationScheduler: any ReadingNotificationScheduling,
        todayProvider: any ReadingDateProviding = ReadingDateProviderStub(todayValue: .distantPast),
        timeZoneProvider: any ReadingTimeZoneProviding = ReadingTimeZoneProviderStub(),
        analyticsLogger: any AnalyticsEventLogging = AnalyticsEventLoggerSpy()
    ) -> DailyReadingUseCase {
        DailyReadingUseCase(
            recordReadingUseCase: RecordReadingUseCase(
                repo: repo,
                notificationScheduler: notificationScheduler,
                scheduleCalculator: ReadingScheduleCalculator(),
                timeZoneProvider: timeZoneProvider,
                analyticsLogger: analyticsLogger
            ),
            todayProvider: todayProvider
        )
    }

    func makeBookCompletionUseCase(
        repo: BookRepo,
        notificationScheduler: any ReadingNotificationScheduling,
        todayProvider: any ReadingDateProviding = ReadingDateProviderStub(todayValue: .distantPast),
        analyticsLogger: any AnalyticsEventLogging = AnalyticsEventLoggerSpy()
    ) -> BookCompletionUseCase {
        BookCompletionUseCase(
            completeBookUseCase: CompleteBookUseCase(
                repo: repo,
                notificationScheduler: notificationScheduler,
                analyticsLogger: analyticsLogger
            ),
            updateCompletionReviewUseCase: UpdateCompletionReviewUseCase(repo: repo),
            todayProvider: todayProvider
        )
    }

    func makeReadingPlanUseCase(
        repo: BookRepo,
        notificationScheduler: any ReadingNotificationScheduling,
        todayProvider: any ReadingDateProviding = ReadingDateProviderStub(todayValue: .distantPast),
        timeZoneProvider: any ReadingTimeZoneProviding = ReadingTimeZoneProviderStub()
    ) -> ReadingPlanUseCase {
        ReadingPlanUseCase(
            updateReadingPlanUseCase: UpdateReadingPlanUseCase(
                repo: repo,
                notificationScheduler: notificationScheduler,
                scheduleCalculator: ReadingScheduleCalculator(),
                timeZoneProvider: timeZoneProvider
            ),
            scheduleCalculator: ReadingScheduleCalculator(),
            todayProvider: todayProvider
        )
    }

    func makeBookRegistrationUseCase(
        repo: BookRepo,
        notificationScheduler: any ReadingNotificationScheduling,
        timeZoneProvider: any ReadingTimeZoneProviding = ReadingTimeZoneProviderStub(),
        analyticsLogger: any AnalyticsEventLogging = AnalyticsEventLoggerSpy()
    ) -> BookRegistrationUseCase {
        BookRegistrationUseCase(
            registerBookUseCase: RegisterBookUseCase(
                repo: repo,
                notificationScheduler: notificationScheduler,
                scheduleCalculator: ReadingScheduleCalculator(),
                timeZoneProvider: timeZoneProvider,
                analyticsLogger: analyticsLogger
            )
        )
    }
}

actor NotificationSchedulerSpy: ReadingNotificationScheduling {
    private var setupBooks: [FGUserBook] = []
    private var clearRequestsCallCount = 0

    func setupAllNotifications(_ readingBook: FGUserBook) async {
        setupBooks.append(readingBook)
    }

    func clearRequests() async {
        clearRequestsCallCount += 1
    }

    func setupCount() -> Int {
        setupBooks.count
    }

    func lastSetupBook() -> FGUserBook? {
        setupBooks.last
    }

    func clearCount() -> Int {
        clearRequestsCallCount
    }
}

/// 동기 메서드를 여러 실행 문맥에서 부르므로 잠금으로 기록을 보호한다.
final class AnalyticsEventLoggerSpy: AnalyticsEventLogging, @unchecked Sendable {
    private let lock = NSLock()
    private var loggedEvents: [AnalyticsEvent] = []

    var events: [AnalyticsEvent] {
        lock.withLock { loggedEvents }
    }

    func log(_ event: AnalyticsEvent) {
        lock.withLock { loggedEvents.append(event) }
    }
}

/// 동기 메서드를 여러 실행 문맥에서 부르므로 잠금으로 값을 보호한다.
final class LatestReadingDayStoreSpy: LatestReadingDayStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storedLatestDayKey: String?
    private var storedHasSeededFromRecords: Bool
    private var storedLoggedHeldMark: String?

    init(latestDayKey: String? = nil, hasSeededFromRecords: Bool = false) {
        storedLatestDayKey = latestDayKey
        storedHasSeededFromRecords = hasSeededFromRecords
    }

    func latestDayKey() -> String? {
        lock.withLock { storedLatestDayKey }
    }

    func saveLatestDayKey(_ key: String) {
        lock.withLock { storedLatestDayKey = key }
    }

    func hasSeededFromRecords() -> Bool {
        lock.withLock { storedHasSeededFromRecords }
    }

    func markSeededFromRecords() {
        lock.withLock { storedHasSeededFromRecords = true }
    }

    func loggedHeldMark() -> String? {
        lock.withLock { storedLoggedHeldMark }
    }

    func saveLoggedHeldMark(_ mark: String) {
        lock.withLock { storedLoggedHeldMark = mark }
    }
}

final class ReadingDateProviderSpy: ReadingDateProviding, @unchecked Sendable {
    var todayValue: Date
    private(set) var callCount = 0

    init(todayValue: Date) {
        self.todayValue = todayValue
    }

    func today() -> Date {
        callCount += 1
        return todayValue
    }
}

struct ReadingDateProviderStub: ReadingDateProviding {
    let todayValue: Date

    func today() -> Date {
        todayValue
    }
}

struct ReadingTimeZoneProviderStub: ReadingTimeZoneProviding {
    let timeZoneID: String

    init(timeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID) {
        self.timeZoneID = timeZoneID
    }

    func currentTimeZoneID() -> String {
        timeZoneID
    }
}

struct DayBoundaryStub: DayBoundaryProviding {
    let adjustedNowValue: Date

    func adjustedNow() -> Date { adjustedNowValue }
}
