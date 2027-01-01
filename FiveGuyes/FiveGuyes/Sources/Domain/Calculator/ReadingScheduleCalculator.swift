//
//  ReadingScheduleCalculator.swift
//  FiveGuyes
//
//  Created by zaehorang on 2025-10-24.
//

import Foundation

// MARK: - Error Types

/// 스케줄 계산 중 발생할 수 있는 에러 타입
enum ScheduleCalculationError: Error {
    /// 목표 종료일이 이미 지난 경우
    case targetDatePassed
    /// 잘못된 날짜 범위 (startDate > endDate)
    case invalidDateRange
    /// 잘못된 페이지 범위 (startPage > endPage 등)
    case invalidPageRange
    /// 남은 쪽이 있는데 나눌 날이 없는 경우
    case noReadingDays
    /// 하위 Calculator에서 발생한 에러를 래핑
    case calculationFailed(underlying: Error)
}

// MARK: - ReadingScheduleCalculator

/// 독서 스케줄을 계산하는 Pure Function 기반 Calculator
struct ReadingScheduleCalculator {

    // MARK: - Properties

    private let dateMath: DateMathCalculator
    private let pageMath: PageMathCalculator

    // MARK: - Initialization

    init(
        dateMath: DateMathCalculator = DateMathCalculator(),
        pageMath: PageMathCalculator = PageMathCalculator()
    ) {
        self.dateMath = dateMath
        self.pageMath = pageMath
    }

    // MARK: - Public Methods

