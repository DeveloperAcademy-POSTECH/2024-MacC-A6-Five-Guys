//
//  DailyProgressViewModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/13/26.
//

import Foundation
import Observation

@MainActor
@Observable
final class DailyProgressViewModel {
    enum SubmitOutcome {
        case none
        case popToRoot
        case completionCelebration(book: FGUserBook)
    }

    var pagesToReadToday: Int = 0
    var showTargetExceededAlert = false
    var showRecordChangedAlert = false
    private(set) var isSubmitting = false

    /// 이 화면에서 저장했지만 완독 처리가 끝나지 않은 책. 다시 시도할 때 다른 기기의 변경으로 보지 않는다.
    private var savedBook: FGUserBook?

    private let dailyReadingUseCase: any DailyReadingUsing
    private let bookCompletionUseCase: any BookCompletionUsing

    init(
        dailyReadingUseCase: any DailyReadingUsing,
        bookCompletionUseCase: any BookCompletionUsing
    ) {
        self.dailyReadingUseCase = dailyReadingUseCase
        self.bookCompletionUseCase = bookCompletionUseCase
    }

    func today() -> Date {
        dailyReadingUseCase.today()
    }

    func preloadPages(userBook: FGUserBook) {
        let today = dailyReadingUseCase.today()
        let progress = userBook.readingProgress
        let todayRecord = progress.getDailyReadingRecord(for: today)
        let hasReadTodayOrLater = progress.dailyReadingRecords.contains { key, record in
            record.pagesRead > 0 && ReadingDateKey.fromStoredKey(key) >= today.readingDateKey
        }

        // 시간대가 바뀌면 오늘 기록이나 목표보다 다른 날에 더 읽은 쪽이 있을 수 있다. 그대로 저장해도 진도가 뒤로 가지 않게 한다.
        if hasReadTodayOrLater {
            pagesToReadToday = max(todayRecord?.targetPages ?? 0, progress.lastReadPage)
        } else if let todayRecord {
            pagesToReadToday = todayRecord.targetPages
        }
    }

    func requestSubmit(targetEndPage: Int) -> Bool {
        if pagesToReadToday > targetEndPage {
            showTargetExceededAlert = true
            return false
        }
        return true
    }

    func applyMaximumTargetPages(_ targetEndPage: Int) {
        pagesToReadToday = targetEndPage
    }

    func submit(_ book: FGUserBook) async -> SubmitOutcome {
        guard !isSubmitting else { return .none }

        isSubmitting = true
        let pagesRead = pagesToReadToday
        defer { isSubmitting = false }

        do {
            let result = try await dailyReadingUseCase.recordReading(
                bookId: book.id,
                pagesRead: pagesRead,
                shownBook: savedBook ?? book
            )

            switch result {
            case .recorded, .dateExtended:
                return .popToRoot
            case .completed(let updatedBook):
                savedBook = updatedBook
                guard try await bookCompletionUseCase.completeFinishedBook(id: book.id) else {
                    showRecordChangedAlert = true
                    return .none
                }
                return .completionCelebration(book: updatedBook)
            case .exceedsTarget:
                showTargetExceededAlert = true
                return .none
            case .changedSinceShown:
                showRecordChangedAlert = true
                return .none
            }
        } catch {
            print("독서 기록 저장 중 오류 발생: \(error.localizedDescription)")
            return .none
        }
    }
}
