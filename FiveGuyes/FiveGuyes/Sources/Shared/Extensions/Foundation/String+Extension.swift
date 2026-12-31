//
//  String+Extension.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/4/24.
//

import Foundation

extension String {
    /// 목적격 조사 "을/를"을 고른다.
    func postPositionParticle() -> String {
        endsWithFinalConsonant ? "을" : "를"
    }

    /// 보조사 "은/는"을 고른다.
    func subjectParticle() -> String {
        endsWithFinalConsonant ? "은" : "는"
    }

    /// 마지막 글자를 읽었을 때 받침이 있는지. 숫자는 한자어로 읽고, 알파벳은 l·m·n·r로 끝날 때만 받침으로 본다.
    private var endsWithFinalConsonant: Bool {
        guard let lastCharacter = self.last,
              let unicodeValue = UnicodeScalar(String(lastCharacter))?.value else { return false }

        if lastCharacter.isNumber, let lastDigit = Int(String(lastCharacter)) {
            // 영, 일, 삼, 육, 칠, 팔
            return [0, 1, 3, 6, 7, 8].contains(lastDigit)
        }

        if unicodeValue < 0xAC00 || unicodeValue > 0xD7A3 {
            return ["l", "m", "n", "r"].contains(lastCharacter.lowercased())
        }

        return (unicodeValue - 0xAC00) % 28 > 0
    }

    func removingParenthesesContent() -> String {
         return self.replacingOccurrences(of: "\\(.*?\\)", with: "", options: .regularExpression)
             .trimmingCharacters(in: .whitespacesAndNewlines)
     }
}

extension String {
    /// 날짜 키 파싱은 `ReadingDateKey` 단일 경로를 사용합니다.
    /// 포맷 안정성(`en_US_POSIX`)과 정책 시간대(`Calendar.app.timeZone`)를 함께 보장하기 위함입니다.
    func toReadingDateKey() -> ReadingDateKey? {
        ReadingDateKey(parsing: self, calendar: .app)
    }
}
