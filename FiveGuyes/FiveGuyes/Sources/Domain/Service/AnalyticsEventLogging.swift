//
//  AnalyticsEventLogging.swift
//  FiveGuyes
//
//  Created by zaehorang on 12/31/26.
//

/// 사용자가 실제로 끝낸 행동. 책은 ISBN으로만 구분하고 제목·저자·소감은 담지 않습니다.
enum AnalyticsEvent: Equatable, Sendable {
    enum CompletionType: String, Sendable {
        /// 목표한 마지막 쪽까지 읽음
        case finished
        /// 마지막 쪽까지 읽지 않고 종료함
        case endedEarly = "ended_early"
    }

    case bookRegistered(isbn13: String?, plannedPages: Int, plannedDays: Int)
    /// - Parameter pagesAdvanced: 직전 기록보다 더 읽은 쪽수. 기록을 낮춰 고치면 0입니다.
    case readingRecorded(pagesAdvanced: Int)
    case bookCompleted(isbn13: String?, type: CompletionType, plannedPages: Int, readingDays: Int)
}

protocol AnalyticsEventLogging: Sendable {
    func log(_ event: AnalyticsEvent)
}
