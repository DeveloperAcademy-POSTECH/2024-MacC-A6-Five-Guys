//
//  ReadingScheduleCalculatorRescheduleTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

extension ReadingScheduleCalculatorTests {
    @Test("adjustFutureTargets - 정상 재조정")
    func adjustFutureTargets_normal() throws {
        let settings = makeSettings(
            startPage: 1,
            targetEndPage: 100,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-14")
        )

        let progress = try makeProgressWithReadingHistory(
            startDate: makeDate("2025-01-10"),
            endDate: makeDate("2025-01-14"),
            readDates: [
                makeDate("2025-01-10"): 30
            ]
        )

        let result = try calculator.adjustFutureTargets(
            settings: settings,
            progress: progress,
            fromDate: makeDate("2025-01-10")
        )

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 30)
        #expect(result.dailyReadingRecords["2025-01-11"]?.pagesRead == 0)
        #expect(result.dailyReadingRecords["2025-01-11"]?.targetPages == 47)
        #expect(result.dailyReadingRecords["2025-01-14"]?.targetPages == 100)
    }

    @Test("adjustFutureTargets - 유효 독서일 0일이면 calculationFailed")
    func adjustFutureTargets_noValidDays_throwsCalculationFailed() {
        let settings = makeSettings(
            startPage: 1,
            targetEndPage: 100,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-10"),
            excludedReadingDays: [makeDate("2025-01-10")]
        )

        let progress = FGReadingProgress(
            dailyReadingRecords: [
                makeDate("2025-01-09").readingDateKey.rawValue: ReadingRecord(targetPages: 10, pagesRead: 10)
            ],
            lastReadDate: makeDate("2025-01-09"),
            lastReadPage: 10
        )

        do {
            _ = try calculator.adjustFutureTargets(
                settings: settings,
                progress: progress,
                fromDate: makeDate("2025-01-09")
            )
            Issue.record("Expected calculationFailed error but succeeded")
        } catch let error as ScheduleCalculationError {
            switch error {
            case .calculationFailed(let underlying):
                guard let mathError = underlying as? PageMathCalculator.MathError else {
                    Issue.record("Expected PageMathCalculator.MathError as underlying")
                    return
                }

                #expect({
                    if case .divisionByZero = mathError { return true }
                    return false
                }(), "Expected divisionByZero, got \(mathError)")
            default:
                Issue.record("Expected calculationFailed, got \(error)")
            }
        } catch {
            Issue.record("Expected ScheduleCalculationError, got \(error)")
        }
    }

    @Test("rescheduleOnAppOpen - 정상 재분배")
    func rescheduleOnAppOpen_normal() throws {
        let settings = makeSettings(
            startPage: 1,
            targetEndPage: 100,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-19")
        )

        let progress = try makeProgressWithReadingHistory(
            startDate: makeDate("2025-01-10"),
            endDate: makeDate("2025-01-19"),
            readDates: [
                makeDate("2025-01-10"): 10
            ]
        )

        #expect(progress.dailyReadingRecords["2025-01-10"]?.pagesRead == 10)
        #expect(progress.dailyReadingRecords["2025-01-11"]?.pagesRead == 0)
        #expect(progress.dailyReadingRecords.count == 10)

        let result = try calculator.rescheduleOnAppOpen(
            settings: settings,
            progress: progress,
            today: makeDate("2025-01-13")
        )

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 10)
        #expect(result.dailyReadingRecords["2025-01-10"]?.targetPages == 10)
        #expect(result.dailyReadingRecords["2025-01-13"]?.targetPages == 22)
        #expect(result.dailyReadingRecords["2025-01-14"]?.targetPages == 35)
        #expect(result.dailyReadingRecords["2025-01-19"]?.targetPages == 100)
    }

    @Test("rescheduleOnAppOpen - targetDatePassed 에러")
    func rescheduleOnAppOpen_targetDatePassed() throws {
        let settings = makeSettings(
            startPage: 1,
            targetEndPage: 100,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-15")
        )

        let progress = try calculator.createInitialSchedule(settings: settings)

        #expect(throws: ScheduleCalculationError.self) {
            try calculator.rescheduleOnAppOpen(
                settings: settings,
                progress: progress,
                today: makeDate("2025-01-20")
            )
        }
    }

    @Test("rescheduleOnAppOpen - 오늘 이미 읽음")
    func rescheduleOnAppOpen_alreadyReadToday() throws {
        let settings = makeSettings(
            startPage: 1,
            targetEndPage: 100,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-15")
        )

        let progress = try makeProgressWithReadingHistory(
            startDate: makeDate("2025-01-10"),
            endDate: makeDate("2025-01-15"),
            readDates: [
                makeDate("2025-01-10"): 16,
                makeDate("2025-01-12"): 50
            ]
        )

        #expect(progress.dailyReadingRecords["2025-01-10"]?.pagesRead == 16)
        #expect(progress.dailyReadingRecords["2025-01-12"]?.pagesRead == 50)
        #expect(progress.lastReadPage == 50)
        #expect(progress.dailyReadingRecords["2025-01-13"]?.targetPages == 66)
        #expect(progress.dailyReadingRecords["2025-01-14"]?.targetPages == 83)
        #expect(progress.dailyReadingRecords["2025-01-15"]?.targetPages == 100)

        let result = try calculator.rescheduleOnAppOpen(
            settings: settings,
            progress: progress,
            today: makeDate("2025-01-12")
        )

        #expect(result.lastReadPage == 50)
        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 16)
        #expect(result.dailyReadingRecords["2025-01-12"]?.pagesRead == 50)
        #expect(result.dailyReadingRecords["2025-01-13"]?.targetPages == 66)
        #expect(result.dailyReadingRecords["2025-01-14"]?.targetPages == 83)
        #expect(result.dailyReadingRecords["2025-01-15"]?.targetPages == 100)
    }

    @Test("rescheduleForSettingsChange - 시작일을 미래로 바꿔도 읽은 기록은 유지")
    func rescheduleForSettingsChange_futureStartDate() throws {
        let progress = try makeProgressWithReadingHistory(
            startDate: makeDate("2025-01-10"),
            endDate: makeDate("2025-01-20"),
            readDates: [
                makeDate("2025-01-10"): 10
            ]
        )

        #expect(progress.dailyReadingRecords["2025-01-10"]?.targetPages == 10)

        let newSettings = makeSettings(
            startDate: makeDate("2025-01-25"),
            targetEndDate: makeDate("2025-02-05")
        )

        let result = try calculator.rescheduleForSettingsChange(
            newSettings: newSettings,
            progress: progress,
            today: makeDate("2025-01-15")
        )

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 10)
        #expect(result.dailyReadingRecords["2025-01-11"] == nil)
        #expect(result.dailyReadingRecords["2025-01-25"] != nil)
        #expect(result.lastReadPage == 10)
    }

    @Test("rescheduleForSettingsChange - 시작 당일에 읽고 종료일을 바꾸면 오늘 기록을 유지")
    func rescheduleForSettingsChange_onStartDate_keepsTodayReading() throws {
        let today = makeDate("2025-01-10")
        let progress = try makeProgressWithReadingHistory(
            startDate: today,
            endDate: makeDate("2025-01-14"),
            readDates: [today: 40]
        )

        let result = try calculator.rescheduleForSettingsChange(
            newSettings: makeSettings(startDate: today, targetEndDate: makeDate("2025-01-13")),
            progress: progress,
            today: today
        )

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 40)
        #expect(result.lastReadPage == 40)
        #expect(result.dailyReadingRecords["2025-01-11"]?.targetPages == 60)
        #expect(result.dailyReadingRecords["2025-01-13"]?.targetPages == 100)
        #expect(result.dailyReadingRecords["2025-01-14"] == nil)
    }

    @Test("remainingPlan - 오늘 읽었고 종료일이 오늘이면 남은 날이 없다")
    func remainingPlan_readTodayOnLastDay_hasNoRemainingDays() {
        let today = makeDate("2025-01-14")
        let progress = FGReadingProgress(
            dailyReadingRecords: ["2025-01-14": ReadingRecord(targetPages: 100, pagesRead: 100)],
            lastReadDate: today,
            lastReadPage: 100
        )

        let plan = calculator.remainingPlan(
            settings: makeSettings(targetEndPage: 120, startDate: makeDate("2025-01-10"), targetEndDate: today),
            progress: progress,
            today: today
        )

        #expect(plan == RemainingReadingPlan(days: 0, pagesPerDay: 0))
    }

    @Test("remainingPlan - 쉬는 날을 빼고, 남은 쪽이 날보다 적어도 하루 1쪽으로 안내")
    func remainingPlan_excludesRestDays_andShowsAtLeastOnePage() {
        let progress = FGReadingProgress(dailyReadingRecords: [:], lastReadDate: nil, lastReadPage: 98)

        let plan = calculator.remainingPlan(
            settings: makeSettings(
                startDate: makeDate("2025-01-10"),
                targetEndDate: makeDate("2025-01-14"),
                excludedReadingDays: [makeDate("2025-01-12")]
            ),
            progress: progress,
            today: makeDate("2025-01-11")
        )

        #expect(plan == RemainingReadingPlan(days: 3, pagesPerDay: 1))
    }

    @Test("rescheduleForSettingsChange - 종료일 변경")
    func rescheduleForSettingsChange_endDateChanged() throws {
        let newSettings = makeSettings(
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-25")
        )

        let progress = try makeProgressWithReadingHistory(
            startDate: makeDate("2025-01-10"),
            endDate: makeDate("2025-01-20"),
            readDates: [
                makeDate("2025-01-10"): 30
            ]
        )

        #expect(progress.dailyReadingRecords["2025-01-25"] == nil)

        let result = try calculator.rescheduleForSettingsChange(
            newSettings: newSettings,
            progress: progress,
            today: makeDate("2025-01-12")
        )

        #expect(result.dailyReadingRecords["2025-01-25"] != nil)
    }

    @Test("정상 기록이면 목표 쪽은 마지막으로 읽은 쪽부터 남은 날에 고르게 나눈 값이다", arguments: [11, 12, 13, 14])
    func reschedule_normalRecord_dividesFromLastReadPage(todayDay: Int) throws {
        let settings = makeSettings(
            startPage: 51,
            targetEndPage: 140,
            startDate: makeDate("2025-01-10"),
            targetEndDate: makeDate("2025-01-14"),
            excludedReadingDays: [makeDate("2025-01-13")]
        )
        let today = makeDate("2025-01-\(todayDay)")
        let readingDays = [11, 12, 14].filter { $0 >= todayDay }

        // 아직 안 읽음(50쪽)부터 마지막 쪽 직전(139쪽)까지, 정상으로 나올 수 있는 모든 기록
        for lastReadPage in 50...139 {
            let progress = FGReadingProgress(dailyReadingRecords: [:], lastReadDate: nil, lastReadPage: lastReadPage)
            let remainingPages = 140 - lastReadPage
            let (daily, remainder) = remainingPages.quotientAndRemainder(dividingBy: readingDays.count)

            var expected: [String: Int] = [:]
            var targetPages = lastReadPage
            for (index, day) in readingDays.enumerated() {
                targetPages += daily + (index >= readingDays.count - remainder ? 1 : 0)
                expected["2025-01-\(day)"] = targetPages
            }

            let onAppOpen = try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: today)
            let afterRecord = try calculator.adjustFutureTargets(
                settings: settings,
                progress: progress,
                fromDate: today.addDays(-1)
            )
            let plan = calculator.remainingPlan(settings: settings, progress: progress, today: today)

            #expect(onAppOpen.dailyReadingRecords.mapValues(\.targetPages) == expected)
            #expect(afterRecord.dailyReadingRecords.mapValues(\.targetPages) == expected)
            #expect(plan == RemainingReadingPlan(days: readingDays.count, pagesPerDay: max(1, daily)))
        }
    }

    @Test("서쪽으로 이동해 오늘이 전날로 돌아가도 이미 읽은 기록은 재분배로 지워지지 않는다", arguments: [true, false])
    func reschedule_keepsReadRecordAfterToday(opensHome: Bool) throws {
        let settings = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-31")
        )
        // 서울에서 1월 10일에 20쪽까지 읽고, 뉴욕에서 열어 오늘이 1월 9일이 된 상황
        let progress = try calculator.applyTodayReading(
            settings: settings,
            progress: try calculator.createInitialSchedule(settings: settings),
            pagesRead: 20,
            date: makeDate("2025-01-10")
        ).progress
        let today = makeDate("2025-01-09")

        let result = opensHome
            ? try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: today)
            : try calculator.applyTodayReading(settings: settings, progress: progress, pagesRead: 30, date: today).progress

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 20)
        #expect(result.dailyReadingRecords["2025-01-31"]?.targetPages == 100)
    }
}
