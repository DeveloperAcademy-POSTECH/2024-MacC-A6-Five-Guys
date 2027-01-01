//
//  ViewModelTestSupport.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@MainActor
func makeBook(id: UUID = UUID(), isCompleted: Bool = false) -> FGUserBook {
    FGUserBook(
        id: id,
        bookMetaData: FGBookMetaData(
            title: "테스트 책",
            author: "테스트 작가",
            coverImageURL: nil,
            isbn13: "9781234567890",
            totalPages: 300
        ),
        userSettings: FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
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

@MainActor
func makeBookSearchItem(title: String) -> BookSearchItem {
    BookSearchItem(
        title: title,
        author: "테스트 저자",
        coverImageURL: nil,
        publisher: "테스트 출판사",
        isbn13: "9781234567890",
        publishedDate: PublicationDate(year: 2025, month: 1, day: 1)
    )
}

@MainActor
func makeDate(_ dateString: String) -> Date {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.timeZone = Calendar.app.timeZone
    guard let date = formatter.date(from: dateString) else {
        fatalError("Invalid date string: \(dateString)")
    }
    return date.onlyDate
}

@MainActor
func makeNotiSettingViewModel(
    notificationService: NotificationManagerStub,
    settingsOpener: SystemSettingsOpenerStub,
    settingsStore: NotificationSettingsStoreStub,
    nowProvider: @escaping () -> Date = Date.init
) -> NotiSettingViewModel {
    let useCase = NotificationSettingUseCase(
        notificationService: notificationService,
        systemSettingsOpener: settingsOpener,
        settingsStore: settingsStore
    )

    return NotiSettingViewModel(
        notificationSettingUseCase: useCase,
        nowProvider: nowProvider
    )
}

@MainActor
func waitUntil(
    timeoutNanoseconds: UInt64 = 5_000_000_000,
    pollIntervalNanoseconds: UInt64 = 5_000_000,
    condition: @escaping () -> Bool
) async -> Bool {
    let start = DispatchTime.now().uptimeNanoseconds
    while !condition() {
        if DispatchTime.now().uptimeNanoseconds - start >= timeoutNanoseconds {
            return false
        }
        await Task.yield()
        try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
    }
    return true
}

actor AsyncSignal {
    private var isSignaled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        guard !isSignaled else { return }
        isSignaled = true
        let continuations = waiters
        waiters.removeAll()
        continuations.forEach { $0.resume() }
    }

    func wait() async {
        if isSignaled { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        let continuations = waiters
        waiters.removeAll()
        continuations.forEach { $0.resume() }
    }
}

enum TestError: Error {
    case forced
}

@MainActor
final class ReadingLibraryUseCaseStub: ReadingLibraryUsing {
    var fetchReadingBooksResult: [FGUserBook]
    var fetchCompletedBooksResult: [FGUserBook]
    var fetchLibrarySnapshotError: Error?
    var deleteBookError: Error?
    var rescheduleOnAppOpenError: Error?
    var todayValue: Date = .distantPast

    var fetchLibrarySnapshotCallCount = 0
    var deleteBookCallCount = 0
    var rescheduleOnAppOpenCallCount = 0
    var rescheduledBookIDs: [UUID] = []
    var onReschedule: () -> Void = {}

    init(
        readingBooks: [FGUserBook] = [.dummy],
        completedBooks: [FGUserBook] = []
    ) {
        self.fetchReadingBooksResult = readingBooks
        self.fetchCompletedBooksResult = completedBooks
    }

    func fetchLibrarySnapshot() async throws -> ReadingLibrarySnapshot {
        fetchLibrarySnapshotCallCount += 1
        if let fetchLibrarySnapshotError { throw fetchLibrarySnapshotError }
        return ReadingLibrarySnapshot(
            readingBooks: fetchReadingBooksResult,
            completedBooks: fetchCompletedBooksResult
        )
    }

    func deleteBook(id: UUID) async throws {
        deleteBookCallCount += 1
        if let deleteBookError { throw deleteBookError }
        fetchReadingBooksResult.removeAll { $0.id == id }
        fetchCompletedBooksResult.removeAll { $0.id == id }
    }

    func rescheduleOnAppOpen(bookId: UUID) async throws {
        rescheduleOnAppOpenCallCount += 1
        rescheduledBookIDs.append(bookId)
        onReschedule()
        if let rescheduleOnAppOpenError { throw rescheduleOnAppOpenError }
    }

    nonisolated func today() -> Date {
        MainActor.assumeIsolated { todayValue }
    }
}

@MainActor
final class HomeNotificationUseCaseStub: HomeNotificationUsing {
    var notificationService: (any NotificationManaging)?
    var setupNotificationsCallCount = 0
    var setupNotificationsBookIDs: [UUID] = []

    init(notificationService: (any NotificationManaging)? = nil) {
        self.notificationService = notificationService
    }

    func setupNotifications(for readingBook: FGUserBook) async {
        setupNotificationsCallCount += 1
        setupNotificationsBookIDs.append(readingBook.id)
        await notificationService?.setupAllNotifications(readingBook)
    }
}

@MainActor
final class DailyReadingUseCaseStub: DailyReadingUsing {
    var recordReadingResult: RecordReadingResult
    var recordReadingError: Error?
    var recordReadingDelayNanoseconds: UInt64 = 0
    var recordReadingGate: AsyncGate?
    var onRecordReadingStart: (() async -> Void)?
    var todayValue: Date = .distantPast

    var recordReadingCallCount = 0
    var shownBooks: [FGUserBook?] = []

    init(book: FGUserBook = .dummy) {
        self.recordReadingResult = .recorded(updatedBook: book)
    }

    func recordReading(bookId: UUID, pagesRead: Int, shownBook: FGUserBook?) async throws -> RecordReadingResult {
        recordReadingCallCount += 1
        shownBooks.append(shownBook)
        if let onRecordReadingStart {
            await onRecordReadingStart()
        }
        if let recordReadingGate {
            await recordReadingGate.wait()
        }
        if recordReadingDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: recordReadingDelayNanoseconds)
        }
        if let recordReadingError { throw recordReadingError }
        return recordReadingResult
    }

    nonisolated func today() -> Date {
        MainActor.assumeIsolated { todayValue }
    }
}

