//
//  LatestReadingDayStoring.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

/// 앱이 지금까지 지낸 날 중 가장 늦은 날을 기억합니다.
/// "오늘"이 이 날보다 앞으로 돌아가지 않게 하는 데 씁니다(ADR-0012).
protocol LatestReadingDayStoring: Sendable {
    /// `yyyy-MM-dd` 키. 없으면 nil입니다.
    func latestDayKey() -> String?
    func saveLatestDayKey(_ key: String)

    /// 붙잡힌 오늘을 분석 이벤트로 이미 남긴 상황의 표시입니다.
    func loggedHeldMark() -> String?
    func saveLoggedHeldMark(_ mark: String)
}

extension LatestReadingDayStoring {
    /// 기억한 날보다 늦을 때만 바꿉니다.
    func noteDay(_ key: ReadingDateKey) {
        if let current = latestDayKey(), current >= key.rawValue { return }
        saveLatestDayKey(key.rawValue)
    }
}
