//
//  RemainingReadingPlan.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-12-28.
//

import Foundation

/// 이미 읽은 분량을 뺀 남은 독서 계획
struct RemainingReadingPlan: Equatable {
    /// 앞으로 읽을 수 있는 날 수. 쉬는 날과 이미 기록한 오늘은 빠집니다.
    let days: Int
    let pagesPerDay: Int
}
