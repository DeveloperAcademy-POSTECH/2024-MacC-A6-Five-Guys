//
//  ReadingBookOrderStoring.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/2/27.
//

import Foundation

/// 홈에 보이는 책의 순서와 마지막으로 다룬 책을 기억합니다. 책에는 등록 시각이 없어 따로 적어 둡니다.
@MainActor
protocol ReadingBookOrderStoring {
    /// 홈에 보이는 순서. 최근에 등록한 책이 앞입니다.
    func displayOrder() -> [UUID]
    func saveDisplayOrder(_ ids: [UUID])

    /// 등록, 기록하거나 계획을 바꾼 책. 마지막으로 다룬 책이 앞입니다.
    func recentBookIDs() -> [UUID]
    func saveRecentBookIDs(_ ids: [UUID])
}
