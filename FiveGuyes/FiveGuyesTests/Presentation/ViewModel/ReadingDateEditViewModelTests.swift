//
//  ReadingDateEditViewModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("ReadingDateEditViewModel 테스트")
@MainActor
struct ReadingDateEditViewModelTests {
    @Test("ReadingDateEditViewModel: updateReadingPlan 성공 시 true 반환")
    func readingDateEdit_success() async {
        let book = makeBook()
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        let today = makeDate("2025-01-02")
        readingPlanUseCase.todayValue = today
        let viewModel = ReadingDateEditViewModel(
            userBook: book,
            readingPlanUseCase: readingPlanUseCase
        )
        viewModel.updatePeriod(makePeriod())

        let isUpdated = await viewModel.submitReadingPlanUpdate()

        #expect(isUpdated)
        #expect(readingPlanUseCase.updateReadingPlanCallCount == 1)
        #expect(viewModel.today() == today)
    }

    @Test("ReadingDateEditViewModel: 실패 시 false 반환")
    func readingDateEdit_failure() async {
        let book = makeBook()
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        readingPlanUseCase.updateReadingPlanError = TestError.forced
        let viewModel = ReadingDateEditViewModel(
            userBook: book,
            readingPlanUseCase: readingPlanUseCase
        )
        viewModel.updatePeriod(makePeriod())

        let isUpdated = await viewModel.submitReadingPlanUpdate()

        #expect(!isUpdated)
        #expect(readingPlanUseCase.updateReadingPlanCallCount == 1)
    }

    @Test("ReadingDateEditViewModel: 중복 제출 시 두 번째 요청 무시")
    func readingDateEdit_duplicateSubmit_ignored() async {
        let book = makeBook()
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        readingPlanUseCase.updateReadingPlanDelayNanoseconds = 200_000_000

        let viewModel = ReadingDateEditViewModel(
            userBook: book,
            readingPlanUseCase: readingPlanUseCase
        )
        viewModel.updatePeriod(makePeriod())

        let firstTask = Task {
            await viewModel.submitReadingPlanUpdate()
        }
        #expect(await waitUntil { viewModel.isSubmitting })
        let second = await viewModel.submitReadingPlanUpdate()
        _ = await firstTask.value

        #expect(!second)
        #expect(readingPlanUseCase.updateReadingPlanCallCount == 1)
    }

    @Test("ReadingDateEditViewModel: 읽은 쪽 이하는 적용하지 않고, 큰 값은 저장할 계획에 반영한다")
    func readingDateEdit_endPageInput() async {
        let book = makeBook()
        let minimumPage = book.minimumTargetEndPage
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        let viewModel = ReadingDateEditViewModel(userBook: book, readingPlanUseCase: readingPlanUseCase)
        viewModel.updatePeriod(makePeriod())

        viewModel.endPageInput = minimumPage - 1
        viewModel.applyEndPageInput()
        #expect(!viewModel.isEndPageInputValid)
        #expect(viewModel.targetEndPage == book.userSettings.targetEndPage)

        viewModel.endPageInput = minimumPage
        viewModel.applyEndPageInput()
        #expect(viewModel.targetEndPage == minimumPage)
        let isUpdated = await viewModel.submitReadingPlanUpdate()
        #expect(isUpdated)
        #expect(readingPlanUseCase.lastChange?.targetEndPage == minimumPage)
    }

    @Test("ReadingDateEditViewModel: 기간이 비었거나 남은 날이 없으면 저장을 막는다")
    func readingDateEdit_blocksWithoutRemainingDays() async {
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        let viewModel = ReadingDateEditViewModel(userBook: makeBook(), readingPlanUseCase: readingPlanUseCase)

        viewModel.updatePeriod(ReadingPlanPeriod(startDate: makeDate("2025-01-01"), endDate: nil, excludedReadingDays: []))
        #expect(viewModel.planStatus == .periodIncomplete)
        #expect(!viewModel.canSubmit)

        readingPlanUseCase.remainingPlanResult = RemainingReadingPlan(days: 0, pagesPerDay: 0)
        viewModel.updatePeriod(makePeriod())
        #expect(viewModel.planStatus == .noRemainingDays)
        let isUpdated = await viewModel.submitReadingPlanUpdate()
        #expect(!isUpdated)
        #expect(readingPlanUseCase.updateReadingPlanCallCount == 0)

        readingPlanUseCase.remainingPlanResult = RemainingReadingPlan(days: 2, pagesPerDay: 15)
        viewModel.updatePeriod(makePeriod())
        #expect(viewModel.planStatus == .ready(pagesPerDay: 15))
        #expect(viewModel.canSubmit)
    }

    @Test("ReadingDateEditViewModel: 기간을 반영하기 전에 읽을 날이 있는지 확인할 수 있다")
    func readingDateEdit_hasReadingDays() {
        let readingPlanUseCase = ReadingPlanUseCaseStub()
        let viewModel = ReadingDateEditViewModel(userBook: makeBook(), readingPlanUseCase: readingPlanUseCase)

        #expect(viewModel.hasReadingDays(in: makePeriod()))
        #expect(viewModel.planStatus == .periodIncomplete)

        readingPlanUseCase.remainingPlanResult = RemainingReadingPlan(days: 0, pagesPerDay: 0)
        #expect(!viewModel.hasReadingDays(in: makePeriod()))
    }

    private func makePeriod() -> ReadingPlanPeriod {
        ReadingPlanPeriod(
            startDate: makeDate("2025-01-01"),
            endDate: makeDate("2025-01-31"),
            excludedReadingDays: []
        )
    }
}
