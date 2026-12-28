//
//  BookManagementUseCasesEndPageTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2026-12-29.
//

@testable import FiveGuyes
import Foundation
import Testing

extension BookManagementUseCasesTests {
    @Test("마지막 쪽을 늘리면 읽은 기록은 유지하고 남은 쪽만 남은 날에 나눈다")
    func testUpdateReadingPlanChangesEndPage() async throws {
        let repo = MockBookRepo()
        let (useCase, book) = await makePartiallyReadBook(in: repo)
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
        let repo = MockBookRepo()
        let (useCase, book) = await makePartiallyReadBook(in: repo)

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
    private func makePartiallyReadBook(in repo: MockBookRepo) async -> (useCase: ReadingPlanUseCase, book: FGUserBook) {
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
        return (useCase, book)
    }

    private func makeEndPageChange(_ targetEndPage: Int) -> ReadingPlanChange {
        ReadingPlanChange(
            targetEndPage: targetEndPage,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-28"),
            excludedReadingDays: []
        )
    }
}
