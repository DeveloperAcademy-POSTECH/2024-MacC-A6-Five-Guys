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
