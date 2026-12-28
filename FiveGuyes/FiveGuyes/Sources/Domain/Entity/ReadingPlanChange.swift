//
//  ReadingPlanChange.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-12-28.
//

import Foundation

/// 독서 계획 수정 시 바꿀 수 있는 값
struct ReadingPlanChange {
    let targetEndPage: Int
    let startDate: Date
    let targetEndDate: Date
    let excludedReadingDays: [Date]

    /// 시작 쪽은 등록할 때 정한 값을 유지합니다.
    func applied(to settings: FGUserSetting) -> FGUserSetting {
        FGUserSetting(
            startPage: settings.startPage,
            targetEndPage: targetEndPage,
            startDate: startDate,
            targetEndDate: targetEndDate,
            excludedReadingDays: excludedReadingDays
        )
    }
}
