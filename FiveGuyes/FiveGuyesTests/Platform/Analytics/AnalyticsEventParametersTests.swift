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
        let event = AnalyticsEvent.bookRegistered(plannedPages: 300, plannedDays: 31)

        #expect(event.name == "book_register")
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
        let event = AnalyticsEvent.bookCompleted(type: .endedEarly, plannedPages: 300, readingDays: 5)

        #expect(event.name == "book_complete")
        #expect(event.parameters.count == 3)
        #expect(event.parameters["completion_type"] as? String == "ended_early")
        #expect(event.parameters["planned_pages"] as? Int == 300)
        #expect(event.parameters["reading_days"] as? Int == 5)
    }
}
