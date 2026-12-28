//
//  BookManagementUseCasesCompletionAndPlanTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

extension BookManagementUseCasesTests {
    @Test("BookCompletionUseCase.completeBook으로 정상 완독 처리")
    func testCompleteBook() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let completionDate = makeDate("2025-01-20")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: completionDate)
        )

        let testBook = createTestBook(totalPages: 300, isCompleted: false)
        await mockRepo.setBooks([testBook])

        let review = "좋은 책이었습니다!"
        try await useCase.completeBook(
            id: testBook.id,
            review: review
        )

        let updatedBook = try await mockRepo.fetchBook(by: testBook.id)
        let clearCount = await schedulerSpy.clearCount()

        #expect(updatedBook.completionStatus.isCompleted == true)
        #expect(updatedBook.completionStatus.reviewAfterCompletion == review)
        #expect(updatedBook.userSettings.targetEndDate == completionDate)
        #expect(clearCount == 1)
    }

    @Test("BookCompletionUseCase.completeBook은 빈 소감이어도 완료 처리와 알림 해제를 수행한다")
    func testCompleteBookWithEmptyReviewClearsNotifications() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let completionDate = makeDate("2025-01-20")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: completionDate)
        )

        let testBook = createTestBook(totalPages: 300, isCompleted: false)
        await mockRepo.setBooks([testBook])

        try await useCase.completeBook(id: testBook.id, review: "")

        let updatedBook = try await mockRepo.fetchBook(by: testBook.id)
        let clearCount = await schedulerSpy.clearCount()

        #expect(updatedBook.completionStatus.isCompleted == true)
        #expect(updatedBook.completionStatus.reviewAfterCompletion.isEmpty)
        #expect(updatedBook.userSettings.targetEndDate == completionDate)
        #expect(clearCount == 1)
    }

    @Test("BookCompletionUseCase.completeBook으로 시작일이 완독일보다 미래인 경우 처리")
    func testCompleteBookFutureStartDate() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let earlyCompletionDate = makeDate("2025-01-05")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: earlyCompletionDate)
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: false)
        testBook.userSettings = FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )
        await mockRepo.setBooks([testBook])

        try await useCase.completeBook(
            id: testBook.id,
            review: "빨리 읽었어요"
        )

        let updatedBook = try await mockRepo.fetchBook(by: testBook.id)
        #expect(updatedBook.userSettings.startDate == earlyCompletionDate)
        #expect(updatedBook.userSettings.targetEndDate == earlyCompletionDate)
    }

    @Test("BookCompletionUseCase.completeBook은 내부 todayProvider를 통해 완독일을 해상한다")
    func testCompleteBookUsesTodayProvider() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let todayProvider = ReadingDateProviderSpy(todayValue: makeDate("2025-01-20"))
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: todayProvider
        )

        let testBook = createTestBook(totalPages: 300, isCompleted: false)
        await mockRepo.setBooks([testBook])

        try await useCase.completeBook(id: testBook.id, review: "리뷰")

        #expect(todayProvider.callCount == 1)
    }

    @Test("미완독 종료 경로 완독 처리 시 목표종료일이 지났어도 실행일(today)로 완료일을 저장한다")
    func testCompleteBookStoresExecutionDateWhenTargetEndDateIsPast() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let executionDate = makeDate("2025-02-05")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: executionDate)
        )

        var overdueBook = createTestBook(totalPages: 300, isCompleted: false)
        overdueBook.userSettings = FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )
        await mockRepo.setBooks([overdueBook])

        try await useCase.completeBook(id: overdueBook.id, review: "")

        let updatedBook = try await mockRepo.fetchBook(by: overdueBook.id)
        #expect(updatedBook.userSettings.targetEndDate == executionDate)
    }

    @Test("BookCompletionUseCase.completionCelebrationSummary는 todayProvider 기준으로 요약을 계산한다")
    func testCompletionCelebrationSummary() {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let today = makeDate("2025-01-20")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: today)
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: true)
        testBook.userSettings = FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )
        testBook.readingProgress = FGReadingProgress(
            dailyReadingRecords: [
                makeDate("2025-01-01").readingDateKey.rawValue: ReadingRecord(targetPages: 10, pagesRead: 10),
                makeDate("2025-01-02").readingDateKey.rawValue: ReadingRecord(targetPages: 10, pagesRead: 0),
                makeDate("2025-01-03").readingDateKey.rawValue: ReadingRecord(targetPages: 10, pagesRead: 20)
            ],
            lastReadDate: nil,
            lastReadPage: 20
        )

        let summary = useCase.completionCelebrationSummary(for: testBook)

        #expect(summary.startDate == makeDate("2025-01-01"))
        #expect(summary.endDate == today)
        #expect(summary.totalReadingDays == 2)
        #expect(summary.pagesPerDay == 150)
    }

    @Test("BookCompletionUseCase.completionCelebrationSummary는 04시 이전 입력을 전날 기준으로 보정한다")
    func testCompletionCelebrationSummaryAdjustsBeforeBoundary() {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let rawNow = makeDateTime(
            year: 2025,
            month: 1,
            day: 20,
            hour: 2,
            minute: 30
        )
        let boundaryAwareProvider = DefaultReadingDateProvider(
            dayBoundaryPolicy: FixedNowDayBoundaryPolicy(now: rawNow)
        )
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: boundaryAwareProvider
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: true)
        testBook.userSettings = FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )

        let summary = useCase.completionCelebrationSummary(for: testBook)

        #expect(summary.startDate.readingDateKey.rawValue == "2025-01-01")
        #expect(summary.endDate.readingDateKey.rawValue == "2025-01-19")
    }

    @Test("BookCompletionUseCase.completionCelebrationSummary는 시작일이 오늘보다 늦으면 오늘로 보정한다")
    func testCompletionCelebrationSummaryClampsFutureStartDate() {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let today = makeDate("2025-01-20")
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: today)
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: true)
        testBook.userSettings = FGUserSetting(
            startPage: 1,
            targetEndPage: 300,
            startDate: makeDate("2025-01-25"),
            targetEndDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )

        let summary = useCase.completionCelebrationSummary(for: testBook)

        #expect(summary.startDate == today)
        #expect(summary.endDate == today)
    }

    @Test("BookCompletionUseCase.updateCompletionReview로 완독 소감만 수정")
    func testUpdateCompletionReview() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeBookCompletionUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: true)
        testBook.completionStatus = FGCompletionStatus(
            isCompleted: true,
            reviewAfterCompletion: "기존 소감"
        )
        await mockRepo.setBooks([testBook])

        try await useCase.updateCompletionReview(id: testBook.id, review: "수정된 소감")

        let updatedBook = try await mockRepo.fetchBook(by: testBook.id)
        #expect(updatedBook.completionStatus.isCompleted == true)
        #expect(updatedBook.completionStatus.reviewAfterCompletion == "수정된 소감")
        #expect(updatedBook.userSettings.targetEndDate == testBook.userSettings.targetEndDate)
    }

    @Test("ReadingPlanUseCase.updateReadingPlan으로 목표기간/쉬는날 변경 시 설정과 진행률 갱신")
    func testUpdateReadingPlan() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let today = makeDate("2025-01-03")
        let useCase = makeReadingPlanUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: ReadingDateProviderStub(todayValue: today)
        )

        var testBook = createTestBook(totalPages: 300, isCompleted: false)
        testBook.readingProgress = FGReadingProgress(
            dailyReadingRecords: [
                makeDate("2025-01-01").readingDateKey.rawValue: ReadingRecord(targetPages: 10, pagesRead: 10),
                makeDate("2025-01-02").readingDateKey.rawValue: ReadingRecord(targetPages: 20, pagesRead: 20)
            ],
            lastReadDate: makeDate("2025-01-02"),
            lastReadPage: 20
        )
        await mockRepo.setBooks([testBook])

        let newStartDate = makeDate("2025-01-01")
        let newEndDate = makeDate("2025-02-10")
        let excludedDays = [makeDate("2025-01-05")]

        try await useCase.updateReadingPlan(
            bookId: testBook.id,
            change: ReadingPlanChange(
                targetEndPage: 300,
                startDate: newStartDate,
                targetEndDate: newEndDate,
                excludedReadingDays: excludedDays
            )
        )

        let updatedBook = try await mockRepo.fetchBook(by: testBook.id)
        let setupCount = await schedulerSpy.setupCount()

        #expect(updatedBook.userSettings.startDate == newStartDate)
        #expect(updatedBook.userSettings.targetEndDate == newEndDate)
        #expect(updatedBook.userSettings.excludedReadingDays == excludedDays)
        #expect(updatedBook.readingProgress != testBook.readingProgress)
        #expect(setupCount == 1)
    }

    @Test("ReadingPlanUseCase는 내부 todayProvider 값을 사용해 계획 재계산 기준일을 해상한다")
    func testUpdateReadingPlanUsesTodayProvider() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let todayProvider = ReadingDateProviderSpy(todayValue: makeDate("2025-01-03"))
        let useCase = makeReadingPlanUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: todayProvider
        )

        let testBook = createTestBook(totalPages: 300, isCompleted: false)
        await mockRepo.setBooks([testBook])

        try await useCase.updateReadingPlan(
            bookId: testBook.id,
            change: ReadingPlanChange(
                targetEndPage: 300,
                startDate: makeDate("2025-01-01"),
                targetEndDate: makeDate("2025-02-10"),
                excludedReadingDays: []
            )
        )

        #expect(todayProvider.callCount == 1)
    }

    @Test("마지막 쪽을 늘리면 읽은 기록은 유지하고 남은 쪽만 남은 날에 나눈다")
    func testUpdateReadingPlanChangesEndPage() async throws {
        let (repo, useCase, book) = await makePartiallyReadBook()
        let change = makeEndPageChange(472)

        #expect(useCase.remainingPlan(for: book, change: change) == RemainingReadingPlan(days: 17, pagesPerDay: 16))
        try await useCase.updateReadingPlan(bookId: book.id, change: change)

        let updated = try await repo.fetchBook(by: book.id)
        let records = updated.readingProgress.dailyReadingRecords
        #expect(updated.userSettings.targetEndPage == 472)
        #expect(updated.readingProgress.lastReadPage == 200)
        #expect(records["2025-01-11"]?.pagesRead == 200)
        #expect(records["2025-01-12"]?.targetPages == 216)
        #expect(records["2025-01-28"]?.targetPages == 472)
    }

    @Test("마지막 쪽은 이미 읽은 쪽보다 큰 값으로만 바꿀 수 있다")
    func testUpdateReadingPlanRejectsEndPageAlreadyRead() async throws {
        let (repo, useCase, book) = await makePartiallyReadBook()

        for page in [199, 200] {
            await #expect(throws: ScheduleCalculationError.self) {
                try await useCase.updateReadingPlan(bookId: book.id, change: makeEndPageChange(page))
            }
        }
        #expect(try await repo.fetchBook(by: book.id) == book)

        try await useCase.updateReadingPlan(bookId: book.id, change: makeEndPageChange(201))
        #expect(try await repo.fetchBook(by: book.id).userSettings.targetEndPage == 201)
    }

    /// 400쪽 책을 1월 11일까지 200쪽 읽었고, 오늘(12일)은 아직 읽지 않은 상태
    private func makePartiallyReadBook() async -> (repo: MockBookRepo, useCase: ReadingPlanUseCase, book: FGUserBook) {
        let repo = MockBookRepo()
        let useCase = makeReadingPlanUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-12"))
        )
        var book = createTestBook(totalPages: 400)
        book.readingProgress = FGReadingProgress(
            dailyReadingRecords: ["2025-01-11": ReadingRecord(targetPages: 200, pagesRead: 200)],
            lastReadDate: makeDate("2025-01-11"),
            lastReadPage: 200
        )
        await repo.setBooks([book])
        return (repo, useCase, book)
    }

    private func makeEndPageChange(_ targetEndPage: Int) -> ReadingPlanChange {
        ReadingPlanChange(
            targetEndPage: targetEndPage,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-28"),
            excludedReadingDays: []
        )
    }

    private func makeDateTime(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int
    ) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.timeZone = Calendar.app.timeZone

        guard let date = Calendar.app.date(from: components) else {
            fatalError("Invalid date components")
        }
        return date
    }
}

private struct FixedNowDayBoundaryPolicy: DayBoundaryProviding {
    private let now: Date
    private let policy: DefaultDayBoundaryPolicy

    init(now: Date, policy: DefaultDayBoundaryPolicy = DefaultDayBoundaryPolicy()) {
        self.now = now
        self.policy = policy
    }

    func adjustedNow() -> Date {
        policy.adjustedDate(from: now)
    }
}
