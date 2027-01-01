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
            // 어제까지 날마다(쉬는 날 포함) 기록한 상태
            let pastRecords = Dictionary(uniqueKeysWithValues: (10..<todayDay).map {
                ("2025-01-\($0)", ReadingRecord(targetPages: lastReadPage, pagesRead: lastReadPage))
            })
            let progress = FGReadingProgress(
                dailyReadingRecords: pastRecords,
                lastReadDate: today.addDays(-1),
                lastReadPage: lastReadPage
            )
            let remainingPages = 140 - lastReadPage
            let (daily, remainder) = remainingPages.quotientAndRemainder(dividingBy: readingDays.count)

            var expected = pastRecords.mapValues(\.targetPages)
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

    @Test("서쪽으로 이동한 뒤 다시 나눌 때 이미 읽은 날에는 분량을 배정하지 않는다", arguments: [(10, 100, 100), (11, 60, 100)])
    func reschedule_skipsAlreadyReadDay(endDay: Int, todayTarget: Int, lastTarget: Int) throws {
        let original = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-11")
        )
        let progress = try calculator.applyTodayReading(
            settings: original,
            progress: try calculator.createInitialSchedule(settings: original),
            pagesRead: 20,
            date: makeDate("2025-01-10")
        ).progress
        let today = makeDate("2025-01-09")
        let settings = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-\(endDay)")
        )

        let result = try calculator.rescheduleForSettingsChange(newSettings: settings, progress: progress, today: today)
        let plan = calculator.remainingPlan(settings: settings, progress: progress, today: today)
        let unreadTargets = result.dailyReadingRecords.filter { $0.value.pagesRead == 0 && $0.key >= "2025-01-09" }

        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 20)
        #expect(result.dailyReadingRecords["2025-01-09"]?.targetPages == todayTarget)
        #expect(unreadTargets.values.map(\.targetPages).max() == lastTarget)
        #expect(plan == RemainingReadingPlan(days: endDay - 9, pagesPerDay: 80 / (endDay - 9)))

        // 9일 목표를 채우면 다음 알림은 남은 분량이 있는 날로만 간다. 10일로 줄였으면 9일에 다 읽어 남지 않는다.
        let recorded = try calculator.applyTodayReading(
            settings: settings,
            progress: result,
            pagesRead: todayTarget,
            date: today
        ).progress
        let nextDay = recorded.findNextReadingDay(today: today)
        #expect(nextDay == (todayTarget == 100 ? nil : makeDate("2025-01-11")))
        if nextDay != nil {
            #expect(recorded.findNextReadingPages(for: settings, today: today) == 40)
        }
    }

    @Test("서쪽으로 이동한 뒤 남은 날이 모두 이미 읽은 날이어도 덜 읽은 기록을 저장할 수 있다")
    func applyTodayReading_savesWhenOnlyReadDaysRemain() throws {
        let settings = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-10")
        )
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-08": ReadingRecord(targetPages: 33, pagesRead: 0),
                "2025-01-09": ReadingRecord(targetPages: 100, pagesRead: 0),
                "2025-01-10": ReadingRecord(targetPages: 20, pagesRead: 20)
            ],
            lastReadDate: makeDate("2025-01-10"),
            lastReadPage: 20
        )

        let result = try calculator.applyTodayReading(
            settings: settings,
            progress: progress,
            pagesRead: 60,
            date: makeDate("2025-01-09")
        ).progress

        #expect(result.lastReadPage == 60)
        #expect(result.dailyReadingRecords["2025-01-09"]?.pagesRead == 60)
        #expect(result.dailyReadingRecords["2025-01-10"]?.pagesRead == 20)
    }

    @Test("remainingPlan - 오늘부터 종료일까지 모두 이미 읽은 날이면 남은 날이 없다", arguments: [(10, 0), (11, 1)])
    func remainingPlan_onlyReadDaysRemain_hasNoRemainingDays(endDay: Int, expectedDays: Int) {
        // 서울에서 1월 10일을 기록하고 서쪽으로 이동해, 오늘이 된 1월 9일도 기록한 상황
        let plan = remainingPlanAfterMovingWest(endDay: endDay, pagesReadToday: 30)

        #expect(plan == RemainingReadingPlan(days: expectedDays, pagesPerDay: expectedDays * 70))
    }

    @Test("remainingPlan - 읽지 않은 날을 모두 쉬는 날로 고르면 남은 날이 없다", arguments: [(false, 1), (true, 0)])
    func remainingPlan_onlyReadAndRestDaysRemain_hasNoRemainingDays(restsToday: Bool, expectedDays: Int) {
        let plan = remainingPlanAfterMovingWest(endDay: 10, pagesReadToday: 0, restsToday: restsToday)

        #expect(plan == RemainingReadingPlan(days: expectedDays, pagesPerDay: expectedDays * 70))
    }

    @Test("설정 변경 - 남은 쪽이 있는데 읽을 날이 없으면 저장할 일정을 만들지 않는다")
    func rescheduleForSettingsChange_withoutReadingDays_throws() {
        let today = makeDate("2025-01-09")
        let settings = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-10")
        )
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-09": ReadingRecord(targetPages: 30, pagesRead: 30),
                "2025-01-10": ReadingRecord(targetPages: 20, pagesRead: 20)
            ],
            lastReadDate: today,
            lastReadPage: 30
        )

        do {
            _ = try calculator.rescheduleForSettingsChange(newSettings: settings, progress: progress, today: today)
            Issue.record("읽을 날이 없으면 오류를 던져야 한다")
        } catch ScheduleCalculationError.noReadingDays {
        } catch {
            Issue.record("예상하지 못한 오류: \(error)")
        }
    }

    @Test("옛 버전이 다른 숫자로 저장한 날짜 키가 있어도 목표일까지 분량을 나눈다")
    func rescheduleOnAppOpen_nonCanonicalReadKey_reachesTargetDay() throws {
        let settings = makeSettings(
            targetEndPage: 100,
            startDate: makeDate("2025-01-08"),
            targetEndDate: makeDate("2025-01-11")
        )
        let today = makeDate("2025-01-09")
        let progress = FGReadingProgress(
            dailyReadingRecords: ["٢٠٢٥-٠١-٠٩": ReadingRecord(targetPages: 20, pagesRead: 20)],
            lastReadDate: today,
            lastReadPage: 20
        )

        let records = try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: today).dailyReadingRecords

        #expect(records["2025-01-09"]?.targetPages == 46)
        #expect(records["2025-01-10"]?.targetPages == 73)
        #expect(records["2025-01-11"]?.targetPages == 100)
        #expect(records["٢٠٢٥-٠١-٠٩"]?.pagesRead == 20)
    }

    private func remainingPlanAfterMovingWest(
        endDay: Int,
        pagesReadToday: Int,
        restsToday: Bool = false
    ) -> RemainingReadingPlan {
        let today = makeDate("2025-01-09")

        return calculator.remainingPlan(
            settings: makeSettings(
                targetEndPage: 100,
                startDate: makeDate("2025-01-08"),
                targetEndDate: makeDate("2025-01-\(endDay)"),
                excludedReadingDays: restsToday ? [today] : []
            ),
            progress: FGReadingProgress(
                dailyReadingRecords: [
                    "2025-01-09": ReadingRecord(targetPages: 30, pagesRead: pagesReadToday),
                    "2025-01-10": ReadingRecord(targetPages: 30, pagesRead: 30)
                ],
                lastReadDate: today,
                lastReadPage: 30
            ),
            today: today
        )
    }
}
