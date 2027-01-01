//
//  BookManagementUseCasesCloudBackupTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

/// 책을 고치는 모든 동작이 백업에 반영되는지 실제 저장소와 함께 확인한다.
extension BookManagementUseCasesTests {
    @MainActor
    @Test("등록, 재분배, 기록, 계획 수정, 완독, 소감, 삭제가 모두 iCloud에 반영된다")
    func everyWrite_reachesBackup() async throws {
        let server = FakeBackupServer()
        let device = try BackupTestDevice(server: server)
        let scheduler = NotificationSchedulerSpy()
        let today = makeDate("2025-01-05")
        let todayProvider = ReadingDateProviderStub(todayValue: today)
        let sample = createTestBook()

        let book = try await makeBookRegistrationUseCase(repo: device.repo, notificationScheduler: scheduler)
            .registerBook(RegisterBookInput(bookMetaData: sample.bookMetaData, userSettings: sample.userSettings))
        try await expectBackedUp(book.id, device: device)

        let registered = try #require(try server.payload(of: book.id))
        try await makeReadingLibraryUseCase(
            repo: device.repo, notificationScheduler: scheduler, todayProvider: todayProvider
        ).rescheduleOnAppOpen(bookId: book.id)
        try await expectBackedUp(book.id, device: device)
        #expect(try server.payload(of: book.id)?.dailyReadingRecords != registered.dailyReadingRecords)

        device.now += 1
        _ = try await makeDailyReadingUseCase(
            repo: device.repo, notificationScheduler: scheduler, todayProvider: todayProvider
        ).recordReading(bookId: book.id, pagesRead: 40)
        try await expectBackedUp(book.id, device: device)
        #expect(try server.payload(of: book.id)?.lastReadPage == 40)
        #expect(server.records[book.id]?.modifiedAt == device.now)

        try await makeReadingPlanUseCase(
            repo: device.repo, notificationScheduler: scheduler, todayProvider: todayProvider
        ).updateReadingPlan(
            bookId: book.id,
            change: ReadingPlanChange(
                targetEndPage: 250,
                startDate: sample.userSettings.startDate,
                targetEndDate: makeDate("2025-02-10"),
                excludedReadingDays: []
            )
        )
        try await expectBackedUp(book.id, device: device)
        #expect(try server.payload(of: book.id)?.targetEndPage == 250)

        let completion = makeBookCompletionUseCase(
            repo: device.repo, notificationScheduler: scheduler, todayProvider: todayProvider
        )
        try await completion.completeBook(id: book.id, review: "")
        try await expectBackedUp(book.id, device: device)
        #expect(try server.payload(of: book.id)?.isCompleted == true)
        #expect(try server.payload(of: book.id)?.targetEndDateKey == "2025-01-05")

        try await completion.updateCompletionReview(id: book.id, review: "좋았다")
        try await expectBackedUp(book.id, device: device)
        #expect(try server.payload(of: book.id)?.review == "좋았다")

        try await makeReadingLibraryUseCase(repo: device.repo, notificationScheduler: scheduler).deleteBook(id: book.id)
        await device.sync()
        #expect(server.records.isEmpty)
    }

    @MainActor
    @Test("iCloud에서 오늘보다 하루 뒤의 기록이 들어와도 오늘은 기기 날짜이고, 다시 나눠도 읽은 기록은 그대로다", arguments: [
        true, // 쓰던 기기에 다른 기기의 기록이 들어온다
        false // 새로 설치한 기기가 홈을 처음 읽기 전에 복원한다
    ])
    func laterRecordFromCloud_keepsDeviceTodayAndRecords(hasBook: Bool) async throws {
        let server = FakeBackupServer()
        let book = createTestBook()
        // 9일이 목표일인 책. 오늘이 10일로 바뀌면 목표 기간이 끝난 것으로 처리된다.
        let endingBook = FGUserBook(
            id: UUID(),
            bookMetaData: book.bookMetaData,
            userSettings: FGUserSetting(
                startPage: 1,
                targetEndPage: 300,
                startDate: makeDate("2025-01-01"),
                targetEndDate: makeDate("2025-01-09"),
                excludedReadingDays: []
            ),
            readingProgress: book.readingProgress,
            completionStatus: book.completionStatus
        )
        let otherDevice = try BackupTestDevice(server: server, books: [book, endingBook])
        await otherDevice.sync()
        let device = try BackupTestDevice(server: server)
        if hasBook { await device.sync() }

        let store = LatestReadingDayStoreSpy()
        // 앱은 백업을 시작하기 전에 기기의 책으로 기준을 만든다.
        store.seedOnce(from: try device.books())
        let library = makeReadingLibraryUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: DefaultReadingDateProvider(
                dayBoundaryPolicy: DayBoundaryStub(adjustedNowValue: makeDate("2025-01-09")),
                latestDayStore: store
            )
        )

