//
//  AnalyticsEventLogging.swift
//  FiveGuyes
//
//  Created by zaehorang on 12/31/26.
//

/// 사용자가 실제로 끝낸 행동과 앱이 관찰한 상황. 책은 ISBN으로만 구분하고 제목·저자·소감은 담지 않습니다.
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
    /// 기기 날짜가 앱이 이미 지낸 날보다 앞으로 돌아가, 오늘을 그 지낸 날로 붙잡았습니다.
    /// - Parameter daysHeld: 돌아간 날수(1 또는 2).
    case todayHeld(daysHeld: Int)
}

protocol AnalyticsEventLogging: Sendable {
    func log(_ event: AnalyticsEvent)
}
