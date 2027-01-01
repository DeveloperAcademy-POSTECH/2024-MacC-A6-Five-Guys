//
//  CompletionUseCases.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-02-16.
//

import Foundation

struct CompletionCelebrationSummary: Equatable {
    let startDate: Date
    let endDate: Date
    let totalReadingDays: Int
    let pagesPerDay: Int
    
    static func make(
        for book: FGUserBook,
        endDate: Date,
        pageMath: PageMathCalculator = PageMathCalculator()
    ) -> CompletionCelebrationSummary {
        let startDate = min(book.userSettings.startDate, endDate)
        
        let totalReadingDays = max(
            book.readingProgress.dailyReadingRecords.values
                .filter { $0.pagesRead > 0 }.count, 1)
        
        let totalReadingPages = (try? pageMath.pagesBetween(
            from: book.userSettings.startPage,
            to: book.userSettings.targetEndPage
        )) ?? 0
        
        let pagesPerDay = (try? pageMath.pagesPerDay(
            totalPages: totalReadingPages,
            totalDays: totalReadingDays
        )) ?? totalReadingPages
        
        return CompletionCelebrationSummary(
            startDate: startDate,
            endDate: endDate,
            totalReadingDays: totalReadingDays,
            pagesPerDay: pagesPerDay
        )
    }
}

protocol BookCompletionUsing: Sendable {
    func completeBook(id: UUID, review: String) async throws
    /// 마지막 쪽까지 읽은 책을 완독으로 바꿉니다.
    /// - Returns: 그 사이 받은 새 계획에 읽을 쪽이 남아 바꾸지 않았으면 false
    func completeFinishedBook(id: UUID) async throws -> Bool
    /// 목표일이 지난 책을 소감 없이 끝냅니다. 이미 완독했거나 목표일이 남았으면 바꾸지 않습니다.
    func endOverdueBook(id: UUID) async throws
    func updateCompletionReview(id: UUID, review: String) async throws
    func completionCelebrationSummary(for book: FGUserBook) -> CompletionCelebrationSummary
}

struct BookCompletionUseCase: BookCompletionUsing {
    private let completeBookUseCase: CompleteBookUseCase
    private let updateCompletionReviewUseCase: UpdateCompletionReviewUseCase
    private let todayProvider: any ReadingDateProviding
    
    init(
        completeBookUseCase: CompleteBookUseCase,
        updateCompletionReviewUseCase: UpdateCompletionReviewUseCase,
        todayProvider: any ReadingDateProviding
    ) {
        self.completeBookUseCase = completeBookUseCase
        self.updateCompletionReviewUseCase = updateCompletionReviewUseCase
        self.todayProvider = todayProvider
    }
    
    func completeBook(id: UUID, review: String) async throws {
        let completionDate = todayProvider.today()
        try await completeBookUseCase.execute(
            id: id,
            completionDate: completionDate,
            review: review
        )
    }
    
    func completeFinishedBook(id: UUID) async throws -> Bool {
        try await completeBookUseCase.executeIfFinished(id: id, completionDate: todayProvider.today())
    }

    func endOverdueBook(id: UUID) async throws {
        try await completeBookUseCase.executeIfOverdue(id: id, today: todayProvider.today())
    }

    func updateCompletionReview(id: UUID, review: String) async throws {
        try await updateCompletionReviewUseCase.execute(id: id, review: review)
    }
    
    func completionCelebrationSummary(for book: FGUserBook) -> CompletionCelebrationSummary {
        CompletionCelebrationSummary.make(for: book, endDate: todayProvider.today())
    }
}

struct CompleteBookUseCase {
    let repo: BookRepo
    let notificationScheduler: any ReadingNotificationScheduling
    let analyticsLogger: any AnalyticsEventLogging
    
    @MainActor
    func executeIfOverdue(id: UUID, today: Date) async throws {
        let book = try await repo.fetchBook(by: id)
        guard !book.completionStatus.isCompleted,
              today.readingDateKey > book.userSettings.targetEndDateKey else { return }

        try await execute(id: id, completionDate: today, review: "")
    }

    @MainActor
    func executeIfFinished(id: UUID, completionDate: Date) async throws -> Bool {
        let book = try await repo.fetchBook(by: id)
        guard book.readingProgress.lastReadPage >= book.userSettings.targetEndPage else { return false }

        try await execute(id: id, completionDate: completionDate, review: "")
        return true
    }

    @MainActor
    func execute(id: UUID, completionDate: Date, review: String) async throws {
        let currentBook = try await repo.fetchBook(by: id)
        
        let updatedStatus = FGCompletionStatus(
            isCompleted: true,
            // 소감 없이 끝내도 다른 기기에서 받은 소감은 지우지 않는다.
            reviewAfterCompletion: review.isEmpty ? currentBook.completionStatus.reviewAfterCompletion : review
        )
        
        let adjustedStartDate = min(currentBook.userSettings.startDate, completionDate)
        let updatedSettings = FGUserSetting(
            startPage: currentBook.userSettings.startPage,
            targetEndPage: currentBook.userSettings.targetEndPage,
            startDate: adjustedStartDate,
            targetEndDate: completionDate,
            excludedReadingDays: currentBook.userSettings.excludedReadingDays
        )
        
        try await repo.updateCompletionStatus(bookId: id, status: updatedStatus)
        // 완독 상태가 저장되면 다시 시도해도 이미 완독한 책이 되므로, 설정 저장보다 먼저 남긴다.
        logCompletionIfNeeded(previousBook: currentBook)
        try await repo.updateSettings(bookId: id, settings: updatedSettings)
        await notificationScheduler.clearRequests()
    }

    /// 이미 완독한 책을 다시 완독 처리하면 남기지 않습니다.
    private func logCompletionIfNeeded(previousBook: FGUserBook) {
        guard !previousBook.completionStatus.isCompleted else { return }

        let progress = previousBook.readingProgress
        let settings = previousBook.userSettings
        let isFinished = progress.lastReadPage >= settings.targetEndPage
        analyticsLogger.log(.bookCompleted(
            isbn13: previousBook.bookMetaData.isbn13,
            type: isFinished ? .finished : .endedEarly,
            plannedPages: settings.targetEndPage - settings.startPage + 1,
            readingDays: progress.dailyReadingRecords.values.filter { $0.pagesRead > 0 }.count
        ))
    }
}

struct UpdateCompletionReviewUseCase {
    let repo: BookRepo
    
    @MainActor
    func execute(id: UUID, review: String) async throws {
        let currentBook = try await repo.fetchBook(by: id)
        
        let updatedStatus = FGCompletionStatus(
            isCompleted: currentBook.completionStatus.isCompleted,
            reviewAfterCompletion: review
        )
        
        try await repo.updateCompletionStatus(bookId: id, status: updatedStatus)
    }
}
