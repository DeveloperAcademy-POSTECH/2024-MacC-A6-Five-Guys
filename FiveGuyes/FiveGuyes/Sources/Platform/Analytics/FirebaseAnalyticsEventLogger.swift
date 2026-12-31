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
        }
    }

    var parameters: [String: Any] {
        switch self {
        case let .bookRegistered(plannedPages, plannedDays):
            ["planned_pages": plannedPages, "planned_days": plannedDays]
        case let .readingRecorded(pagesAdvanced):
            ["pages_advanced": pagesAdvanced]
        case let .bookCompleted(type, plannedPages, readingDays):
            ["completion_type": type.rawValue, "planned_pages": plannedPages, "reading_days": readingDays]
        }
    }
}
