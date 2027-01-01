//
//  CalendarCellModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/4/25.
//

import Foundation

/// 캘린더 셀의 상태와 로직을 관리하는 모델.
/// 시작 날짜, 종료 날짜, 제외된 날짜를 추적하고,
/// 특정 날짜의 상태를 판별하는 메서드를 제공합니다.
@Observable
final class CalendarCellModel {
    /// 날짜를 눌렀을 때 사용자에게 알려야 하는 결과
    enum SelectionNotice {
        /// 지난 날짜라 선택하지 않음
        case pastDate
        /// 선택하면 읽을 날이 없어져 선택하지 않음
        case periodWithoutReadingDays
        /// 쉬는 날을 바꿨더니 읽을 날이 없음
        case restDaysWithoutReadingDays
    }

    // MARK: - Properties

    /// 오늘 날짜 (시간 제외)
    let today: Date

    /// 날짜 계산에 사용할 캘린더 인스턴스
    private let calendar = Calendar.app

    /// 선택된 범위의 시작 날짜
    private var startDate: Date?

    /// 선택된 범위의 종료 날짜
    private var endDate: Date?

    /// 선택된 범위에서 제외된 날짜 리스트
    private var excludedDates: [Date]

    /// 선택된 날짜가 확정되었는지 여부
    private(set) var isConfirmed: Bool = false

    // MARK: - 초기화

    /// 모델 초기화
    /// - Parameters:
    ///   - today: 기준이 되는 오늘 날짜 (-4시간 조정된 날짜)
    ///   - startDate: 선택된 범위의 시작 날짜 (선택 사항)
    ///   - endDate: 선택된 범위의 종료 날짜 (선택 사항)
    ///   - excludedDates: 제외된 날짜 리스트 (선택 사항)
    ///   - isConfirmed: 선택된 날짜가 확정되었는지 여부
    init(today: Date, startDate: Date? = nil, endDate: Date? = nil, excludedDates: [Date] = [], isConfirmed: Bool = false) {
        let calendar = Calendar.app

        self.today = calendar.startOfDay(for: today)
        self.startDate = startDate.map { calendar.startOfDay(for: $0) }
        self.endDate = endDate.map { calendar.startOfDay(for: $0) }
        self.excludedDates = excludedDates.map { calendar.startOfDay(for: $0) }
        self.isConfirmed = isConfirmed
    }

    // MARK: - Public Methods

    /// 지금 고른 기간과 쉬는 날
    var selectedPeriod: ReadingPlanPeriod {
        ReadingPlanPeriod(startDate: startDate, endDate: endDate, excludedReadingDays: excludedDates)
    }

    /// 시작 날짜와 종료 날짜가 설정되었는지 확인합니다.
    /// - Returns: 두 날짜가 설정되었으면 `true`, 그렇지 않으면 `false`.
    func isRangeComplete() -> Bool {
        return startDate != nil && endDate != nil
    }

    /// 특정 날짜가 선택된 범위 내의 중간 날짜인지 확인합니다.
    /// 제외된 날짜는 중간 날짜로 간주되지 않습니다.
    /// - Parameter date: 확인할 날짜
    /// - Returns: 범위 내의 날짜이면서 제외되지 않은 경우 `true`, 아니면 `false`.
    func isBetweenSelectedDays(for date: Date) -> Bool {
        let day = calendar.startOfDay(for: date)
        guard let startDate, let endDate else { return false }
        return day > startDate && day < endDate && !excludedDates.contains(day)
    }

