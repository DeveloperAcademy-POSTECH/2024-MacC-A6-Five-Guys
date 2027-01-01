//
//  ReadingDateProviding.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/14/26.
//

import Foundation

/// 독서 도메인 기준의 "오늘" 값을 제공합니다.
/// 현재 정책은 04:00 경계 보정이 적용된 날짜이고, 앱이 이미 지낸 날보다 앞으로 돌아가지 않습니다(ADR-0012).
protocol ReadingDateProviding: Sendable {
    func today() -> Date
}

struct DefaultReadingDateProvider: ReadingDateProviding {
    /// 이 날수보다 더 뒤로 돌아갔으면 시간대 이동이 아니라 기기 날짜를 고친 것으로 보고 붙잡지 않습니다.
    /// 시간대 차이는 최대 26시간이라 날짜로는 이틀을 넘지 않습니다.
    static let maxHeldDays = 2

    private let dayBoundaryPolicy: any DayBoundaryProviding
    private let latestDayStore: (any LatestReadingDayStoring)?
    private let analyticsLogger: (any AnalyticsEventLogging)?
    private let calendar: Calendar
    /// 여러 곳에서 동시에 불러도 더 늦게 기억한 날을 이른 날로 덮지 않게, 읽고 저장하는 일을 한 번에 합니다.
    private let lock = NSLock()

    /// - Parameter latestDayStore: nil이면 기기 시간으로 계산한 날짜를 그대로 씁니다(프리뷰, 테스트 기본값).
    init(
        dayBoundaryPolicy: any DayBoundaryProviding = DayBoundary.shared,
        latestDayStore: (any LatestReadingDayStoring)? = nil,
        analyticsLogger: (any AnalyticsEventLogging)? = nil,
        calendar: Calendar = .app
    ) {
        self.dayBoundaryPolicy = dayBoundaryPolicy
        self.latestDayStore = latestDayStore
        self.analyticsLogger = analyticsLogger
        self.calendar = calendar
    }

    func today() -> Date {
        lock.withLock { resolveToday() }
    }

    private func resolveToday() -> Date {
        let deviceToday = dayBoundaryPolicy.adjustedNow()
        guard let latestDayStore else { return deviceToday }

        let deviceKey = ReadingDateKey(date: deviceToday, calendar: calendar)
        guard let heldDay = heldDay(after: deviceKey, in: latestDayStore) else {
            // 앞으로 갔거나 붙잡을 수 없는 값이면 기기 날짜를 새 기준으로 삼는다.
            latestDayStore.saveLatestDayKey(deviceKey.rawValue)
            return deviceToday
        }

        logHeldOnce(deviceKey: deviceKey, heldDay: heldDay, store: latestDayStore)
        return heldDay.date
    }

    private struct HeldDay {
        let key: ReadingDateKey
        let date: Date
        let daysHeld: Int
    }

    /// 앱이 이미 지낸 날이 기기 날짜보다 뒤이고 그 차이가 `maxHeldDays` 이내면 그날을 돌려줍니다.
    private func heldDay(after deviceKey: ReadingDateKey, in store: any LatestReadingDayStoring) -> HeldDay? {
        guard let rawKey = store.latestDayKey(),
              let latestKey = ReadingDateKey(parsing: rawKey, calendar: calendar),
              latestKey > deviceKey,
              let latestDate = latestKey.toDate(calendar: calendar),
              let daysHeld = Self.days(from: deviceKey, to: latestKey),
              (1...Self.maxHeldDays).contains(daysHeld) else {
            return nil
        }
        return HeldDay(key: latestKey, date: latestDate, daysHeld: daysHeld)
    }

    /// 두 날짜 키 사이의 날수. 자정이 없는 서머타임 전환일에도 하루가 빠지지 않게 UTC로 셉니다.
    private static func days(from start: ReadingDateKey, to end: ReadingDateKey) -> Int? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        guard let startDate = start.toDate(calendar: utc), let endDate = end.toDate(calendar: utc) else { return nil }
        return utc.dateComponents([.day], from: startDate, to: endDate).day
    }

    /// 같은 상황(기기 날짜와 붙잡은 날의 짝)을 이어서 여러 번 만나도 한 번만 남깁니다.
    private func logHeldOnce(deviceKey: ReadingDateKey, heldDay: HeldDay, store: any LatestReadingDayStoring) {
        guard let analyticsLogger else { return }
        let mark = "\(deviceKey.rawValue)>\(heldDay.key.rawValue)"
        guard store.loggedHeldMark() != mark else { return }
        store.saveLoggedHeldMark(mark)
        analyticsLogger.log(.todayHeld(daysHeld: heldDay.daysHeld))
    }
}
