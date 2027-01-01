//
//  DailyProgressViewModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("DailyProgressViewModel 테스트")
@MainActor
struct DailyProgressViewModelTests {
    @Test("DailyProgressViewModel: 목표 초과 입력 시 제출 차단")
    func dailyProgress_overTarget_preventsSubmit() {
        let dailyReadingUseCase = DailyReadingUseCaseStub()
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 101

        let canSubmit = viewModel.requestSubmit(targetEndPage: 100)

        #expect(!canSubmit)
        #expect(viewModel.showTargetExceededAlert)
    }

    @Test("DailyProgressViewModel: 오늘 기록보다 더 읽은 쪽이 있으면 그 쪽을 기본값으로 채운다", arguments: [
        (0, 46), // 오늘 아직 읽지 않음: 오늘 목표
        (20, 60) // 서쪽으로 이동해 전날에 60쪽까지 읽은 뒤 이미 20쪽을 기록한 날이 됨
    ])
    func dailyProgress_preloadPages(pagesReadToday: Int, expectedPages: Int) {
        let today = makeDate("2025-01-10")
        let dailyReadingUseCase = DailyReadingUseCaseStub()
        dailyReadingUseCase.todayValue = today
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: BookCompletionUseCaseStub()
        )
        let base = makeBook()
        let book = FGUserBook(
            id: base.id,
            bookMetaData: base.bookMetaData,
            userSettings: base.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: [
                    "2025-01-10": ReadingRecord(
                        targetPages: pagesReadToday > 0 ? pagesReadToday : 46,
                        pagesRead: pagesReadToday
                    )
                ],
                lastReadDate: makeDate("2025-01-09"),
                lastReadPage: pagesReadToday > 0 ? 60 : 20
            ),
            completionStatus: base.completionStatus
        )

        viewModel.preloadPages(userBook: book)

        #expect(viewModel.pagesToReadToday == expectedPages)
    }

    @Test("DailyProgressViewModel: 오늘보다 뒤 날짜에 읽은 기록이 있으면 마지막으로 읽은 쪽부터 채운다", arguments: [
        ("2025-01-10", 30, 60), // 서쪽으로 이동해 전날이 됐는데, 그날의 옛 목표(30쪽)가 남아 있음
        ("2025-01-10", 0, 60), // 그날의 계획이 없음
        ("٢٠٢٥-٠١-١٠", 0, 60), // 옛 버전이 다른 숫자로 저장한 키
        ("2025-01-08", 0, 0) // 시간대 이동 없이 오늘 계획이 없음
    ])
    func dailyProgress_preloadPages_afterMovingWest(lastReadKey: String, todayTarget: Int, expectedPages: Int) {
        let dailyReadingUseCase = DailyReadingUseCaseStub()
        dailyReadingUseCase.todayValue = makeDate("2025-01-09")
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: BookCompletionUseCaseStub()
        )
        let base = makeBook()
        var records = [lastReadKey: ReadingRecord(targetPages: 60, pagesRead: 60)]
        if todayTarget > 0 {
            records["2025-01-09"] = ReadingRecord(targetPages: todayTarget, pagesRead: 0)
        }
        let book = FGUserBook(
            id: base.id,
            bookMetaData: base.bookMetaData,
            userSettings: base.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: records,
                lastReadDate: makeDate("2025-01-08"),
                lastReadPage: 60
            ),
            completionStatus: base.completionStatus
        )

        viewModel.preloadPages(userBook: book)

        #expect(viewModel.pagesToReadToday == expectedPages)
    }

    @Test("DailyProgressViewModel: 완독 결과일 때 완독 화면 이동 결과 반환")
    func dailyProgress_completedOutcome() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        let today = makeDate("2025-01-03")
        dailyReadingUseCase.todayValue = today
        dailyReadingUseCase.recordReadingResult = .completed(updatedBook: book)

        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 300

        let outcome = await viewModel.submit(book)

        switch outcome {
        case .completionCelebration(let updatedBook):
            #expect(updatedBook.id == book.id)
        default:
            Issue.record("Expected .completionCelebration, got \(outcome)")
        }
        #expect(dailyReadingUseCase.recordReadingCallCount == 1)
        #expect(bookCompletionUseCase.completeBookCallCount == 1)
        #expect(bookCompletionUseCase.completeBookInputs.first?.id == book.id)
        #expect(bookCompletionUseCase.completeBookInputs.first?.review == "")
        #expect(viewModel.today() == today)
        #expect(!viewModel.isSubmitting)
    }

    @Test("DailyProgressViewModel: 실패 시 none 반환 및 submitting 해제")
    func dailyProgress_failure_returnsNone() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingError = TestError.forced

        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 120

        let outcome = await viewModel.submit(book)

        if case .none = outcome {
            #expect(dailyReadingUseCase.recordReadingCallCount == 1)
            #expect(bookCompletionUseCase.completeBookCallCount == 0)
            #expect(!viewModel.isSubmitting)
        } else {
            Issue.record("Expected .none on failure")
        }
    }

    @Test("DailyProgressViewModel: 중복 제출 시 두 번째 요청 무시")
    func dailyProgress_duplicateSubmit_ignored() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingResult = .recorded(updatedBook: book)
        let startedSignal = AsyncSignal()
        let gate = AsyncGate()
        dailyReadingUseCase.recordReadingGate = gate
        dailyReadingUseCase.onRecordReadingStart = {
            await startedSignal.signal()
        }

        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 10

        let firstTask = Task {
            await viewModel.submit(book)
        }
        await startedSignal.wait()
        let second = await viewModel.submit(book)
        await gate.open()
        _ = await firstTask.value

        if case .none = second {
            #expect(dailyReadingUseCase.recordReadingCallCount == 1)
            #expect(bookCompletionUseCase.completeBookCallCount == 0)
        } else {
            Issue.record("Expected second submit to return .none while submitting")
        }
    }

    @Test("DailyProgressViewModel: recorded/dateExtended/exceedsTarget 경로에서는 완독 확정 미호출")
    func dailyProgress_nonCompletedOutcome_doesNotCallCompleteBook() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 50

        dailyReadingUseCase.recordReadingResult = .recorded(updatedBook: book)
        _ = await viewModel.submit(book)

        dailyReadingUseCase.recordReadingResult = .dateExtended
        _ = await viewModel.submit(book)

        dailyReadingUseCase.recordReadingResult = .exceedsTarget(currentTarget: 300)
        _ = await viewModel.submit(book)

        #expect(bookCompletionUseCase.completeBookCallCount == 0)
    }

    @Test("DailyProgressViewModel: 완독 확정 실패 시 none 반환")
    func dailyProgress_completionFinalizeFailure_returnsNone() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingResult = .completed(updatedBook: book)
        bookCompletionUseCase.completeBookError = TestError.forced

        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )
        viewModel.pagesToReadToday = 300

        let outcome = await viewModel.submit(book)

        if case .none = outcome {
            #expect(dailyReadingUseCase.recordReadingCallCount == 1)
            #expect(bookCompletionUseCase.completeBookCallCount == 1)
            #expect(!viewModel.isSubmitting)
        } else {
            Issue.record("Expected .none on completion finalize failure")
        }
    }

    @Test("DailyProgressViewModel: 다른 기기에서 기록이 바뀌었으면 알리고 화면에 남는다")
    func dailyProgress_changedSinceShown_showsAlert() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingResult = .changedSinceShown
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )

        let outcome = await viewModel.submit(book)

        guard case .none = outcome else {
            Issue.record("Expected .none, got \(outcome)")
            return
        }
        #expect(viewModel.showRecordChangedAlert)
        #expect(bookCompletionUseCase.completeBookCallCount == 0)
    }

    @Test("DailyProgressViewModel: 저장한 뒤 읽을 쪽이 남은 새 계획을 받았으면 축하하지 않고 알린다")
    func dailyProgress_planChangedBeforeCompletion_showsAlert() async {
        let book = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingResult = .completed(updatedBook: book)
        bookCompletionUseCase.completeFinishedBookResult = false
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )

        let outcome = await viewModel.submit(book)

        guard case .none = outcome else {
            Issue.record("Expected .none, got \(outcome)")
            return
        }
        #expect(viewModel.showRecordChangedAlert)
    }

    @Test("DailyProgressViewModel: 완독 처리에 실패해 다시 시도하면 이 화면에서 저장한 책과 비교한다")
    func dailyProgress_retryAfterCompletionFailure_comparesWithSavedBook() async {
        let book = makeBook()
        let savedBook = makeBook()
        let dailyReadingUseCase = DailyReadingUseCaseStub(book: book)
        let bookCompletionUseCase = BookCompletionUseCaseStub()
        dailyReadingUseCase.recordReadingResult = .completed(updatedBook: savedBook)
        bookCompletionUseCase.completeBookError = TestError.forced
        let viewModel = DailyProgressViewModel(
            dailyReadingUseCase: dailyReadingUseCase,
            bookCompletionUseCase: bookCompletionUseCase
        )

        _ = await viewModel.submit(book)
        _ = await viewModel.submit(book)

        #expect(dailyReadingUseCase.shownBooks == [book, savedBook])
    }
}
