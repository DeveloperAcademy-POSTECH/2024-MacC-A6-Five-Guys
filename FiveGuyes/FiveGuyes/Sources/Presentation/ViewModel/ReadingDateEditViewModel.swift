//
//  ReadingDateEditViewModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/13/26.
//

import Foundation
import Observation

/// 캘린더에서 고른 기간. 선택하는 중에는 시작일이나 종료일이 없을 수 있습니다.
struct ReadingPlanPeriod: Equatable {
    let startDate: Date?
    let endDate: Date?
    let excludedReadingDays: [Date]
}

@MainActor
@Observable
final class ReadingDateEditViewModel {
    enum PlanStatus: Equatable {
        case periodIncomplete
        case noRemainingDays
        case ready(pagesPerDay: Int)
    }

    private(set) var isSubmitting = false
    private(set) var targetEndPage: Int
    private(set) var planStatus: PlanStatus = .periodIncomplete

    /// 입력창에 적은 값. `applyEndPageInput()`을 부르기 전에는 계획에 반영되지 않습니다.
    var endPageInput: Int

    let lastReadPage: Int
    let minimumEndPage: Int

    var isEndPageInputValid: Bool {
        endPageInput >= minimumEndPage
    }

    var canSubmit: Bool {
        guard case .ready = planStatus else { return false }
        return !isSubmitting
    }

    private let userBook: FGUserBook
    private let readingPlanUseCase: any ReadingPlanUsing
    private var period: ReadingPlanPeriod?

    init(userBook: FGUserBook, readingPlanUseCase: any ReadingPlanUsing) {
        self.userBook = userBook
        self.readingPlanUseCase = readingPlanUseCase
        self.targetEndPage = userBook.userSettings.targetEndPage
        self.endPageInput = userBook.userSettings.targetEndPage
        self.lastReadPage = userBook.readingProgress.lastReadPage
        self.minimumEndPage = userBook.minimumTargetEndPage
    }

    func today() -> Date {
        readingPlanUseCase.today()
    }

    func updatePeriod(_ period: ReadingPlanPeriod) {
        self.period = period
        refreshPlanStatus()
    }

    func hasReadingDays(in period: ReadingPlanPeriod) -> Bool {
        guard let change = makeChange(period: period) else { return false }
        return readingPlanUseCase.remainingPlan(for: userBook, change: change).days > 0
    }

    func resetEndPageInput() {
        endPageInput = targetEndPage
    }

    func applyEndPageInput() {
        guard isEndPageInputValid else { return }
        targetEndPage = endPageInput
        refreshPlanStatus()
    }

    func submitReadingPlanUpdate() async -> Bool {
        guard canSubmit, let change = makeChange() else { return false }

        isSubmitting = true
        defer { isSubmitting = false }

        do {
            try await readingPlanUseCase.updateReadingPlan(bookId: userBook.id, change: change)
            return true
        } catch {
            print("독서 계획 수정 저장 중 오류 발생: \(error.localizedDescription)")
            return false
        }
    }

    private func refreshPlanStatus() {
        guard let change = makeChange() else {
            planStatus = .periodIncomplete
            return
        }

        let plan = readingPlanUseCase.remainingPlan(for: userBook, change: change)
        planStatus = plan.days > 0 ? .ready(pagesPerDay: plan.pagesPerDay) : .noRemainingDays
    }

    private func makeChange() -> ReadingPlanChange? {
        period.flatMap(makeChange(period:))
    }

    private func makeChange(period: ReadingPlanPeriod) -> ReadingPlanChange? {
        guard let startDate = period.startDate, let endDate = period.endDate else { return nil }

        return ReadingPlanChange(
            targetEndPage: targetEndPage,
            startDate: startDate,
            targetEndDate: endDate,
            excludedReadingDays: period.excludedReadingDays
        )
    }
}
