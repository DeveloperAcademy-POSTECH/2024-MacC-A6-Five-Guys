//
//  FirebaseAnalyticsEventLogger.swift
//  FiveGuyes
//
//  Created by zaehorang on 12/31/26.
//

import FirebaseAnalytics

/// 도메인 이벤트를 GA 이벤트 이름과 매개변수로 바꿔 보낸다.
struct FirebaseAnalyticsEventLogger: AnalyticsEventLogging {
    func log(_ event: AnalyticsEvent) {
        Analytics.logEvent(event.name, parameters: event.parameters)
    }
}

extension AnalyticsEvent {
    var name: String {
        switch self {
        case .bookRegistered: "book_register"
        case .readingRecorded: "reading_record"
        case .bookCompleted: "book_complete"
        case .todayHeld: "today_held"
        }
    }

    var parameters: [String: Any] {
        switch self {
        case let .bookRegistered(isbn13, plannedPages, plannedDays):
            var parameters: [String: Any] = ["planned_pages": plannedPages, "planned_days": plannedDays]
            // ISBN이 없는 책이면 nil이 들어가 매개변수가 빠진다.
            parameters["isbn13"] = isbn13
            return parameters
        case let .readingRecorded(pagesAdvanced):
            return ["pages_advanced": pagesAdvanced]
        case let .bookCompleted(isbn13, type, plannedPages, readingDays):
            var parameters: [String: Any] = [
                "completion_type": type.rawValue,
                "planned_pages": plannedPages,
                "reading_days": readingDays
            ]
            parameters["isbn13"] = isbn13
            return parameters
        case let .todayHeld(daysHeld):
            return ["days_held": daysHeld]
        }
    }
}
