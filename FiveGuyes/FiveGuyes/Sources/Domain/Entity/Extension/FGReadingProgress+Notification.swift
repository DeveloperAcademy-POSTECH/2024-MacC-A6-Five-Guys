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
    /// 그래서 앱이 그날 보여 주는 "오늘은 N쪽까지"와 항상 맞습니다. 구할 수 없으면 1쪽입니다.
    func findNextReadingPages(today: Date) -> Int {
        guard let nextReadingDay = findNextReadingDay(today: today),
              let targetPages = getDailyReadingRecord(for: nextReadingDay)?.targetPages else {
            return 1
        }

        return max(1, targetPages - lastReadPage)
    }
}
