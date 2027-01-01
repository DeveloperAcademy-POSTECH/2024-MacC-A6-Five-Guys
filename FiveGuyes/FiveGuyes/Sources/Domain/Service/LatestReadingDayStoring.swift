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

    /// 이 규칙이 없던 버전의 기록에서 기준을 만들었는지 나타냅니다. 한 번만 만듭니다.
    func hasSeededFromRecords() -> Bool
    func markSeededFromRecords()

    /// 붙잡힌 오늘을 분석 이벤트로 이미 남긴 상황의 표시입니다.
    func loggedHeldMark() -> String?
    func saveLoggedHeldMark(_ mark: String)
}

extension LatestReadingDayStoring {
    /// 이 규칙이 없던 버전에서 남긴 기록도 "이미 지낸 날"로 셉니다. 읽는 책에서 읽은 쪽이 있는 날만 봅니다.
    ///
    /// 그 뒤의 기록은 `today()`가 이미 기억한 날에 남습니다. 다시 찾으면 `today()`가 버린 앞선 날이 되살아나므로 한 번만 합니다.
    /// 책을 읽지 못해도 다시 하지 않습니다. 다음에는 iCloud에서 받은 기록이 섞여 있을 수 있습니다.
    ///
    /// - Parameter books: 아직 기준을 만들지 않았을 때만 읽습니다.
    func seedOnce(from books: @autoclosure () throws -> [FGUserBook]) {
        guard !hasSeededFromRecords() else { return }
        markSeededFromRecords()
        let latestReadKey = ((try? books()) ?? [])
            .filter { !$0.completionStatus.isCompleted }
            .flatMap { $0.readingProgress.dailyReadingRecords }
            .filter { $0.value.pagesRead > 0 }
            .compactMap { ReadingDateKey(parsing: $0.key) }
            .max()
        guard let latestReadKey else { return }

        if let current = latestDayKey().flatMap({ ReadingDateKey(parsing: $0) }), current >= latestReadKey { return }
        saveLatestDayKey(latestReadKey.rawValue)
    }
}
