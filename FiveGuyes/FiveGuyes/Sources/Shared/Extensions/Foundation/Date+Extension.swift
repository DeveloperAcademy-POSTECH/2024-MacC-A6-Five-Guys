//
//  Date+Extension.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/9/24.
//

import Foundation

extension Date {
    /// 지정된 일 수만큼 날짜를 추가합니다.
    /// - Parameter days: 추가할 일 수 (음수일 경우 감소)
    /// - Returns: 일 수가 추가된 새로운 `Date`
    func addDays(_ days: Int) -> Date {
        return Calendar.app.date(byAdding: .day, value: days, to: self) ?? self
    }

    /// `yyyy년 MM월 dd일` 형식으로 변환하여 문자열로 반환합니다.
    func toKoreanDateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy년 MM월 dd일"
        return formatter.string(from: self)
    }

    /// `yyyy년 M월` 형식으로 변환하여 문자열로 반환합니다.
    func calendarHeaderString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy년 M월"
        return formatter.string(from: self)
    }

    /// `MM월 dd일` 형식으로 변환하여 문자열로 반환합니다.
    func toKoreanDateStringWithoutYear() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM월 dd일"
        return formatter.string(from: self)
    }

    /// `M월 d일 EEEE` 형식으로 변환하여 문자열로 반환합니다.
    func formattedCompletionDateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M월 d일 EEEE"
        return formatter.string(from: self)
    }

    /// `M월 d일 오후 h:mm` 형식으로 변환하여 문자열로 반환합니다.
    func toKoreanDateTimeString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 a h:mm"
        return formatter.string(from: self)
    }

    /// 년과 월을 문자로 반환합니다.
    func toYearMonthString() -> String {
        let formatter = Date.FormatStyle()
            .year(.defaultDigits)
            .month(.abbreviated)
        return self.formatted(formatter)
    }
}

extension Date {
    var readingDateKey: ReadingDateKey {
        ReadingDateKey(date: self, calendar: .app)
    }
}

extension Date {
    /// 시간 부분을 버리기
    var onlyDate: Date {
        let component = Calendar.app.dateComponents([.year, .month, .day], from: self)
        return Calendar.app.date(from: component) ?? Date()
    }
}
