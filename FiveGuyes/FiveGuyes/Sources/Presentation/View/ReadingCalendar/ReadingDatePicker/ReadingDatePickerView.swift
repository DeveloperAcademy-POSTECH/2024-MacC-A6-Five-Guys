//
//  ReadingDatePickerView.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/2/25.
//

import SwiftUI

struct ReadingDatePickerView: View {
    let today: Date

    private let displayedMonths: Int = 12
    private let calendarSpacing: CGFloat = 30

    let calendarCalculator: CalendarCalculator

    @State private var toastViewModel = ToastViewModel()

    private let calendarCellManager: CalendarCellModel
    private let hasReadingDays: (ReadingPlanPeriod) -> Bool

    /// - Parameter hasReadingDays: 고른 기간에 읽을 날이 있는지 판단합니다. 새로 등록하는 책은 읽은 날이 없어 항상 있습니다.
    init(
        today: Date,
        calendarCalculator: CalendarCalculator = CalendarCalculator(),
        calendarCellManager: CalendarCellModel,
        hasReadingDays: @escaping (ReadingPlanPeriod) -> Bool = { _ in true }
    ) {
        self.today = today

        self.calendarCalculator = calendarCalculator
        self.calendarCellManager = calendarCellManager
        self.hasReadingDays = hasReadingDays
    }

    var body: some View {
        ScrollView {
            VStack(spacing: calendarSpacing) {
                ForEach(0..<displayedMonths, id: \.self) { monthOffset in
                    let month = calendarCalculator.addMonths(to: today, by: monthOffset)

                    CalendarGridView(
                        month: month,
                        calendarCalculator: calendarCalculator,
                        calendarCellModel: calendarCellManager,
                        toastViewModel: toastViewModel,
                        hasReadingDays: hasReadingDays
                    )
                        .padding(.top, 20)
                        .padding(.bottom, 10)
                }
            }
            .padding(.horizontal, 20)
        }
        .overlay(alignment: .bottom) {
            ToastView(viewModel: toastViewModel)
                .padding(.bottom, 21)
        }
        .scrollIndicators(.hidden)
    }
}

#if DEBUG
#Preview("기본 상태") {
    let today = DefaultReadingDateProvider().today()
    ReadingDatePickerView(
        today: today,
        calendarCalculator: CalendarCalculator(),
        calendarCellManager: CalendarCellModel(today: today)
    )
}

#Preview("기간 확정 상태") {
    let today = DefaultReadingDateProvider().today()
    let calendar = Calendar.app
    let startDate = calendar.date(byAdding: .day, value: 1, to: today) ?? today
    let endDate = calendar.date(byAdding: .day, value: 10, to: today) ?? today

    ReadingDatePickerView(
        today: today,
        calendarCalculator: CalendarCalculator(),
        calendarCellManager: CalendarCellModel(
            today: today,
            startDate: startDate,
            endDate: endDate,
            excludedDates: [],
            isConfirmed: true
        )
    )
}
#endif