        // 동쪽 시간대의 다른 기기에서 10일에 읽었다. 이 기기의 오늘인 9일은 아직 읽지 않았다.
        otherDevice.now += 1
        _ = try await makeDailyReadingUseCase(
            repo: otherDevice.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-10"))
        ).recordReading(bookId: book.id, pagesRead: 80)
        await otherDevice.sync()
        await device.sync()
        let received = try #require(try device.book(book.id)?.readingProgress)
        let backedUp = try server.payload(of: book.id)?.dailyReadingRecords

        #expect(try await library.fetchLibrarySnapshot().readingBooks.count == 2)
        #expect(library.today() == makeDate("2025-01-09"))
        try await library.rescheduleOnAppOpen(bookId: endingBook.id)
        try await library.rescheduleOnAppOpen(bookId: book.id)
        await device.sync()

        let progress = try #require(try device.book(book.id)?.readingProgress)
        #expect(progress.dailyReadingRecords != received.dailyReadingRecords) // 남은 분량을 실제로 다시 나눴다
        #expect(progress.dailyReadingRecords.mapValues(\.pagesRead).filter { $0.value > 0 } == ["2025-01-10": 80])
        #expect(progress.lastReadPage == 80)
        #expect(try server.payload(of: book.id)?.dailyReadingRecords == backedUp)
    }

    @MainActor
    @Test("분량을 다시 나누려고 책을 읽은 직후 iCloud에서 새 기록이 와도 덮지 않는다")
    func reschedule_doesNotOverwriteRecordArrivingMeanwhile() async throws {
        let device = try BackupTestDevice(server: FakeBackupServer())
        let book = createTestBook()
        try await device.repo.addBook(book)
        let newer = FGUserBook(
            id: book.id,
            bookMetaData: book.bookMetaData,
            userSettings: book.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: ["2025-01-04": ReadingRecord(targetPages: 80, pagesRead: 80)],
                lastReadDate: makeDate("2025-01-04"),
                lastReadPage: 80
            ),
            completionStatus: book.completionStatus
        )
        let repo = ArrivingChangeRepo(base: device.repo) {
            _ = try? device.localRepo.applyBackup(saving: [newer], deleting: [])
        }

        try await makeReadingLibraryUseCase(
            repo: repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-05"))
        ).rescheduleOnAppOpen(bookId: book.id)
        await repo.arrival?.value

        #expect(try device.book(book.id)?.readingProgress.lastReadPage == 80)
    }

    @MainActor
    @Test("기록 화면을 연 뒤 다른 기기의 진도나 완독을 받았으면 화면의 값을 저장하지 않는다")
    func recordReading_changedSinceShown_keepsNewerState() async throws {
        let device = try BackupTestDevice(server: FakeBackupServer())
        let progressed = createTestBook()
        let reread = createTestBook()
        let completed = createTestBook()
        for book in [progressed, reread, completed] { try await device.repo.addBook(book) }
        let useCase = makeDailyReadingUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: makeDate("2025-01-05"))
        )
        _ = try await useCase.recordReading(bookId: progressed.id, pagesRead: 120)
        // 마지막 쪽은 그대로지만 오늘 기록이 생긴 책
        var records = reread.readingProgress.dailyReadingRecords
        records["2025-01-05"] = ReadingRecord(targetPages: 10, pagesRead: reread.readingProgress.lastReadPage + 5)
        try await device.repo.updateBook(FGUserBook(
            id: reread.id,
            bookMetaData: reread.bookMetaData,
            userSettings: reread.userSettings,
            readingProgress: FGReadingProgress(
                dailyReadingRecords: records,
                lastReadDate: makeDate("2025-01-05"),
                lastReadPage: reread.readingProgress.lastReadPage
            ),
            completionStatus: reread.completionStatus
        ))
        try await device.editReview(completed.id, "다른 기기에서 쓴 소감")

        for book in [progressed, reread, completed] {
            let result = try await useCase.recordReading(bookId: book.id, pagesRead: 80, shownBook: book)
            guard case .changedSinceShown = result else {
                Issue.record("Expected .changedSinceShown, got \(result)")
                continue
            }
        }

        #expect(try device.book(progressed.id)?.readingProgress.lastReadPage == 120)
        #expect(try device.book(reread.id)?.readingProgress.lastReadPage == reread.readingProgress.lastReadPage)
        #expect(try device.book(completed.id)?.readingProgress.lastReadPage == completed.readingProgress.lastReadPage)
    }

    @MainActor
    @Test("소감 없이 완독 처리해도 다른 기기에서 받은 소감은 남는다")
    func completeBook_emptyReview_keepsExistingReview() async throws {
        let device = try BackupTestDevice(server: FakeBackupServer())
        let book = createTestBook()
        try await device.repo.addBook(book)
        try await device.editReview(book.id, "다른 기기에서 쓴 소감")

        try await makeBookCompletionUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy()
        ).completeBook(id: book.id, review: "")

        #expect(try device.book(book.id)?.completionStatus.reviewAfterCompletion == "다른 기기에서 쓴 소감")
    }

    @MainActor
    @Test("목표일이 지난 책의 안내를 닫을 때, 그 사이 다른 기기에서 완독했거나 기간을 늘렸으면 바꾸지 않는다")
    func endOverdueBook_keepsNewerState() async throws {
        let device = try BackupTestDevice(server: FakeBackupServer())
        let overdue = createTestBook()
        let extended = createTestBook()
        let completed = createTestBook()
        for book in [overdue, extended, completed] { try await device.repo.addBook(book) }
        let today = overdue.userSettings.targetEndDate.addDays(1)
        try await device.repo.updateCompletionStatus(
            bookId: completed.id,
            status: FGCompletionStatus(isCompleted: true, reviewAfterCompletion: "다른 기기에서 쓴 소감")
        )
        try await device.repo.updateSettings(
            bookId: extended.id,
            settings: FGUserSetting(
                startPage: extended.userSettings.startPage,
                targetEndPage: extended.userSettings.targetEndPage,
                startDate: extended.userSettings.startDate,
                targetEndDate: today,
                excludedReadingDays: []
            )
        )
        let completion = makeBookCompletionUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: today)
        )

        for book in [overdue, extended, completed] { try await completion.endOverdueBook(id: book.id) }

        #expect(try device.book(overdue.id)?.completionStatus.isCompleted == true)
        #expect(try device.book(extended.id)?.completionStatus.isCompleted == false)
        #expect(try device.book(completed.id)?.completionStatus.reviewAfterCompletion == "다른 기기에서 쓴 소감")
        #expect(try device.book(completed.id)?.userSettings.targetEndDateKey == completed.userSettings.targetEndDateKey)
    }

    @MainActor
    @Test("마지막 쪽을 저장한 뒤 읽을 쪽이 남은 새 계획을 받았으면 완독으로 바꾸지 않는다", arguments: [true, false])
    func completeFinishedBook_keepsExtendedPlan(receivesNewPlan: Bool) async throws {
        let device = try BackupTestDevice(server: FakeBackupServer())
        let book = createTestBook()
        let targetEndPage = book.userSettings.targetEndPage
        try await device.repo.addBook(book)
        let today = book.userSettings.startDate
        _ = try await makeDailyReadingUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: today)
        ).recordReading(bookId: book.id, pagesRead: targetEndPage)
        let recorded = try #require(try device.book(book.id))
        if receivesNewPlan {
            let newPlan = FGUserBook(
                id: book.id,
                bookMetaData: book.bookMetaData,
                userSettings: FGUserSetting(
                    startPage: book.userSettings.startPage,
                    targetEndPage: targetEndPage + 100,
                    startDate: book.userSettings.startDate,
                    targetEndDate: book.userSettings.targetEndDate,
                    excludedReadingDays: []
                ),
                readingProgress: recorded.readingProgress,
                completionStatus: recorded.completionStatus
            )
            _ = try device.localRepo.applyBackup(saving: [newPlan], deleting: [])
        }
        let completion = makeBookCompletionUseCase(
            repo: device.repo,
            notificationScheduler: NotificationSchedulerSpy(),
            todayProvider: ReadingDateProviderStub(todayValue: today)
        )

        let isCompleted = try await completion.completeFinishedBook(id: book.id)

        let stored = try #require(try device.book(book.id))
        #expect(isCompleted == !receivesNewPlan)
        #expect(stored.completionStatus.isCompleted == !receivesNewPlan)
        #expect(stored.userSettings.targetEndDateKey == (receivesNewPlan ? book.userSettings.targetEndDateKey : today.readingDateKey))
    }

    @MainActor
    @Test("iCloud에서 책을 되찾으면 알림을 다시 맞추고, 읽는 책이 없으면 지운다")
    func restore_refreshesNotifications() async throws {
        let scheduler = NotificationSchedulerSpy()
        let device = try BackupTestDevice(server: FakeBackupServer())
        let useCase = RefreshNotificationsAfterRestoreUseCase(repo: device.repo, notificationScheduler: scheduler)

        await useCase.execute()
        #expect(await scheduler.clearCount() == 1)

        let book = createTestBook()
        _ = try device.localRepo.applyBackup(saving: [book], deleting: [])
        await useCase.execute()
        #expect(await scheduler.lastSetupBook()?.id == book.id)
    }

    @MainActor
    private func expectBackedUp(_ id: UUID, device: BackupTestDevice) async throws {
        await device.sync()
        let book = try #require(try device.book(id))
        #expect(try device.server.payload(of: id) == BookBackupPayload(book: book))
        #expect(device.entry(id)?.needsUpload == false)
    }
}

