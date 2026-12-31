//
//  FGReadingProgressNotificationTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2026-02-14.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("FGReadingProgress 알림 계산 테스트")
struct FGReadingProgressNotificationTests {
    @Test("findNextReadingDay는 today 이전 날짜를 건너뛴다")
    func findNextReadingDay_skipsPastDates() {
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-01": ReadingRecord(targetPages: 20, pagesRead: 0),
                "2025-01-03": ReadingRecord(targetPages: 40, pagesRead: 0)
            ],
            lastReadDate: nil,
            lastReadPage: 0
        )

        let nextDay = progress.findNextReadingDay(today: makeDate("2025-01-02"))

        #expect(nextDay == makeDate("2025-01-03"))
    }

    @Test("findNextReadingPages는 일정이 다음 독서일에 배정한 분량을 돌려준다")
    func findNextReadingPages_d9_usesScheduledTargetOfNextReadingDay() {
        let settings = makeSettings(targetEndPage: 180, targetEndDate: makeDate("2025-01-05"))
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 120, pagesRead: 120),
                "2025-01-04": ReadingRecord(targetPages: 150, pagesRead: 0),
                "2025-01-05": ReadingRecord(targetPages: 180, pagesRead: 0)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: 120
        )

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-03")) == 30)
    }

    @Test("findNextReadingPages는 쉬는 날을 건너뛴 다음 독서일의 분량을 돌려준다")
    func findNextReadingPages_d9_skipsRestDays() {
        let settings = FGUserSetting(
            startPage: 1,
            targetEndPage: 165,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-06"),
            excludedReadingDays: [makeDate("2025-01-04"), makeDate("2025-01-05")]
        )
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 120, pagesRead: 120),
                "2025-01-06": ReadingRecord(targetPages: 165, pagesRead: 0)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: 120
        )

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-03")) == 45)
    }

    @Test("findNextReadingPages는 다음 독서일이 없으면 1쪽으로 한다")
    func findNextReadingPages_d9_fallbacksWithoutNextReadingDay() {
        let settings = makeSettings(targetEndPage: 300, targetEndDate: makeDate("2025-01-10"))
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 300, pagesRead: 300)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: 300
        )

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-03")) == 1)
    }

    @Test("findNextReadingPages는 배정된 목표가 읽은 쪽보다 크지 않으면 1쪽으로 한다")
    func findNextReadingPages_d9_clampsToOnePage() {
        let settings = makeSettings(targetEndPage: 120, targetEndDate: makeDate("2025-01-04"))
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 120, pagesRead: 120),
                "2025-01-04": ReadingRecord(targetPages: 120, pagesRead: 0)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: 120
        )

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-03")) == 1)
    }

    @Test(
        "알림의 쪽수는 그날 앱을 열었을 때의 오늘 분량과 같다",
        arguments: [
            ReadingScenario(name: "계획대로", totalPages: 100, days: 10, restDays: [], pagesReadByDay: [10, 20, 30, 40, 50, 60, 70, 80, 90]),
            ReadingScenario(name: "나누어떨어지지 않음", totalPages: 103, days: 10, restDays: [], pagesReadByDay: [10, 20, 30, 40, 50, 60, 70, 81, 92]),
            ReadingScenario(name: "쉬는 날", totalPages: 100, days: 10, restDays: [3, 4, 7], pagesReadByDay: [14, 28, nil, nil, 42, 56, nil, 70, 85]),
            ReadingScenario(name: "밀림", totalPages: 100, days: 10, restDays: [], pagesReadByDay: [10, 20, nil, nil, nil, 36, 52, 68, 84]),
            ReadingScenario(name: "덜 읽음", totalPages: 100, days: 10, restDays: [], pagesReadByDay: [5, 10, 21, 32, 43, 54, 65, 76, 88]),
            ReadingScenario(name: "더 읽음", totalPages: 100, days: 10, restDays: [], pagesReadByDay: [25, 33, 61, 66, 71, 76, 82, 88, 94]),
            ReadingScenario(name: "낮게 고쳐 기록", totalPages: 100, days: 10, restDays: [], pagesReadByDay: [40, 20, 30, 40, 50, 60, 70, 80, 90])
        ]
    )
    func findNextReadingPages_d9_matchesAppAmountOnThatDay(scenario: ReadingScenario) throws {
        let calculator = ReadingScheduleCalculator()
        let startDate = makeDate("2025-01-01")
        var settings = FGUserSetting(
            startPage: 1,
            targetEndPage: scenario.totalPages,
            startDate: startDate,
            targetEndDate: startDate.addDays(scenario.days - 1),
            excludedReadingDays: scenario.restDays.map { startDate.addDays($0 - 1) }
        )
        var progress = try calculator.createInitialSchedule(settings: settings)
        var comparedCount = 0

        for (index, pagesRead) in scenario.pagesReadByDay.enumerated() {
            guard let pagesRead else { continue }
            let today = startDate.addDays(index)

            // 홈에 들어오면 재분배하고, 기록하면 그 자리에서 알림을 다시 예약한다.
            progress = try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: today)
            let result = try calculator.applyTodayReading(settings: settings, progress: progress, pagesRead: pagesRead, date: today)
            progress = result.progress
            settings = result.updatedSettings ?? settings

            guard let nextReadingDay = progress.findNextReadingDay(today: today) else { continue }
            let notifiedPages = progress.findNextReadingPages(for: settings, today: today)

            // 그날 앱을 열면 보이는 목표 쪽까지의 분량
            let reopened = try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: nextReadingDay)
            let targetPages = try #require(reopened.getDailyReadingRecord(for: nextReadingDay)?.targetPages)

            #expect(notifiedPages == targetPages - reopened.lastReadPage, "\(scenario.name) \(index + 1)일 기록 뒤")
            comparedCount += 1
        }

        #expect(comparedCount > 0)
    }

    @Test("홈을 거치지 않고 밀린 일정으로 예약해도 앱을 열었을 때의 오늘 분량과 같다")
    func findNextReadingPages_d9_reschedulesMissedDaysFirst() throws {
        // 90쪽을 3일에 읽기로 하고 첫날을 놓친 뒤, 둘째 날 알림 설정에서 다시 예약하는 상황
        let settings = makeSettings(targetEndPage: 90, targetEndDate: makeDate("2025-01-03"))
        let progress = try ReadingScheduleCalculator().createInitialSchedule(settings: settings)

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-02")) == 45)
    }

    @Test("시작 쪽보다 앞을 기록했으면 시작 쪽부터 센다", arguments: [-1, Int.min])
    func findNextReadingPages_d9_countsFromStartPage(lastReadPage: Int) {
        // 51~60쪽을 내일부터 읽기로 하고, 시작일 전에 잘못된 쪽을 기록한 상황
        let settings = FGUserSetting(
            startPage: 51,
            targetEndPage: 60,
            startDate: makeDate("2025-01-04"),
            targetEndDate: makeDate("2025-01-07"),
            excludedReadingDays: []
        )
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 0, pagesRead: lastReadPage),
                "2025-01-04": ReadingRecord(targetPages: 52, pagesRead: 0)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: lastReadPage
        )

        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-03")) == 2)
    }

    @Test("시작일 전에 음수를 기록하고 첫날을 놓쳤어도 남은 분량을 다시 나눈다")
    func findNextReadingPages_d9_reschedulesAfterNegativeRecord() throws {
        let calculator = ReadingScheduleCalculator()
        let settings = FGUserSetting(
            startPage: 51,
            targetEndPage: 140,
            startDate: makeDate("2025-01-04"),
            targetEndDate: makeDate("2025-01-06"),
            excludedReadingDays: []
        )
        let result = try calculator.applyTodayReading(
            settings: settings,
            progress: try calculator.createInitialSchedule(settings: settings),
            pagesRead: -1,
            date: makeDate("2025-01-03")
        )

        let pages = result.progress.findNextReadingPages(
            for: result.updatedSettings ?? settings,
            today: makeDate("2025-01-05")
        )
        #expect(pages == 45)
    }

    @Test("시작 쪽보다 앞을 기록해도 홈의 목표 쪽과 알림의 분량이 맞는다", arguments: [10, -1])
    func findNextReadingPages_d9_matchesHomeAfterRecordBeforeStartPage(pagesRead: Int) throws {
        let calculator = ReadingScheduleCalculator()
        let settings = FGUserSetting(
            startPage: 51,
            targetEndPage: 140,
            startDate: makeDate("2025-01-01"),
            targetEndDate: makeDate("2025-01-04"),
            excludedReadingDays: []
        )
        var progress = try calculator.createInitialSchedule(settings: settings)
        for (day, page) in [("2025-01-01", 90), ("2025-01-02", pagesRead)] {
            progress = try calculator.applyTodayReading(
                settings: settings,
                progress: progress,
                pagesRead: page,
                date: makeDate(day)
            ).progress
        }

        let nextDay = makeDate("2025-01-03")
        let home = try calculator.rescheduleOnAppOpen(settings: settings, progress: progress, today: nextDay)

        #expect(home.getDailyReadingRecord(for: nextDay)?.targetPages == 95)
        // 기록한 날 저녁에 예약해도, 다음 날 아침에 예약해도 51~95쪽의 45쪽이다.
        #expect(progress.findNextReadingPages(for: settings, today: makeDate("2025-01-02")) == 45)
        #expect(progress.findNextReadingPages(for: settings, today: nextDay) == 45)
    }

    @Test("기록한 뒤 기기 날짜를 되돌려도 알림 날짜의 분량을 돌려준다")
    func findNextReadingPages_d9_usesNotifiedDayWhenClockMovesBack() throws {
        let calculator = ReadingScheduleCalculator()
        let settings = makeSettings(targetEndPage: 58, targetEndDate: makeDate("2025-01-10"))
        let result = try calculator.applyTodayReading(
            settings: settings,
            progress: try calculator.createInitialSchedule(settings: settings),
            pagesRead: 50,
            date: makeDate("2025-01-05")
        )
        let today = makeDate("2025-01-04")

        #expect(result.progress.findNextReadingDay(today: today) == makeDate("2025-01-06"))
        #expect(result.progress.findNextReadingPages(for: result.updatedSettings ?? settings, today: today) == 1)
    }

    @Test("NotificationType.morning은 페이지 계산 결과를 제목에 반영하고 dateContent는 다음 독서일을 반환한다")
    func notificationType_d9_usesTodayForTitleAndDate() {
        let settings = makeSettings(targetEndPage: 300, targetEndDate: makeDate("2025-01-10"))
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-03": ReadingRecord(targetPages: 120, pagesRead: 120),
                "2025-01-04": ReadingRecord(targetPages: 145, pagesRead: 0)
            ],
            lastReadDate: makeDate("2025-01-03"),
            lastReadPage: 120
        )
        let book = FGUserBook(
            id: UUID(),
            bookMetaData: FGBookMetaData(
                title: "테스트",
                author: "저자",
                coverImageURL: nil,
                isbn13: nil,
                totalPages: 300
            ),
            userSettings: settings,
            readingProgress: progress,
            completionStatus: FGCompletionStatus(isCompleted: false, reviewAfterCompletion: "")
        )
        let notificationType = NotificationType.morning(readingBook: book)
        let today = makeDate("2025-01-03")

        // 제목은 후보 중에서 무작위로 뽑히므로, 모든 후보가 나올 만큼 뽑아 비교한다.
        let titles = Set((0..<200).map { _ in notificationType.descriptionContent(today: today).title })
        let scheduledDate = notificationType.dateContent(today: today)

        let expectedTitles: Set<String> = [
            "오늘 목표는 25쪽이에요!",
            "독서로 오늘 하루를 시작해 볼까요?",
            "25쪽으로 오늘을 시작해요!"
        ]

        #expect(titles == expectedTitles)
        #expect(scheduledDate == makeDate("2025-01-04"))
    }

    struct ReadingScenario: CustomTestStringConvertible, Sendable {
        let name: String
        let totalPages: Int
        let days: Int
        /// 쉬는 날(시작일을 1일로 센 날 번호)
        let restDays: [Int]
        /// 날마다 몇 쪽까지 읽었는지. `nil`은 앱을 열지 않은 날
        let pagesReadByDay: [Int?]

        var testDescription: String { name }
    }

    private func makeSettings(targetEndPage: Int, targetEndDate: Date) -> FGUserSetting {
        FGUserSetting(
            startPage: 1,
            targetEndPage: targetEndPage,
            startDate: makeDate("2025-01-01"),
            targetEndDate: targetEndDate,
            excludedReadingDays: []
        )
    }

    private func makeDate(_ dateString: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = Calendar.app.timeZone
        guard let date = formatter.date(from: dateString) else {
            fatalError("Invalid date string: \(dateString)")
        }
        return date.onlyDate
    }
}
