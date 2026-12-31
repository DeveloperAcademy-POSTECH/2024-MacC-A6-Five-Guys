//
//  FGReadingProgress+Notification.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/12/26.
//

import Foundation

extension FGReadingProgress {
    /// 다음 독서 알림 기준 날짜를 반환합니다.
    /// 기준일(04:00 규칙으로 정규화된 날짜) 이후에서 아직 읽지 않은 첫 날짜를 찾습니다.
    func findNextReadingDay(today: Date) -> Date? {
        let lowerBoundDate = max(lastReadDate ?? today, today)
        let lowerBoundKey = lowerBoundDate.readingDateKey

        let sortedKeys = dailyReadingRecords.keys
            .map { ReadingDateKey.fromStoredKey($0) }
            .sorted()

        for key in sortedKeys where key >= lowerBoundKey {
            if dailyReadingRecords[key.rawValue]?.pagesRead == 0 {
                return key.toDate()
            }
        }
        return nil
    }

    /// 다음 독서일에 읽을 분량(쪽 수)을 반환합니다.
    ///
    /// 따로 나누어 계산하지 않고, 일정이 그날에 배정한 목표 쪽에서 지금까지 읽은 쪽을 뺍니다.
    /// 홈을 거치지 않고 예약하면(알림 설정 등) 밀린 날이 반영되지 않은 일정일 수 있어, 앱을 열 때의 재분배를 먼저 적용합니다.
    /// 그래서 앱이 그날 보여 주는 "오늘은 N쪽까지"와 맞습니다. 구할 수 없으면 1쪽입니다.
    func findNextReadingPages(for settings: FGUserSetting, today: Date) -> Int {
        // 시작 쪽보다 앞(음수 포함)을 기록했어도 책의 시작 쪽부터 센다.
        let progress = FGReadingProgress(
            dailyReadingRecords: dailyReadingRecords,
            lastReadDate: lastReadDate,
            lastReadPage: max(lastReadPage, settings.startPage - 1)
        )
        // 기준일은 `findNextReadingDay`와 같게 잡아 알림 날짜와 쪽수가 같은 독서일을 가리키게 한다.
        let schedule = (try? ReadingScheduleCalculator().rescheduleOnAppOpen(
            settings: settings,
            progress: progress,
            today: max(lastReadDate ?? today, today)
        )) ?? progress

        guard let nextReadingDay = schedule.findNextReadingDay(today: today),
              let targetPages = schedule.getDailyReadingRecord(for: nextReadingDay)?.targetPages else {
            return 1
        }

        return max(1, targetPages - schedule.lastReadPage)
    }
}
