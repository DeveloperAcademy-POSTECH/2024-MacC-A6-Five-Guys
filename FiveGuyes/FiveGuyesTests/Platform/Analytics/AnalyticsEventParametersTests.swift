//
//  AnalyticsEventParametersTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 12/31/26.
//

@testable import FiveGuyes
import Testing

@Suite("GA 이벤트 이름과 매개변수")
struct AnalyticsEventParametersTests {
    @Test("책 등록")
    func bookRegistered() {
        let event = AnalyticsEvent.bookRegistered(isbn13: "9781234567890", plannedPages: 300, plannedDays: 31)

        #expect(event.name == "book_register")
        #expect(event.parameters.count == 3)
        #expect(event.parameters["isbn13"] as? String == "9781234567890")
        #expect(event.parameters["planned_pages"] as? Int == 300)
        #expect(event.parameters["planned_days"] as? Int == 31)
    }

    @Test("ISBN이 없는 책이면 isbn13을 보내지 않는다")
    func bookRegistered_withoutISBN() {
        let event = AnalyticsEvent.bookRegistered(isbn13: nil, plannedPages: 300, plannedDays: 31)

        #expect(event.parameters as? [String: Int] == ["planned_pages": 300, "planned_days": 31])
    }

    @Test("독서 기록")
    func readingRecorded() {
        let event = AnalyticsEvent.readingRecorded(pagesAdvanced: 30)

        #expect(event.name == "reading_record")
        #expect(event.parameters as? [String: Int] == ["pages_advanced": 30])
    }

    @Test("완독")
    func bookCompleted() {
        let event = AnalyticsEvent.bookCompleted(isbn13: "9781234567890", type: .endedEarly, plannedPages: 300, readingDays: 5)

        #expect(event.name == "book_complete")
        #expect(event.parameters.count == 4)
        #expect(event.parameters["isbn13"] as? String == "9781234567890")
        #expect(event.parameters["completion_type"] as? String == "ended_early")
        #expect(event.parameters["planned_pages"] as? Int == 300)
        #expect(event.parameters["reading_days"] as? Int == 5)
    }

    @Test("붙잡힌 오늘")
    func todayHeld() {
        let event = AnalyticsEvent.todayHeld(daysHeld: 1)

        #expect(event.name == "today_held")
        #expect(event.parameters as? [String: Int] == ["days_held": 1])
    }
}
