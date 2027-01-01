//
//  ReadingDateProviderTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("오늘은 앱이 이미 지낸 날보다 앞으로 돌아가지 않는다")
struct ReadingDateProviderTests {
    private let seoul = Self.calendar("Asia/Seoul")
    private let honolulu = Self.calendar("Pacific/Honolulu")
    private let sydney = Self.calendar("Australia/Sydney")
    private let losAngeles = Self.calendar("America/Los_Angeles")

    @Test("저장소가 없으면 기기 시간으로 계산한 날짜를 그대로 쓴다")
    func todayWithoutStoreIsDeviceDay() {
        let now = Self.instant("2027-01-10T01:00:00Z")
        let provider = DefaultReadingDateProvider(
            dayBoundaryPolicy: FixedDayBoundary(now: now, calendar: seoul),
            calendar: seoul
        )

        #expect(provider.today() == FixedDayBoundary(now: now, calendar: seoul).adjustedNow())
    }

    @Test("서울에서 10일을 지내고 호놀룰루로 가면 현지가 9일이어도 오늘은 10일이다")
    func todayIsHeldAfterMovingWest() {
        let store = LatestReadingDayStoreSpy()
        let logger = AnalyticsEventLoggerSpy()
        // 서울 1월 10일 10:00
        let seoulProvider = makeProvider(now: "2027-01-10T01:00:00Z", calendar: seoul, store: store, logger: logger)
        #expect(key(seoulProvider.today(), seoul) == "2027-01-10")

        // 아홉 시간 뒤 호놀룰루는 1월 10일 00:00. 새벽 4시 전이라 기기 날짜는 9일이다.
        let honoluluProvider = makeProvider(now: "2027-01-10T10:00:00Z", calendar: honolulu, store: store, logger: logger)
        let today = honoluluProvider.today()

        // 붙잡은 날의 자정(호놀룰루 1월 10일 00:00)을 돌려준다.
        #expect(today == Self.instant("2027-01-10T10:00:00Z"))
        #expect(store.latestDayKey() == "2027-01-10")
        #expect(logger.events == [.todayHeld(daysHeld: 1)])
    }

    @Test("붙잡힌 오늘을 여러 번 물어도 분석 이벤트는 상황마다 한 번만 남는다")
    func heldTodayIsLoggedOncePerSituation() {
        let store = LatestReadingDayStoreSpy(latestDayKey: "2027-01-10")
        let logger = AnalyticsEventLoggerSpy()
        let provider = makeProvider(now: "2027-01-10T10:00:00Z", calendar: honolulu, store: store, logger: logger)

        _ = provider.today()
        _ = provider.today()
        _ = makeProvider(now: "2027-01-10T12:00:00Z", calendar: honolulu, store: store, logger: logger).today()

        #expect(logger.events == [.todayHeld(daysHeld: 1)])
    }

    @Test("현지 날짜가 붙잡은 날을 따라잡으면 다시 기기 날짜로 간다")
    func todayFollowsDeviceOnceItCatchesUp() {
        let store = LatestReadingDayStoreSpy(latestDayKey: "2027-01-10")
        let logger = AnalyticsEventLoggerSpy()

        // 호놀룰루 1월 10일 09:00
        let sameDay = makeProvider(now: "2027-01-10T19:00:00Z", calendar: honolulu, store: store, logger: logger)
        // 붙잡기가 끝나면 다시 4시간 이른 시각을 돌려준다.
        #expect(sameDay.today() == Self.instant("2027-01-10T15:00:00Z"))
        // 호놀룰루 1월 11일 09:00
        let nextDay = makeProvider(now: "2027-01-11T19:00:00Z", calendar: honolulu, store: store, logger: logger)
        #expect(key(nextDay.today(), honolulu) == "2027-01-11")

        #expect(store.latestDayKey() == "2027-01-11")
        #expect(logger.events.isEmpty)
    }

