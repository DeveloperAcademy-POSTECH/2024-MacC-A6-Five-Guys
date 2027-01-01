//
//  CalendarCellModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2027-01-01.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("CalendarCellModel 테스트")
@MainActor
struct CalendarCellModelTests {
    /// 1월 9일이 오늘이고 9일과 10일을 이미 읽어, 종료일이 11일 이후여야 읽을 날이 있는 상황
    private let needsEndAfterTenth: (ReadingPlanPeriod) -> Bool = { period in
        period.endDate.map { $0.readingDateKey.rawValue > "2025-01-10" } ?? false
    }

    @Test("읽을 날이 없어지는 종료일을 누르면 고르지 않고 이전 기간을 유지한다")
    func select_periodWithoutReadingDays_keepsPreviousPeriod() {
        let model = makeModel(excludedDays: ["2025-01-12"])
        let previousPeriod = model.selectedPeriod

        let notice = model.updateCellSelection(for: makeDate("2025-01-10"), hasReadingDays: needsEndAfterTenth)

        #expect(notice == .periodWithoutReadingDays)
        #expect(model.selectedPeriod == previousPeriod)
    }

    @Test("읽을 날이 있는 종료일과 선택 해제는 그대로 반영하고 알리지 않는다")
    func select_periodWithReadingDays_updates() {
        let model = makeModel()

        #expect(model.updateCellSelection(for: makeDate("2025-01-11"), hasReadingDays: needsEndAfterTenth) == nil)
        #expect(model.getEndDate() == makeDate("2025-01-11"))

        #expect(model.updateCellSelection(for: makeDate("2025-01-11"), hasReadingDays: needsEndAfterTenth) == nil)
        #expect(model.getEndDate() == nil)
    }

    @Test("쉬는 날을 골라 읽을 날이 없어지면 선택은 반영하고 알린다")
    func toggleRestDay_withoutReadingDays_notifies() {
        let model = makeModel(isConfirmed: true)
        let restDay = makeDate("2025-01-10")
        let hasReadingDays: (ReadingPlanPeriod) -> Bool = { !$0.excludedReadingDays.contains(restDay) }

        #expect(model.updateCellSelection(for: restDay, hasReadingDays: hasReadingDays) == .restDaysWithoutReadingDays)
        #expect(model.getExcludedDates() == [restDay])

        #expect(model.updateCellSelection(for: restDay, hasReadingDays: hasReadingDays) == nil)
        #expect(model.getExcludedDates().isEmpty)
    }

    @Test("지난 날짜는 고르지 않고 알린다")
    func select_pastDate_notifies() {
        let model = makeModel()
        let previousPeriod = model.selectedPeriod

        #expect(model.updateCellSelection(for: makeDate("2025-01-08"), hasReadingDays: { _ in true }) == .pastDate)
        #expect(model.selectedPeriod == previousPeriod)
    }

    private func makeModel(excludedDays: [String] = [], isConfirmed: Bool = false) -> CalendarCellModel {
        CalendarCellModel(
            today: makeDate("2025-01-09"),
            startDate: makeDate("2025-01-08"),
            endDate: makeDate("2025-01-13"),
            excludedDates: excludedDays.map { makeDate($0) },
            isConfirmed: isConfirmed
        )
    }
}