@MainActor
final class BookCompletionUseCaseStub: BookCompletionUsing {
    var completeBookError: Error?
    var completeFinishedBookResult = true
    var updateCompletionReviewError: Error?
    var completeBookDelayNanoseconds: UInt64 = 0
    var updateCompletionReviewDelayNanoseconds: UInt64 = 0
    var completeBookGate: AsyncGate?
    var onCompleteBookStart: (() async -> Void)?
    var todayValue: Date = .distantPast

    var completeBookCallCount = 0
    var updateCompletionReviewCallCount = 0
    var completeBookInputs: [(id: UUID, review: String)] = []
    var updateCompletionReviewInputs: [(id: UUID, review: String)] = []

    func completeBook(id: UUID, review: String) async throws {
        completeBookCallCount += 1
        completeBookInputs.append((id: id, review: review))
        if let onCompleteBookStart {
            await onCompleteBookStart()
        }
        if let completeBookGate {
            await completeBookGate.wait()
        }
        if completeBookDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: completeBookDelayNanoseconds)
        }
        if let completeBookError { throw completeBookError }
    }

    func completeFinishedBook(id: UUID) async throws -> Bool {
        try await completeBook(id: id, review: "")
        return completeFinishedBookResult
    }

    func endOverdueBook(id: UUID) async throws {
        try await completeBook(id: id, review: "")
    }

    func updateCompletionReview(id: UUID, review: String) async throws {
        updateCompletionReviewCallCount += 1
        updateCompletionReviewInputs.append((id: id, review: review))
        if updateCompletionReviewDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: updateCompletionReviewDelayNanoseconds)
        }
        if let updateCompletionReviewError { throw updateCompletionReviewError }
    }

    nonisolated func completionCelebrationSummary(for book: FGUserBook) -> CompletionCelebrationSummary {
        CompletionCelebrationSummary.make(for: book, endDate: MainActor.assumeIsolated { todayValue })
    }
}

@MainActor
final class ReadingPlanUseCaseStub: ReadingPlanUsing {
    var updateReadingPlanError: Error?
    var updateReadingPlanDelayNanoseconds: UInt64 = 0
    var updateReadingPlanCallCount = 0
    var lastChange: ReadingPlanChange?
    var remainingPlanResult = RemainingReadingPlan(days: 10, pagesPerDay: 20)
    var todayValue: Date = .distantPast

    nonisolated func remainingPlan(for book: FGUserBook, change: ReadingPlanChange) -> RemainingReadingPlan {
        MainActor.assumeIsolated { remainingPlanResult }
    }

    func updateReadingPlan(bookId: UUID, change: ReadingPlanChange) async throws {
        updateReadingPlanCallCount += 1
        lastChange = change
        if updateReadingPlanDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: updateReadingPlanDelayNanoseconds)
        }
        if let updateReadingPlanError { throw updateReadingPlanError }
    }

    nonisolated func today() -> Date {
        MainActor.assumeIsolated { todayValue }
    }
}

@MainActor
final class BookRegistrationUseCaseStub: BookRegistrationUsing {
    var registerBookResult: FGUserBook
    var registerBookError: Error?
    var registerBookDelayNanoseconds: UInt64 = 0
    var registerBookCallCount = 0
    var lastRegisterBookInput: RegisterBookInput?

    init(book: FGUserBook = .dummy) {
        self.registerBookResult = book
    }

    func registerBook(_ input: RegisterBookInput) async throws -> FGUserBook {
        registerBookCallCount += 1
        lastRegisterBookInput = input
        if registerBookDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: registerBookDelayNanoseconds)
        }
        if let registerBookError { throw registerBookError }
        return registerBookResult
    }
}