    @Test("시드니에서 로스앤젤레스로 가 이틀이 돌아가도 붙잡는다")
    func todayIsHeldForTwoDays() {
        let store = LatestReadingDayStoreSpy()
        let logger = AnalyticsEventLoggerSpy()
        // 시드니 1월 11일 05:00
        let sydneyProvider = makeProvider(now: "2027-01-10T18:00:00Z", calendar: sydney, store: store, logger: logger)
        #expect(key(sydneyProvider.today(), sydney) == "2027-01-11")

        // 같은 순간 로스앤젤레스는 1월 10일 10:00이다. 하루가 돌아간다.
        let oneDayBack = makeProvider(now: "2027-01-10T18:00:00Z", calendar: losAngeles, store: store, logger: logger)
        #expect(key(oneDayBack.today(), losAngeles) == "2027-01-11")

        // 저장된 날이 기기 날짜보다 이틀 뒤여도 붙잡는다.
        let twoDaysStore = LatestReadingDayStoreSpy(latestDayKey: "2027-01-12")
        let twoDaysBack = makeProvider(now: "2027-01-10T18:00:00Z", calendar: losAngeles, store: twoDaysStore, logger: logger)
        #expect(key(twoDaysBack.today(), losAngeles) == "2027-01-12")

        #expect(logger.events == [.todayHeld(daysHeld: 1), .todayHeld(daysHeld: 2)])
    }

    @Test("사흘 이상 돌아가면 기기 날짜를 고친 것으로 보고 기기 날짜를 따른다")
    func todayIsNotHeldBeyondLimit() {
        let store = LatestReadingDayStoreSpy(latestDayKey: "2027-01-13")
        let logger = AnalyticsEventLoggerSpy()
        let provider = makeProvider(now: "2027-01-10T01:00:00Z", calendar: seoul, store: store, logger: logger)

        #expect(key(provider.today(), seoul) == "2027-01-10")
        #expect(store.latestDayKey() == "2027-01-10")
        #expect(logger.events.isEmpty)
    }

    @Test("자정이 없는 서머타임 전환일에도 사흘 돌아가면 붙잡지 않는다")
    func todayIsNotHeldBeyondLimitOnDayWithoutMidnight() {
        let santiago = Self.calendar("America/Santiago")
        let store = LatestReadingDayStoreSpy(latestDayKey: "2027-09-08")
        let logger = AnalyticsEventLoggerSpy()
        // 산티아고 2027년 9월 5일 12:00. 이날은 01:00에 시작한다.
        let provider = makeProvider(now: "2027-09-05T15:00:00Z", calendar: santiago, store: store, logger: logger)

        #expect(key(provider.today(), santiago) == "2027-09-05")
        #expect(logger.events.isEmpty)
    }

    @Test("동쪽으로 가 날짜가 앞으로 가면 기기 날짜를 따른다")
    func todayMovesForwardWhenMovingEast() {
        let store = LatestReadingDayStoreSpy()
        let logger = AnalyticsEventLoggerSpy()
        // 호놀룰루 1월 9일 20:00
        let honoluluProvider = makeProvider(now: "2027-01-10T06:00:00Z", calendar: honolulu, store: store, logger: logger)
        #expect(key(honoluluProvider.today(), honolulu) == "2027-01-09")

        // 같은 순간 서울은 1월 10일 15:00
        let seoulProvider = makeProvider(now: "2027-01-10T06:00:00Z", calendar: seoul, store: store, logger: logger)
        #expect(key(seoulProvider.today(), seoul) == "2027-01-10")
        #expect(logger.events.isEmpty)
    }