    /// 특정 날짜가 오늘 이전인지 확인합니다.
    /// - Parameter date: 확인할 날짜
    /// - Returns: 오늘 이전 날짜이면 `true`, 그렇지 않으면 `false`.
    func isPastDate(for date: Date) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day < today
    }

    /// 특정 날짜가 시작 날짜 또는 종료 날짜인지 확인합니다.
    /// - Parameter date: 확인할 날짜
    /// - Returns: 시작 날짜나 종료 날짜에 해당하면 `true`, 아니면 `false`.
    func isStartOrEndDate(for date: Date) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day == startDate || day == endDate
    }

    /// 특정 날짜가 시작 날짜인지 확인합니다.
    /// - Parameter date: 확인할 날짜
    /// - Returns: 시작 날짜에 해당하면 `true`, 아니면 `false`.
    func isStartDate(for date: Date) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day == startDate
    }

    /// 선택된 날짜에 따라 상태를 업데이트합니다.
    /// - Parameters:
    ///   - date: 선택된 날짜
    ///   - hasReadingDays: 기간에 읽을 날이 있는지 판단하는 클로저
    /// - Returns: 사용자에게 알릴 결과. 없으면 `nil`.
    func updateCellSelection(for date: Date, hasReadingDays: (ReadingPlanPeriod) -> Bool) -> SelectionNotice? {
        let day = calendar.startOfDay(for: date)

        guard day >= today else {
            return .pastDate
        }

        if isConfirmed {
            toggleExcludeDate(day)
            return hasReadingDays(selectedPeriod) ? nil : .restDaysWithoutReadingDays
        } else {
            let previousPeriod = selectedPeriod

            if let start = startDate, day < start {
                startDate = day
            } else if let end = endDate, day > end {
                endDate = day
            } else if let start = startDate, let end = endDate, day > start && day < end {
                endDate = day
            } else if day == startDate {
                startDate = nil
            } else if day == endDate {
                endDate = nil
            } else {
                if startDate == nil {
                    startDate = day
                } else if endDate == nil {
                    endDate = day
                }
            }

            updateExcludedDates()

            if isRangeComplete() && !hasReadingDays(selectedPeriod) {
                startDate = previousPeriod.startDate
                endDate = previousPeriod.endDate
                excludedDates = previousPeriod.excludedReadingDays
                return .periodWithoutReadingDays
            }

            return nil
        }
    }

    /// 시작 날짜와 종료 날짜를 기준으로 제외된 날짜 리스트를 업데이트합니다.
    /// 범위에 포함되지 않는 제외된 날짜를 제거합니다.
    private func updateExcludedDates() {
        guard let startDate, let endDate else { return }
        excludedDates.removeAll { date in
            date < startDate || date > endDate
        }
    }

    /// 특정 날짜를 제외 리스트에서 추가하거나 제거합니다.
    /// - Parameter date: 제외할 날짜
    func toggleExcludeDate(_ date: Date) {
        let day = calendar.startOfDay(for: date)

        guard isConfirmed else { return } // 확정되지 않은 경우 제외 불가
        guard !isStartOrEndDate(for: day) else { return } // 시작 날짜와 종료 날짜는 제외 불가

        if excludedDates.contains(day) {
            excludedDates.removeAll { $0 == day }
        } else {
            excludedDates.append(day)
        }
    }

    /// 현재 선택된 날짜 범위를 확정합니다.
    func confirmDates() {
        guard isRangeComplete() else { return }
        isConfirmed = true
    }

    func resetConfirmedDates() {
        isConfirmed = false
        excludedDates.removeAll()
    }

    // MARK: - Getter Methods

    /// 시작 날짜를 가져옵니다.
    /// - Returns: 시작 날짜 또는 `nil`
    func getStartDate() -> Date? {
        return startDate
    }

    /// 종료 날짜를 가져옵니다.
    /// - Returns: 종료 날짜 또는 `nil`
    func getEndDate() -> Date? {
        return endDate
    }

    /// 제외된 날짜 리스트를 가져옵니다.
    /// - Returns: 제외된 날짜 리스트
    func getExcludedDates() -> [Date] {
        return excludedDates
    }

    /// 현재 날짜 범위가 확정되었는지 여부를 반환합니다.
    /// - Returns: 날짜 범위가 확정되었으면 `true`, 그렇지 않으면 `false`.
    func getConfirmed() -> Bool {
        return isConfirmed
    }

    func setStartDate(_ date: Date?) {
        startDate = date
    }

    func setEndDate(_ date: Date?) {
        endDate = date
    }

    func setExcludedDates(_ dates: [Date]) {
        excludedDates = dates
    }
}
