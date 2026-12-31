//
//  WeeklyProgressCalendar.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/6/24.
//

import SwiftUI

struct WeeklyProgressCalendar: View {
    @State private var allWeekStartDates: [Date] = []
    @State private var currentWeekPageIndex: Int = 0

    @State private var lastWeekIndex = 0
    @State private var lastDayIndex = 0

    let daysOfWeek = ["일", "월", "화", "수", "목", "금", "토"]

    var userBook: FGUserBook
    let today: Date

    private var todayIndex: Int {
        Calendar.app.getWeekdayIndex(from: today)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {

                HStack(spacing: .zero) {
                    ForEach(Array(allWeekStartDates.enumerated()), id: \.offset) { weekPageIndex, weekStartDate in

                        let weeklyRecords = userBook.readingProgress.weeklyRecords(from: weekStartDate)

                        HStack(spacing: 0) { // 셀 간격을 없앰으로써 연결된 배경처럼 보이게 설정
                            ForEach(0..<daysOfWeek.count, id: \.self) { dayIndex in
                                let record = weeklyRecords[dayIndex]
                                VStack(spacing: 10) {

                                    dayTextView(daysOfWeek[dayIndex])

                                    if weekPageIndex == currentWeekPageIndex { // 이번 주
                                        currentWeekView(dayIndex: dayIndex, todayIndex: todayIndex, weekPageIndex: weekPageIndex, record: record)
                                            .frame(height: 40)
                                    } else if weekPageIndex < currentWeekPageIndex { // 과거
                                        pastWeekView(dayIndex: dayIndex, record: record)
                                            .frame(height: 40)

                                    } else { // 미래
                                        futureWeekView(dayIndex: dayIndex, weekPageIndex: weekPageIndex, record: record)
                                            .frame(height: 40)

                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .id(weekPageIndex)
                        .containerRelativeFrame(.horizontal, count: allWeekStartDates.count, span: allWeekStartDates.count, spacing: 0)
                        .scrollTargetLayout()
                    }
                }
            }
            .padding(16)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .inset(by: 0.5)
                    .stroke(Color.Separators.green, lineWidth: 1)
            }
            .scrollTargetBehavior(.paging)
            .onAppear(perform: updateWeeks)
            // 계획을 수정하고 홈으로 돌아오면 화면이 나타난 뒤에 새 기간이 들어온다.
            .onChange(of: userBook.userSettings, updateWeeks)
            // 앱을 켜 둔 채 날짜가 바뀐 뒤 돌아오면 화면이 다시 나타나지 않고 오늘만 바뀐다.
            .onChange(of: today.readingDateKey, updateWeeks)
            .onChange(of: currentWeekPageIndex) {
                DispatchQueue.main.async {
                    proxy.scrollTo(currentWeekPageIndex, anchor: .center)
                }
            }
        }
    }

    // MARK: - Views
    private func dayTextView(_ text: String) -> some View {
        Text(text) // 요일 표시
            .fontStyle(.caption1)
            .foregroundStyle(Color.Labels.tertiaryBlack3)
            .frame(height: 18)
    }

    private func pastWeekView(dayIndex: Int, record: ReadingRecord?) -> some View {
        ZStack {
            backgroundForPastWeek(dayIndex: dayIndex)
            pastWeekText(record: record)
        }
    }

    private func currentWeekView(
        dayIndex: Int,
        todayIndex: Int,
        weekPageIndex: Int,
        record: ReadingRecord?
    ) -> some View {
        ZStack {
            backgroundForCurrentWeek(dayIndex: dayIndex, todayIndex: todayIndex)

            if isLastDay(weekPageIndex: weekPageIndex, dayIndex: dayIndex) {
                completionImage
            } else {
                textForCurrentWeek(record, dayIndex: dayIndex, todayIndex: todayIndex)
            }
        }
    }

    private func futureWeekView(
        dayIndex: Int,
        weekPageIndex: Int,
        record: ReadingRecord?
    ) -> some View {
        ZStack {
            backgroundForFutureWeek()

            if isLastDay(weekPageIndex: weekPageIndex, dayIndex: dayIndex) {
                completionImage
            } else {
                futureWeekText(record: record)
            }
        }
    }

    private var completionImage: some View {
        Image("completionGreenFlag")
            .resizable()
            .scaledToFit()
            .overlay(
                Text("완독")
                    .fontStyle(.caption1, weight: .semibold)
                    .foregroundStyle(Color.Fills.white)
                    .padding(.bottom, 1)
                    .padding(.leading, 2)
            )
    }

    // MARK: - Background Handlers
    @ViewBuilder
    private func backgroundForPastWeek(dayIndex: Int) -> some View {
        if dayIndex == 0 { // 일요일
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(Color.Fills.white)
                    Rectangle().fill(Color.Fills.lightGreen)
                }
                Circle().fill(Color.Fills.lightGreen)
            }
        } else if dayIndex == 6 { // 토요일
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(Color.Fills.lightGreen)
                    Rectangle().fill(Color.Fills.white)
                }
                Circle().fill(Color.Fills.lightGreen)
            }
        } else {
            Rectangle().fill(Color.Fills.lightGreen)
        }
    }

    @ViewBuilder
    private func backgroundForCurrentWeek(dayIndex: Int, todayIndex: Int) -> some View {
        if dayIndex == todayIndex {
            HStack(spacing: 0) {
                Rectangle().fill(Color.Fills.lightGreen)
                Rectangle().fill(Color.Fills.white)
            }
        } else if dayIndex == 0 {
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(Color.Fills.white)
                    Rectangle().fill(Color.Fills.lightGreen)
                }
                Circle().fill(Color.Fills.lightGreen)
            }
        } else if dayIndex < todayIndex {
            Rectangle().fill(Color.Fills.lightGreen)
        } else {
            Rectangle().fill(Color.Fills.white) // 기본 배경
        }
    }

    private func backgroundForFutureWeek() -> some View {
        Rectangle().fill(Color.Fills.white) // 미래 상태의 기본 배경
    }

    // MARK: - Text Handlers
    @ViewBuilder
    private func pastWeekText(record: ReadingRecord?) -> some View {
        if let record {
            let hasCompletedToday = record.pagesRead == record.targetPages
            Text(hasCompletedToday ? "\(record.pagesRead)" : "•")
                .fontStyle(.title3)
                .foregroundStyle(Color.Labels.quaternaryBlack4)
        } else {
            Text("")
        }
    }

    @ViewBuilder
    private func textForCurrentWeek(_ record: ReadingRecord?, dayIndex: Int, todayIndex: Int) -> some View {
        if let record {
            let hasCompletedToday = record.pagesRead == record.targetPages

            if dayIndex < todayIndex {
                Text(hasCompletedToday ? "\(record.pagesRead)" : "•")
                    .fontStyle(.title3)
                    .foregroundStyle(Color.Labels.quaternaryBlack4)
            } else if dayIndex == todayIndex {
                ZStack {
                    Circle().fill(hasCompletedToday ? Color.Colors.green1 : Color.Separators.green)

                    Text("\(record.targetPages)")
                        .fontStyle(.title3, weight: .semibold)
                        .foregroundStyle(Color.Fills.white)
                }
            } else {
                Text("\(record.targetPages)")
                    .fontStyle(.title3)
                    .foregroundStyle(Color.Labels.secondaryBlack2)
            }
        } else {
            if dayIndex == todayIndex {
                Circle().fill(Color.Separators.green)
            }
        }
    }

    private func futureWeekText(record: ReadingRecord?) -> some View {
        Group {
            if let record {
                Text("\(record.targetPages)")
            } else {
                Text("")
            }
        }
        .fontStyle(.title3)
        .foregroundStyle(Color.Labels.secondaryBlack2)
    }

    // MARK: - Method
    /// 책의 기간에 맞춰 표시할 주, 이번 주 위치, 마지막 독서일 위치를 다시 계산합니다.
    private func updateWeeks() {
        allWeekStartDates = userBook.userSettings.weeklyStartDates(today: today)

        let todayWeekIndex = allWeekStartDates.firstIndex {
            return Calendar.app.isDate(today, equalTo: $0, toGranularity: .weekOfYear)
        }

        if let todayWeekIndex {
            currentWeekPageIndex = todayWeekIndex
        }

        calculateLastWeekAndDayIndex(
            totalWeeks: allWeekStartDates.count,
            targetEndDate: userBook.userSettings.targetEndDate
        )
    }

    /// 마지막 독서일의 주 인덱스와 요일 인덱스를 계산하여 저장합니다.
    /// - Parameters:
    ///   - totalWeeks: 전체 주의 개수.
    ///   - targetEndDate: 목표 종료 날짜.
    private func calculateLastWeekAndDayIndex(totalWeeks: Int, targetEndDate: Date) {
        lastWeekIndex = totalWeeks - 1
        lastDayIndex = Calendar.app.getWeekdayIndex(from: targetEndDate)
    }

    /// 특정 주와 요일 인덱스가 마지막 독서일과 일치하는지 확인합니다.
    /// - Parameters:
    ///   - weekPageIndex: 현재 주의 페이지 인덱스.
    ///   - dayIndex: 현재 요일의 인덱스.
    /// - Returns: 주와 요일 인덱스가 마지막 독서일과 동일하면 `true`, 그렇지 않으면 `false`.
    private func isLastDay(weekPageIndex: Int, dayIndex: Int) -> Bool {
        return weekPageIndex == lastWeekIndex && dayIndex == lastDayIndex
    }
}

#Preview {
    WeeklyProgressCalendar(
        userBook: .dummy,
        today: DefaultReadingDateProvider().today()
    )
}