    /// 초기 스케줄을 생성합니다.
    ///
    /// 독서 시작 시 전체 기간에 대한 일일 목표 페이지를 계산합니다.
    ///
    /// - Parameters:
    ///   - settings: 독서 설정 (시작/종료일, 페이지 범위 등)
    /// - Returns: 일일 목표가 설정된 FGReadingProgress
    /// - Throws:
    ///   - `ScheduleCalculationError.invalidDateRange`: 날짜 범위 오류
    ///   - `ScheduleCalculationError.invalidPageRange`: 페이지 범위 오류
    ///   - `ScheduleCalculationError.calculationFailed`: 계산 실패
    func createInitialSchedule(
        settings: FGUserSetting,
        activeTimeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID
    ) throws -> FGReadingProgress {
        do {
            let records = try makeScheduleSegment(
                settings: settings,
                startDate: settings.startDate,
                startPageExclusive: settings.startPage - 1,
                activeTimeZoneID: activeTimeZoneID
            )

            return FGReadingProgress(
                dailyReadingRecords: records,
                lastReadDate: nil,
                lastReadPage: settings.startPage - 1
            )
        } catch let error as DateMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        } catch let error as PageMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        }
    }

    /// 오늘 읽기 기록을 반영합니다.
    ///
    /// 사용자가 오늘 읽은 페이지를 기록하고, 필요 시 미래 목표를 재조정합니다.
    ///
    /// **중요:**
    /// - `date`는 이미 `adjustedForDailyBoundary()` 적용된 날짜여야 함
    /// - Calculator 내부에서 날짜 보정하지 않음
    ///
    /// - Parameters:
    ///   - settings: 독서 설정
    ///   - progress: 현재 독서 진행 상황
    ///   - pagesRead: 오늘 읽은 페이지 수
    ///   - date: 기록 날짜 (이미 보정 완료)
    /// - Returns: (progress: 업데이트된 FGReadingProgress, updatedSettings: 설정 변경 시 새 설정)
    /// - Throws:
    ///   - `ScheduleCalculationError.calculationFailed`: 재조정 실패
    func applyTodayReading(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        pagesRead: Int,
        date: Date,
        activeTimeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID
    ) throws -> (progress: FGReadingProgress, updatedSettings: FGUserSetting?) {
        let key = date.readingDateKey
        let isBeforeStartDate = key < settings.startDateKey
        var newRecords = progress.dailyReadingRecords

        let currentRecord = newRecords[key.rawValue] ?? ReadingRecord(targetPages: 0, pagesRead: 0)
        // forward-only 정책: "지금 쓰는 레코드"만 현재 타임존 스냅샷으로 기록한다.
        newRecords[key.rawValue] = ReadingRecord(
            targetPages: currentRecord.targetPages,
            pagesRead: pagesRead,
            timeZoneID: activeTimeZoneID
        )

        var updatedSettings: FGUserSetting?
        let excludedKey = settings.excludedReadingDayKeys.first(where: { $0 == key })
        if excludedKey != nil {
            let newExcludedDayKeys = settings.excludedReadingDayKeys.filter { $0 != key }
            updatedSettings = FGUserSetting(
                startPage: settings.startPage,
                targetEndPage: settings.targetEndPage,
                startDateKey: settings.startDateKey,
                targetEndDateKey: settings.targetEndDateKey,
                excludedReadingDayKeys: newExcludedDayKeys
            )
        }

        let updatedProgress = FGReadingProgress(
            dailyReadingRecords: newRecords,
            lastReadDate: date,
            lastReadPage: pagesRead
        )

        let shouldRecalculate = needsRecalculation(
            hasUpdatedSettings: updatedSettings != nil,
            currentTargetPages: currentRecord.targetPages,
            pagesRead: pagesRead,
            isBeforeStartDate: isBeforeStartDate
        )

        if shouldRecalculate {
            newRecords[key.rawValue] = ReadingRecord(
                targetPages: pagesRead,
                pagesRead: pagesRead,
                timeZoneID: activeTimeZoneID
            )

            let adjustedSettings = updatedSettings ?? settings
            let baseDate = recalculationBaseDate(
                isBeforeStartDate: isBeforeStartDate,
                settings: adjustedSettings,
                recordDate: date
            )

            let recalculatedProgress = try adjustFutureTargets(
                settings: adjustedSettings,
                progress: FGReadingProgress(
                    dailyReadingRecords: newRecords,
                    lastReadDate: date,
                    lastReadPage: pagesRead
                ),
                fromDate: baseDate,
                activeTimeZoneID: activeTimeZoneID
            )

            return (progress: recalculatedProgress, updatedSettings: updatedSettings)
        }

        return (progress: updatedProgress, updatedSettings: updatedSettings)
    }

    /// 미래 목표를 재조정합니다.
    ///
    /// - Parameters:
    ///   - settings: 독서 설정
    ///   - progress: 현재 독서 진행 상황
    ///   - fromDate: 재조정 시작 날짜 (이 날 다음날부터 재계산)
    /// - Returns: 미래 목표가 재조정된 FGReadingProgress
    /// - Throws:
    ///   - `ScheduleCalculationError.calculationFailed`: 재조정 실패
    func adjustFutureTargets(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        fromDate: Date,
        activeTimeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID
    ) throws -> FGReadingProgress {
        let nextDay = fromDate.addDays(1)

        if progress.lastReadPage >= settings.targetEndPage {
            return mergeProgress(
                base: progress,
                replacingFrom: nextDay,
                with: [:]
            )
        }

        do {
            let newSegment = try makeScheduleSegment(
                settings: distributionSettings(settings: settings, progress: progress, from: nextDay),
                startDate: nextDay,
                startPageExclusive: progress.lastReadPage,
                activeTimeZoneID: activeTimeZoneID
            )

            let mergedProgress = mergeProgress(
                base: progress,
                replacingFrom: nextDay,
                with: newSegment
            )

            return mergedProgress
        } catch let error as DateMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        } catch let error as PageMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        }
    }

    /// 앱 재접속 시 목표를 재분배합니다.
    /// - Parameters:
    ///   - settings: 독서 설정
    ///   - progress: 현재 독서 진행 상황
    ///   - today: 오늘 날짜 (이미 보정 완료)
    /// - Returns: 재분배된 FGReadingProgress
    /// - Throws:
    ///   - `ScheduleCalculationError.targetDatePassed`: 목표일 지남
    ///   - `ScheduleCalculationError.calculationFailed`: 재분배 실패
    func rescheduleOnAppOpen(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        today: Date,
        activeTimeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID
    ) throws -> FGReadingProgress {
        if today.readingDateKey > settings.targetEndDateKey {
            throw ScheduleCalculationError.targetDatePassed
        }

        let todayKey = today.readingDateKey
        if let todayRecord = progress.dailyReadingRecords[todayKey.rawValue],
           todayRecord.pagesRead > 0 {
            return progress
        }

        if settings.startDateKey >= today.readingDateKey {
            return progress
        }

        do {
            let newSegment = try makeScheduleSegment(
                settings: distributionSettings(settings: settings, progress: progress, from: today),
                startDate: today,
                startPageExclusive: progress.lastReadPage,
                activeTimeZoneID: activeTimeZoneID
            )

            let mergedProgress = mergeProgress(
                base: progress,
                replacingFrom: today,
                with: newSegment
            )

            return mergedProgress
        } catch let error as DateMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        } catch let error as PageMathCalculator.MathError {
            throw ScheduleCalculationError.calculationFailed(underlying: error)
        }
    }

    /// 설정 변경 후 목표를 재분배합니다.
    ///
    /// 이미 읽은 기록과 마지막으로 읽은 쪽은 유지하고, 남은 쪽만 남은 날에 다시 나눕니다.
    /// - Parameters:
    ///   - newSettings: 새로운 설정
    ///   - progress: 현재 독서 진행 상황
    ///   - today: 오늘 날짜 (이미 보정 완료)
    /// - Returns: 설정 변경이 반영된 FGReadingProgress
    /// - Throws:
    ///   - `ScheduleCalculationError.noReadingDays`: 남은 쪽이 있는데 읽을 날이 없음
    ///   - `ScheduleCalculationError.calculationFailed`: 재분배 실패
    func rescheduleForSettingsChange(
        newSettings: FGUserSetting,
        progress: FGReadingProgress,
        today: Date,
        activeTimeZoneID: String = ReadingRecord.legacyDefaultTimeZoneID
    ) throws -> FGReadingProgress {
        let hasRemainingPages = progress.lastReadPage < newSettings.targetEndPage
        if hasRemainingPages && remainingPlan(settings: newSettings, progress: progress, today: today).days <= 0 {
            throw ScheduleCalculationError.noReadingDays
        }

        let firstDate = firstRemainingDate(settings: newSettings, progress: progress, today: today)

        return try adjustFutureTargets(
            settings: newSettings,
            progress: cleanedProgress(progress: progress, settings: newSettings),
            fromDate: firstDate.addDays(-1),
            activeTimeZoneID: activeTimeZoneID
        )
    }

    /// 설정대로 재분배했을 때 남은 날 수와 하루 분량을 계산합니다.
    func remainingPlan(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        today: Date
    ) -> RemainingReadingPlan {
        let firstDate = firstRemainingDate(settings: settings, progress: progress, today: today)
        let remainingDays = (try? dateMath.validDays(
            from: firstDate,
            to: settings.targetEndDate,
            excluding: excludingReadDays(settings: settings, progress: progress).excludedReadingDays
        )) ?? 0
        let remainingPages = settings.targetEndPage - max(progress.lastReadPage, settings.startPage - 1)

        guard remainingDays > 0, remainingPages > 0 else {
            return RemainingReadingPlan(days: remainingDays, pagesPerDay: 0)
        }

        // 남은 쪽이 남은 날보다 적어도 0쪽으로 안내하지 않는다.
        return RemainingReadingPlan(days: remainingDays, pagesPerDay: max(1, remainingPages / remainingDays))
    }

    // MARK: - Private Helper Methods

    /// 이미 읽은 날에는 분량을 배정하지 않도록 쉬는 날에 더합니다.
    ///
    /// 시간대가 바뀌어 오늘이 전날로 돌아가면 나눌 기간 안에 이미 읽은 날이 있을 수 있습니다.
    private func excludingReadDays(settings: FGUserSetting, progress: FGReadingProgress) -> FGUserSetting {
        // 일정은 정규 키로 만들므로, 정규 형식이 아닌 옛 키까지 빼면 날 수와 배정이 어긋난다.
        let readDayKeys = progress.dailyReadingRecords
            .filter { $0.value.pagesRead > 0 }
            .compactMap { ReadingDateKey(parsing: $0.key) }

        return FGUserSetting(
            startPage: settings.startPage,
            targetEndPage: settings.targetEndPage,
            startDateKey: settings.startDateKey,
            targetEndDateKey: settings.targetEndDateKey,
            excludedReadingDayKeys: Array(Set(settings.excludedReadingDayKeys + readDayKeys))
        )
    }

    /// 분량을 나눌 때 쓸 설정. 이미 읽은 날을 뺍니다.
    ///
    /// 남은 날이 모두 이미 읽은 날이면 나눌 날이 없어 기록을 저장할 수 없으므로, 설정을 그대로 씁니다.
    private func distributionSettings(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        from startDate: Date
    ) -> FGUserSetting {
        let adjusted = excludingReadDays(settings: settings, progress: progress)
        let unreadDays = try? dateMath.validDays(
            from: startDate,
            to: settings.targetEndDate,
            excluding: adjusted.excludedReadingDays
        )

        return (unreadDays ?? 0) > 0 ? adjusted : settings
    }

    /// 남은 쪽을 나누기 시작할 날짜. 오늘 이미 읽었으면 내일부터이고, 시작일보다 빠를 수 없습니다.
    private func firstRemainingDate(
        settings: FGUserSetting,
        progress: FGReadingProgress,
        today: Date
    ) -> Date {
        let hasReadToday = (progress.getDailyReadingRecord(for: today)?.pagesRead ?? 0) > 0
        let nextReadableDate = hasReadToday ? today.addDays(1) : today

        return nextReadableDate.readingDateKey < settings.startDateKey ? settings.startDate : nextReadableDate
    }

    private func needsRecalculation(
        hasUpdatedSettings: Bool,
        currentTargetPages: Int,
        pagesRead: Int,
        isBeforeStartDate: Bool
    ) -> Bool {
        hasUpdatedSettings ||
            (currentTargetPages != 0 && pagesRead != currentTargetPages) ||
            (isBeforeStartDate && pagesRead > 0)
    }

    private func recalculationBaseDate(
        isBeforeStartDate: Bool,
        settings: FGUserSetting,
        recordDate: Date
    ) -> Date {
        isBeforeStartDate ? settings.startDate.addDays(-1) : recordDate
    }

    private func makeScheduleSegment(
        settings: FGUserSetting,
        startDate: Date,
        startPageExclusive: Int,
        activeTimeZoneID: String
    ) throws -> [String: ReadingRecord] {
        let validDays = try dateMath.validDays(
            from: startDate,
            to: settings.targetEndDate,
            excluding: settings.excludedReadingDays
        )

        // 시작 쪽보다 앞(음수 포함)을 기록했어도 책의 시작 쪽부터 나눈다.
        let startPageExclusive = max(startPageExclusive, settings.startPage - 1)
        let startPage = startPageExclusive + 1
        let endPage = settings.targetEndPage

        let divisionResult = try pageMath.dividePages(
            from: startPage,
            to: endPage,
            over: validDays
        )

        var pagesPerValidDay: [Int] = []
        pagesPerValidDay.reserveCapacity(validDays)

        let extraStartIndex = validDays - divisionResult.remainder
        for index in 0..<validDays {
            let isExtraDay = index >= extraStartIndex
            let pagesForDay = divisionResult.daily + (isExtraDay ? 1 : 0)
            pagesPerValidDay.append(pagesForDay)
        }

        var records: [String: ReadingRecord] = [:]
        var cumulativePages = startPageExclusive
        var currentDate = startDate
        let excludedKeys = Set(settings.excludedReadingDayKeys)
        var validDayIndex = 0

        let endKey = settings.targetEndDateKey

        while currentDate.readingDateKey <= endKey,
              validDayIndex < pagesPerValidDay.count {
            let key = currentDate.readingDateKey

            if !excludedKeys.contains(key) {
                let pagesForDay = pagesPerValidDay[validDayIndex]
                cumulativePages += pagesForDay

                records[key.rawValue] = ReadingRecord(
                    targetPages: cumulativePages,
                    pagesRead: 0,
                    timeZoneID: activeTimeZoneID
                )

                validDayIndex += 1
            }

            currentDate = currentDate.addDays(1)
        }

        return records
    }

    private func mergeProgress(
        base: FGReadingProgress,
        replacingFrom replacingDate: Date,
        with segment: [String: ReadingRecord]
    ) -> FGReadingProgress {
        var mergedRecords = base.dailyReadingRecords
        let replacingKey = replacingDate.readingDateKey

        // 시간대가 바뀌어 오늘이 전날로 돌아가면 오늘 뒤에도 이미 읽은 기록이 있을 수 있다. 읽은 기록은 지우지 않는다.
        mergedRecords = mergedRecords.filter { key, record in
            ReadingDateKey.fromStoredKey(key) < replacingKey || record.pagesRead > 0
        }

        for (key, record) in segment where mergedRecords[key] == nil {
            mergedRecords[key] = record
        }

        return FGReadingProgress(
            dailyReadingRecords: mergedRecords,
            lastReadDate: base.lastReadDate,
            lastReadPage: base.lastReadPage
        )
    }

    /// 새 설정에 맞지 않는 계획을 지웁니다. 실제로 읽은 기록은 기간이 바뀌어도 남깁니다.
    private func cleanedProgress(
        progress: FGReadingProgress,
        settings: FGUserSetting
    ) -> FGReadingProgress {
        let startKey = settings.startDateKey
        let endKey = settings.targetEndDateKey
        let excludedKeys = Set(settings.excludedReadingDayKeys)

        let cleanedRecords = progress.dailyReadingRecords.filter { key, record in
            if record.pagesRead > 0 { return true }

            let readingDateKey = ReadingDateKey.fromStoredKey(key)
            return readingDateKey >= startKey
                && readingDateKey <= endKey
                && !excludedKeys.contains(readingDateKey)
        }

        return FGReadingProgress(
            dailyReadingRecords: cleanedRecords,
            lastReadDate: progress.lastReadDate,
            lastReadPage: progress.lastReadPage
        )
    }
}