/// 책을 읽어 간 직후 iCloud 변경이 도착하는 저장소
@MainActor
private final class ArrivingChangeRepo: BookRepo {
    private let base: any BookRepo
    private let applyChange: @MainActor () -> Void
    private(set) var arrival: Task<Void, Never>?

    init(base: any BookRepo, applyChange: @escaping @MainActor () -> Void) {
        self.base = base
        self.applyChange = applyChange
    }

    func fetchBook(by id: UUID) async throws -> FGUserBook {
        let book = try await base.fetchBook(by: id)
        arrival = Task { applyChange() }
        return book
    }

    func addBook(_ book: FGUserBook) async throws { try await base.addBook(book) }
    func updateBook(_ book: FGUserBook) async throws { try await base.updateBook(book) }
    func updateBook(_ book: FGUserBook, ifUnchangedFrom original: FGUserBook) async throws {
        try await base.updateBook(book, ifUnchangedFrom: original)
    }
    func deleteBook(by id: UUID) async throws { try await base.deleteBook(by: id) }
    func getCompletedBooks() async throws -> [FGUserBook] { try await base.getCompletedBooks() }
    func getReadingBooks() async throws -> [FGUserBook] { try await base.getReadingBooks() }
    func updateSettings(bookId: UUID, settings: FGUserSetting) async throws {
        try await base.updateSettings(bookId: bookId, settings: settings)
    }
    func updateCompletionStatus(bookId: UUID, status: FGCompletionStatus) async throws {
        try await base.updateCompletionStatus(bookId: bookId, status: status)
    }
}