    @Test("저장된 값을 날짜로 읽을 수 없으면 기기 날짜를 따르고 값을 바로잡는다")
    func unreadableStoredDayIsReplaced() {
        let store = LatestReadingDayStoreSpy(latestDayKey: "٢٠٢٧-٠١-١١")
        let provider = makeProvider(now: "2027-01-10T01:00:00Z", calendar: seoul, store: store, logger: AnalyticsEventLoggerSpy())

        #expect(key(provider.today(), seoul) == "2027-01-10")
        #expect(store.latestDayKey() == "2027-01-10")
    }

    @Test("새벽 4시 전에는 전날을 오늘로 보고, 그날을 지낸 날로 기억한다")
    func dayBoundaryAppliesBeforeRemembering() {
        let store = LatestReadingDayStoreSpy()
        // 서울 1월 10일 03:59
        let provider = makeProvider(now: "2027-01-09T18:59:00Z", calendar: seoul, store: store, logger: AnalyticsEventLoggerSpy())

        #expect(key(provider.today(), seoul) == "2027-01-09")
        #expect(store.latestDayKey() == "2027-01-09")
    }

    @Test("자정 무렵 두 곳에서 동시에 물어도 더 늦은 날을 이른 날로 덮지 않는다")
    func concurrentCallsKeepLatestDay() async {
        let store = PausingLatestReadingDayStore()
        let provider = DefaultReadingDateProvider(
            dayBoundaryPolicy: AdvancingDayBoundary(
                first: Self.instant("2027-01-10T01:00:00Z"),
                later: Self.instant("2027-01-11T01:00:00Z")
            ),
            latestDayStore: store,
            calendar: seoul
        )

        // 10일을 저장하기 직전에 다른 호출이 11일을 묻는다.
        await withCheckedContinuation { continuation in
            store.onFirstSave = {
                let finished = DispatchSemaphore(value: 0)
                DispatchQueue.global().async {
                    _ = provider.today()
                    finished.signal()
                    continuation.resume()
                }
                _ = finished.wait(timeout: .now() + 0.3)
            }
            _ = provider.today()
        }

        #expect(store.latestDayKey() == "2027-01-11")
    }

    // MARK: - 기록으로 기준 만들기

    @Test("읽는 책에서 읽은 쪽이 있는 가장 늦은 날을 지낸 날로 기억한다", arguments: [
        (nil, "2027-01-05"),
        ("2027-01-03", "2027-01-05"), // 기억한 날이 더 이르면 기록을 따른다
        ("2027-01-09", "2027-01-09"), // 기억한 날이 더 늦으면 되돌리지 않는다
        ("zzz", "2027-01-05") // 기억한 값을 날짜로 읽을 수 없으면 기록을 따른다
    ])
    func seedingUsesLatestReadDay(storedKey: String?, expectedKey: String) {
        let store = LatestReadingDayStoreSpy(latestDayKey: storedKey)

        store.seedOnce(from: [
            // 읽지 않은 날과 날짜로 읽을 수 없는 키, 완독한 책은 세지 않는다.
            Self.book(pagesRead: ["2027-01-04": 40, "2027-01-05": 50, "2027-01-06": 0, "٢٠٢٧-٠١-٠٧": 70]),
            Self.book(pagesRead: ["2027-01-08": 100], isCompleted: true)
        ])

        #expect(store.latestDayKey() == expectedKey)
    }

    @Test("기기 날짜를 나흘 앞으로 돌려 기록했다 되돌리면, 앱을 다시 켜도 버린 날이 되살아나지 않는다")
    func rejectedDayDoesNotReturn() {
        let store = LatestReadingDayStoreSpy()
        let books = [Self.book(pagesRead: ["2027-01-14": 40])]

        for day in ["2027-01-10", "2027-01-12"] {
            store.seedOnce(from: books)
            let provider = makeProvider(now: "\(day)T01:00:00Z", calendar: seoul, store: store, logger: AnalyticsEventLoggerSpy())
            #expect(key(provider.today(), seoul) == day)
        }
    }

