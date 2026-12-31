//
//  DailyAndPlanUseCases.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-02-16.
//

import Foundation

protocol DailyReadingUsing: Sendable {
    /// - Parameter shownBook: 사용자가 보고 입력한 책. 저장된 진도나 완독 여부가 이와 다르면 저장하지 않습니다.
    func recordReading(bookId: UUID, pagesRead: Int, shownBook: FGUserBook?) async throws -> RecordReadingResult
    func today() -> Date
}

protocol ReadingPlanUsing: Sendable {
    func updateReadingPlan(bookId: UUID, change: ReadingPlanChange) async throws
    /// 저장하지 않고, 수정한 계획에서 남은 날과 하루 분량을 계산합니다.
    func remainingPlan(for book: FGUserBook, change: ReadingPlanChange) -> RemainingReadingPlan
    func today() -> Date
}

struct DailyReadingUseCase: DailyReadingUsing {
    private let recordReadingUseCase: RecordReadingUseCase
    private let todayProvider: any ReadingDateProviding

    init(
        recordReadingUseCase: RecordReadingUseCase,
        todayProvider: any ReadingDateProviding
    ) {
        self.recordReadingUseCase = recordReadingUseCase
        self.todayProvider = todayProvider
    }

    func recordReading(
        bookId: UUID,
        pagesRead: Int,
        shownBook: FGUserBook? = nil
    ) async throws -> RecordReadingResult {
        let readDate = todayProvider.today()
        return try await recordReadingUseCase.execute(
            bookId: bookId,
            pagesRead: pagesRead,
            readDate: readDate,
            shownBook: shownBook
        )
    }

    func today() -> Date {
        todayProvider.today()
    }
}

struct ReadingPlanUseCase: ReadingPlanUsing {
    private let updateReadingPlanUseCase: UpdateReadingPlanUseCase
    private let scheduleCalculator: ReadingScheduleCalculator
    private let todayProvider: any ReadingDateProviding

    init(
        updateReadingPlanUseCase: UpdateReadingPlanUseCase,
        scheduleCalculator: ReadingScheduleCalculator,
        todayProvider: any ReadingDateProviding
    ) {
        self.updateReadingPlanUseCase = updateReadingPlanUseCase
        self.scheduleCalculator = scheduleCalculator
        self.todayProvider = todayProvider
    }

    func updateReadingPlan(bookId: UUID, change: ReadingPlanChange) async throws {
        let today = todayProvider.today()
        try await updateReadingPlanUseCase.execute(
            bookId: bookId,
            change: change,
            today: today
        )
    }

    func remainingPlan(for book: FGUserBook, change: ReadingPlanChange) -> RemainingReadingPlan {
        scheduleCalculator.remainingPlan(
            settings: change.applied(to: book.userSettings),
            progress: book.readingProgress,
            today: todayProvider.today()
        )
    }

    func today() -> Date {
        todayProvider.today()
    }
}

