//
//  FGReadingProgressReadingStateTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 12/31/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("오늘의 독서 상태 테스트")
struct FGReadingProgressReadingStateTests {
    private let dayBoundary = DefaultDayBoundaryPolicy()

    /// 실제 시각을 받아, 하루 경계를 적용한 오늘과 그날의 기록을 가진 진행 상황을 만든다.
    private func makeFixture(
        hour: Int,
        minute: Int,
        pagesRead: Int = 0,
        hasRecord: Bool = true
    ) throws -> (today: Date, progress: FGReadingProgress) {
        let components = DateComponents(
            timeZone: Calendar.app.timeZone,
            year: 2026,
            month: 3,
            day: 11,
            hour: hour,
            minute: minute
        )
        let now = try #require(Calendar.app.date(from: components))
        let today = dayBoundary.adjustedDate(from: now)
        let records = hasRecord
            ? [today.readingDateKey.rawValue: ReadingRecord(targetPages: 50, pagesRead: pagesRead)]
            : [:]

        return (
            today,
            FGReadingProgress(dailyReadingRecords: records, lastReadDate: nil, lastReadPage: pagesRead)
        )
    }

    @Test(
        "자정부터 새벽 4시 전까지 목표를 못 채웠으면 유예 상태다",
        arguments: [(0, 0), (2, 0), (3, 59)]
    )
    func afterMidnightBeforeBoundary_isGracePeriod(hour: Int, minute: Int) throws {
        let fixture = try makeFixture(hour: hour, minute: minute)

        #expect(fixture.today.readingDateKey.rawValue == "2026-03-10")
        #expect(fixture.progress.readingState(on: fixture.today) == .gracePeriodUnfinished)
    }

    @Test(
        "새벽 4시부터 자정 전까지 목표를 못 채웠으면 미완료 상태다",
        arguments: [(4, 0), (4, 30), (7, 59), (12, 0), (23, 59)]
    )
    func fromBoundaryUntilMidnight_isUnfinished(hour: Int, minute: Int) throws {
        let fixture = try makeFixture(hour: hour, minute: minute)

        #expect(fixture.today.readingDateKey.rawValue == "2026-03-11")
        #expect(fixture.progress.readingState(on: fixture.today) == .unfinished(targetPages: 50))
    }

    @Test("목표를 채웠으면 유예 시간에도 완료 상태다")
    func targetReachedInGraceWindow_isCompleted() throws {
        let fixture = try makeFixture(hour: 2, minute: 0, pagesRead: 50)

        #expect(fixture.progress.readingState(on: fixture.today) == .completed)
    }

    @Test("그날 기록이 없으면 쉬는 날이다")
    func noRecord_isRest() throws {
        let fixture = try makeFixture(hour: 2, minute: 0, hasRecord: false)

        #expect(fixture.progress.readingState(on: fixture.today) == .rest)
    }
}