    @Test("기준을 이미 만들었으면 책을 읽지 않고, 읽지 못했으면 다시 만들지 않는다")
    func seedingReadsBooksOnlyOnce() {
        let store = LatestReadingDayStoreSpy()
        var readCount = 0
        func readBooks() throws -> [FGUserBook] {
            readCount += 1
            throw CocoaError(.fileReadUnknown)
        }

        store.seedOnce(from: try readBooks())
        store.seedOnce(from: try readBooks())

        #expect(readCount == 1)
        #expect(store.latestDayKey() == nil)
    }

    // MARK: - Helpers

    private static func book(pagesRead: [String: Int], isCompleted: Bool = false) -> FGUserBook {
        let sample = CloudBackupFixture.book()
        return FGUserBook(
            id: sample.id,
            bookMetaData: sample.bookMetaData,
            userSettings: sample.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: pagesRead.mapValues { ReadingRecord(targetPages: 100, pagesRead: $0) },
                lastReadDate: nil,
                lastReadPage: 0
            ),
            completionStatus: FGCompletionStatus(isCompleted: isCompleted, reviewAfterCompletion: "")
        )
    }

    private func makeProvider(
        now: String,
        calendar: Calendar,
        store: LatestReadingDayStoreSpy,
        logger: AnalyticsEventLoggerSpy
    ) -> DefaultReadingDateProvider {
        DefaultReadingDateProvider(
            dayBoundaryPolicy: FixedDayBoundary(now: Self.instant(now), calendar: calendar),
            latestDayStore: store,
            analyticsLogger: logger,
            calendar: calendar
        )
    }

    private func key(_ date: Date, _ calendar: Calendar) -> String {
        ReadingDateKey(date: date, calendar: calendar).rawValue
    }

    private static func calendar(_ timeZoneID: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        guard let timeZone = TimeZone(identifier: timeZoneID) else {
            fatalError("Invalid time zone: \(timeZoneID)")
        }
        calendar.timeZone = timeZone
        return calendar
    }

    private static func instant(_ iso8601: String) -> Date {
        guard let date = ISO8601DateFormatter().date(from: iso8601) else {
            fatalError("Invalid instant: \(iso8601)")
        }
        return date
    }
}

private struct FixedDayBoundary: DayBoundaryProviding {
    let now: Date
    let calendar: Calendar

    func adjustedNow() -> Date {
        DefaultDayBoundaryPolicy(calendar: calendar).adjustedDate(from: now)
    }
}

/// 처음에는 `first`, 그 뒤에는 `later`를 돌려준다.
private final class AdvancingDayBoundary: DayBoundaryProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let first: Date
    private let later: Date
    private var wasCalled = false

    init(first: Date, later: Date) {
        self.first = first
        self.later = later
    }

    func adjustedNow() -> Date {
        lock.withLock {
            defer { wasCalled = true }
            return wasCalled ? later : first
        }
    }
}

/// 첫 저장 직전에 `onFirstSave`를 부른다.
private final class PausingLatestReadingDayStore: LatestReadingDayStoring, @unchecked Sendable {
    private let base = LatestReadingDayStoreSpy()
    private let lock = NSLock()
    private var firstSaveAction: (() -> Void)?

    var onFirstSave: (() -> Void)? {
        get { lock.withLock { firstSaveAction } }
        set { lock.withLock { firstSaveAction = newValue } }
    }

    func saveLatestDayKey(_ key: String) {
        let action = lock.withLock {
            defer { firstSaveAction = nil }
            return firstSaveAction
        }
        action?()
        base.saveLatestDayKey(key)
    }

    func latestDayKey() -> String? { base.latestDayKey() }
    func hasSeededFromRecords() -> Bool { base.hasSeededFromRecords() }
    func markSeededFromRecords() { base.markSeededFromRecords() }
    func loggedHeldMark() -> String? { base.loggedHeldMark() }
    func saveLoggedHeldMark(_ mark: String) { base.saveLoggedHeldMark(mark) }
}