struct RecordReadingUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling
    let scheduleCalculator: ReadingScheduleCalculator
    let timeZoneProvider: any ReadingTimeZoneProviding
    let analyticsLogger: any AnalyticsEventLogging

    @MainActor
    func execute(
        bookId: UUID,
        pagesRead: Int,
        readDate: Date,
        shownBook: FGUserBook?
    ) async throws -> RecordReadingResult {
        let currentBook = try await repo.fetchBook(by: bookId)
        if let shownBook, !hasSameReading(shownBook, currentBook) {
            return .changedSinceShown
        }
        let activeTimeZoneID = timeZoneProvider.currentTimeZoneID()

        if pagesRead > currentBook.userSettings.targetEndPage {
            return .exceedsTarget(currentTarget: currentBook.userSettings.targetEndPage)
        }

        let isTodayCompletionDate = Calendar.app.isDate(
            readDate,
            inSameDayAs: currentBook.userSettings.targetEndDate
        )

        if isTodayCompletionDate && pagesRead < currentBook.userSettings.targetEndPage {
            try await handleDateExtension(
                book: currentBook,
                pagesRead: pagesRead,
                readDate: readDate,
                activeTimeZoneID: activeTimeZoneID
            )
            logReadingRecorded(previousBook: currentBook, pagesRead: pagesRead)
            return .dateExtended
        }

        let result = try scheduleCalculator.applyTodayReading(
            settings: currentBook.userSettings,
            progress: currentBook.readingProgress,
            pagesRead: pagesRead,
            date: readDate,
            activeTimeZoneID: activeTimeZoneID
        )

        let finalSettings = result.updatedSettings ?? currentBook.userSettings

        let updatedBook = FGUserBook(
            id: currentBook.id,
            bookMetaData: currentBook.bookMetaData,
            userSettings: finalSettings,
            readingProgress: result.progress,
            completionStatus: currentBook.completionStatus
        )

        try await persistUpdatedBookAndRefreshNotifications(
            updatedBook,
            repo: repo,
            notificationScheduler: notificationScheduler
        )
        logReadingRecorded(previousBook: currentBook, pagesRead: pagesRead)

        if pagesRead >= currentBook.userSettings.targetEndPage {
            return .completed(updatedBook: updatedBook)
        }

        return .recorded(updatedBook: updatedBook)
    }

    /// 자동 재분배로 바뀌는 목표 쪽수는 보지 않습니다.
    private func hasSameReading(_ lhs: FGUserBook, _ rhs: FGUserBook) -> Bool {
        func pagesRead(_ book: FGUserBook) -> [String: Int] {
            book.readingProgress.dailyReadingRecords.mapValues(\.pagesRead).filter { $0.value > 0 }
        }
        return lhs.readingProgress.lastReadPage == rhs.readingProgress.lastReadPage
            && pagesRead(lhs) == pagesRead(rhs)
            && lhs.completionStatus.isCompleted == rhs.completionStatus.isCompleted
    }

    private func logReadingRecorded(previousBook: FGUserBook, pagesRead: Int) {
        let progress = previousBook.readingProgress
        // 첫 기록이면 시작 쪽 바로 앞까지 읽은 것으로 본다.
        let previousPage = progress.lastReadDate == nil
            ? previousBook.userSettings.startPage - 1
            : progress.lastReadPage
        // 붙여넣기로 들어온 음수도 저장되므로, 0으로 올려 뺄셈이 넘치지 않게 한다.
        let pagesAdvanced = max(pagesRead, 0) - max(previousPage, 0)
        analyticsLogger.log(.readingRecorded(pagesAdvanced: max(pagesAdvanced, 0)))
    }

    @MainActor
    private func handleDateExtension(
        book: FGUserBook,
        pagesRead: Int,
        readDate: Date,
        activeTimeZoneID: String
    ) async throws {
        let extendedSettings = FGUserSetting(
            startPage: book.userSettings.startPage,
            targetEndPage: book.userSettings.targetEndPage,
            startDate: book.userSettings.startDate,
            targetEndDate: book.userSettings.targetEndDate.addDays(1),
            excludedReadingDays: book.userSettings.excludedReadingDays
        )

        let result = try scheduleCalculator.applyTodayReading(
            settings: extendedSettings,
            progress: book.readingProgress,
            pagesRead: pagesRead,
            date: readDate,
            activeTimeZoneID: activeTimeZoneID
        )

        let finalSettings = result.updatedSettings ?? extendedSettings

        let updatedBook = FGUserBook(
            id: book.id,
            bookMetaData: book.bookMetaData,
            userSettings: finalSettings,
            readingProgress: result.progress,
            completionStatus: book.completionStatus
        )

        try await persistUpdatedBookAndRefreshNotifications(
            updatedBook,
            repo: repo,
            notificationScheduler: notificationScheduler
        )
    }
}

struct UpdateReadingPlanUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling
    let scheduleCalculator: ReadingScheduleCalculator
    let timeZoneProvider: any ReadingTimeZoneProviding

    /// - Throws: 마지막 쪽을 이미 읽은 쪽 이하로 바꾸면 `ScheduleCalculationError.invalidPageRange`
    @MainActor
    func execute(bookId: UUID, change: ReadingPlanChange, today: Date) async throws {
        let currentBook = try await repo.fetchBook(by: bookId)

        let isEndPageChanged = change.targetEndPage != currentBook.userSettings.targetEndPage
        if isEndPageChanged && change.targetEndPage < currentBook.minimumTargetEndPage {
            throw ScheduleCalculationError.invalidPageRange
        }

        let newSettings = change.applied(to: currentBook.userSettings)

        let updatedProgress = try scheduleCalculator.rescheduleForSettingsChange(
            newSettings: newSettings,
            progress: currentBook.readingProgress,
            today: today,
            activeTimeZoneID: timeZoneProvider.currentTimeZoneID()
        )

        let updatedBook = FGUserBook(
            id: currentBook.id,
            bookMetaData: currentBook.bookMetaData,
            userSettings: newSettings,
            readingProgress: updatedProgress,
            completionStatus: currentBook.completionStatus
        )

        try await persistUpdatedBookAndRefreshNotifications(
            updatedBook,
            repo: repo,
            notificationScheduler: notificationScheduler
        )
    }
}

@MainActor
private func persistUpdatedBookAndRefreshNotifications(
    _ updatedBook: FGUserBook,
    repo: BookRepo,
    notificationScheduler: any ReadingNotificationScheduling
) async throws {
    try await repo.updateBook(updatedBook)
    await notificationScheduler.setupAllNotifications(updatedBook)
}
