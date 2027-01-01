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
    private(set) var isSubmitting = false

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
            guard record.pagesRead > 0, let readDay = ReadingDateKey(parsing: key) else { return false }
            return readDay >= today.readingDateKey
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

    func submit(bookId: UUID) async -> SubmitOutcome {
        guard !isSubmitting else { return .none }

        isSubmitting = true
        let pagesRead = pagesToReadToday
        defer { isSubmitting = false }

        do {
            let result = try await dailyReadingUseCase.recordReading(
                bookId: bookId,
                pagesRead: pagesRead
            )

            switch result {
            case .recorded, .dateExtended:
                return .popToRoot
            case .completed(let updatedBook):
                try await bookCompletionUseCase.completeBook(
                    id: bookId,
                    review: ""
                )
                return .completionCelebration(book: updatedBook)
            case .exceedsTarget:
                showTargetExceededAlert = true
                return .none
            }
        } catch {
            print("독서 기록 저장 중 오류 발생: \(error.localizedDescription)")
            return .none
        }
    }
}