final class ReadingGoalMetricsUseCaseStub: ReadingGoalMetricsUsing {
    var dayCountResult = 1
    var totalPagesResult = 0
    var pagesPerDayResult = 0
    var recommendedPagesPerDayResult = 0
    var dayCountInputs: [(startDate: Date, endDate: Date)] = []
    var totalPagesInputs: [(startPage: Int, targetEndPage: Int)] = []
    var pagesPerDayInputs: [(totalPages: Int, totalDays: Int)] = []

    func dayCount(startDate: Date, endDate: Date) -> Int {
        dayCountInputs.append((startDate, endDate))
        return dayCountResult
    }

    func totalPages(startPage: Int, targetEndPage: Int) -> Int {
        totalPagesInputs.append((startPage, targetEndPage))
        return totalPagesResult
    }

    func pagesPerDay(totalPages: Int, totalDays: Int) -> Int {
        pagesPerDayInputs.append((totalPages, totalDays))
        return pagesPerDayResult
    }

    func recommendedPagesPerDay(
        startPage: Int,
        targetEndPage: Int,
        startDate: Date,
        endDate: Date,
        excludedDays: [Date]
    ) -> Int {
        recommendedPagesPerDayResult
    }
}

@MainActor
final class NotificationManagerStub: NotificationManaging {
    var currentStatus: NotificationAuthorizationStatus = .authorized
    /// 권한 요청 뒤 바뀔 상태. 사용자가 팝업에서 허용/거절한 결과를 흉내 낸다.
    var statusAfterRequest: NotificationAuthorizationStatus?
    var requestAuthorizationCallCount = 0
    var requestAuthorizationGate: AsyncGate?
    var authorizationStatusCallCount = 0
    var authorizationStatusResults: [NotificationAuthorizationStatus] = []
    var authorizationStatusGates: [AsyncGate] = []
    var clearRequestsCallCount = 0
    var setupAllNotificationsCallCount = 0
    var setupAllNotificationsBookIDs: [UUID] = []
    var setupAllNotificationsGate: AsyncGate?
    var updateMorningNotificationCallCount = 0
    var updateMorningNotificationDelayNanoseconds: UInt64 = 0
    var ignoreCancelledCalls = false

    func requestAuthorization() async -> Bool {
        requestAuthorizationCallCount += 1
        if let requestAuthorizationGate {
            await requestAuthorizationGate.wait()
        }
        if let statusAfterRequest {
            currentStatus = statusAfterRequest
        }
        return currentStatus == .authorized
    }

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        authorizationStatusCallCount += 1
        let callIndex = authorizationStatusCallCount - 1
        let result = authorizationStatusResults.indices.contains(callIndex)
            ? authorizationStatusResults[callIndex]
            : currentStatus

        if authorizationStatusGates.indices.contains(callIndex) {
            await authorizationStatusGates[callIndex].wait()
        }

        return result
    }

    func clearRequests() async {
        clearRequestsCallCount += 1
    }

    func setupAllNotifications(_ readingBook: FGUserBook) async {
        setupAllNotificationsCallCount += 1
        setupAllNotificationsBookIDs.append(readingBook.id)
        if let setupAllNotificationsGate {
            await setupAllNotificationsGate.wait()
        }
    }

    func updateMorningNotification(for readingBook: FGUserBook) async {
        if updateMorningNotificationDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: updateMorningNotificationDelayNanoseconds)
        }
        if ignoreCancelledCalls && Task.isCancelled {
            return
        }
        updateMorningNotificationCallCount += 1
    }
}

@MainActor
final class SystemSettingsOpenerStub: SystemSettingsOpening {
    var openSettingsCallCount = 0

    func openSettings() {
        openSettingsCallCount += 1
    }
}

final class NotificationSettingsStoreStub: NotificationSettingsStoring, @unchecked Sendable {
    private let storedDisabled: Bool
    private let storedReminderHour: Int
    private let storedReminderMinute: Int

    var savedNotificationDisabled: Bool?
    var savedReminderHour: Int?
    var savedReminderMinute: Int?

    init(disabled: Bool, reminderHour: Int, reminderMinute: Int) {
        self.storedDisabled = disabled
        self.storedReminderHour = reminderHour
        self.storedReminderMinute = reminderMinute
    }

    func saveNotificationDisabled(_ isNotificationDisabled: Bool) {
        savedNotificationDisabled = isNotificationDisabled
    }

    func fetchNotificationDisabled() -> Bool {
        storedDisabled
    }

    func saveNotificationTime(hour: Int, minute: Int) {
        savedReminderHour = hour
        savedReminderMinute = minute
    }

    func fetchNotificationReminderTime() -> (hour: Int, minute: Int) {
        (storedReminderHour, storedReminderMinute)
    }
}

/// `statusUpdates()`는 지금 상태를 한 번 내보내고 끝난다.
@MainActor
final class CloudBackupUseCaseStub: CloudBackupUsing {
    var status = CloudBackupStatus.unsupported

    func statusUpdates() -> AsyncStream<CloudBackupStatus> {
        AsyncStream { continuation in
            continuation.yield(status)
            continuation.finish()
        }
    }

    func setEnabled(_ isEnabled: Bool) {
        status.isEnabled = isEnabled
    }

    func refresh() async {}

    func uploadBeforeSuspension() async {}
}
