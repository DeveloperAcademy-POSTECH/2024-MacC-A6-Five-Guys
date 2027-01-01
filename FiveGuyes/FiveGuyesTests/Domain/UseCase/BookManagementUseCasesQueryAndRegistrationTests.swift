//
//  BookManagementUseCasesQueryAndRegistrationTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

extension BookManagementUseCasesTests {
    @Test("ReadingLibraryUseCase.fetchLibrarySnapshot로 읽는 중/완독 책 분리 조회")
    func testFetchLibrarySnapshot() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        let readingBook1 = createTestBook(title: "읽는 중1", isCompleted: false)
        let readingBook2 = createTestBook(title: "읽는 중2", isCompleted: false)
        let completedBook = createTestBook(title: "완료됨", isCompleted: true)
        await mockRepo.setBooks([readingBook1, readingBook2, completedBook])

        let snapshot = try await useCase.fetchLibrarySnapshot()

        #expect(snapshot.readingBooks.count == 2)
        #expect(snapshot.completedBooks.count == 1)
        #expect(snapshot.readingBooks.contains(where: { $0.bookMetaData.title == "읽는 중1" }))
        #expect(snapshot.readingBooks.contains(where: { $0.bookMetaData.title == "읽는 중2" }))
        #expect(snapshot.completedBooks.contains(where: { $0.bookMetaData.title == "완료됨" }))
    }

    @Test("fetchLibrarySnapshot은 읽는 책에서 읽은 쪽이 있는 가장 늦은 날을 지낸 날로 기억한다")
    func testFetchSnapshotNotesLatestReadDay() async throws {
        let mockRepo = MockBookRepo()
        let store = LatestReadingDayStoreSpy(latestDayKey: "2025-01-03")
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: NotificationSchedulerSpy(),
            latestDayStore: store
        )
        let book = createTestBook()
        let progress = FGReadingProgress(
            dailyReadingRecords: [
                "2025-01-04": ReadingRecord(targetPages: 40, pagesRead: 40),
                "2025-01-05": ReadingRecord(targetPages: 50, pagesRead: 50),
                // 읽지 않은 날과 날짜로 읽을 수 없는 키는 세지 않는다.
                "2025-01-06": ReadingRecord(targetPages: 60, pagesRead: 0),
                "٢٠٢٥-٠١-٠٧": ReadingRecord(targetPages: 70, pagesRead: 70)
            ],
            lastReadDate: makeDate("2025-01-05"),
            lastReadPage: 50
        )
        await mockRepo.setBooks([
            FGUserBook(
                id: book.id,
                bookMetaData: book.bookMetaData,
                userSettings: book.userSettings,
                readingProgress: progress,
                completionStatus: book.completionStatus
            )
        ])

        _ = try await useCase.fetchLibrarySnapshot()

        #expect(store.latestDayKey() == "2025-01-05")
    }

    @Test("fetchLibrarySnapshot은 기억한 날보다 이른 기록으로 지낸 날을 되돌리지 않는다")
    func testFetchSnapshotKeepsLaterNotedDay() async throws {
        let mockRepo = MockBookRepo()
        let store = LatestReadingDayStoreSpy(latestDayKey: "2025-01-09")
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: NotificationSchedulerSpy(),
            latestDayStore: store
        )
        let book = createTestBook()
        await mockRepo.setBooks([
            FGUserBook(
                id: book.id,
                bookMetaData: book.bookMetaData,
                userSettings: book.userSettings,
                readingProgress: FGReadingProgress(
                    dailyReadingRecords: ["2025-01-04": ReadingRecord(targetPages: 40, pagesRead: 40)],
                    lastReadDate: makeDate("2025-01-04"),
                    lastReadPage: 40
                ),
                completionStatus: book.completionStatus
            )
        ])

        _ = try await useCase.fetchLibrarySnapshot()

        #expect(store.latestDayKey() == "2025-01-09")
    }

    @Test("책이 없을 때 ReadingLibraryUseCase.fetchLibrarySnapshot은 빈 결과를 반환")
    func testFetchEmptySnapshot() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        await mockRepo.setBooks([])
        let snapshot = try await useCase.fetchLibrarySnapshot()

        #expect(snapshot.readingBooks.isEmpty)
        #expect(snapshot.completedBooks.isEmpty)
    }

    @Test("BookRegistrationUseCase.registerBook로 책 등록 시 Repo 저장 및 알림 설정")
    func testRegisterBook() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeBookRegistrationUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        let input = RegisterBookInput(
            bookMetaData: FGBookMetaData(
                title: "테스트 책",
                author: "테스트 작가",
                coverImageURL: "https://example.com/cover.jpg",
                isbn13: "9781234567890",
                totalPages: 300
            ),
            userSettings: FGUserSetting(
                startPage: 1,
                targetEndPage: 300,
                startDate: makeDate("2025-01-01"),
                targetEndDate: makeDate("2025-01-31"),
                excludedReadingDays: []
            )
        )

        let registeredBook = try await useCase.registerBook(input)

        let booksInRepo = await mockRepo.books
        let setupCount = await schedulerSpy.setupCount()
        let lastSetupBook = await schedulerSpy.lastSetupBook()

        #expect(booksInRepo.count == 1)
        #expect(booksInRepo.first?.id == registeredBook.id)
        #expect(booksInRepo.first?.bookMetaData.title == "테스트 책")
        #expect(setupCount == 1)
        #expect(lastSetupBook?.id == registeredBook.id)
    }

    @Test("BookRegistrationUseCase.registerBook로 책 등록 시 초기 스케줄이 계산됨")
    func testRegisterBookWithScheduleCalculation() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let timeZoneProvider = ReadingTimeZoneProviderStub(timeZoneID: "America/Los_Angeles")
        let useCase = makeBookRegistrationUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            timeZoneProvider: timeZoneProvider
        )

        let input = RegisterBookInput(
            bookMetaData: FGBookMetaData(
                title: "스케줄 테스트",
                author: "작가",
                coverImageURL: nil,
                isbn13: nil,
                totalPages: 300
            ),
            userSettings: FGUserSetting(
                startPage: 1,
                targetEndPage: 300,
                startDate: makeDate("2025-01-01"),
                targetEndDate: makeDate("2025-01-10"),
                excludedReadingDays: []
            )
        )

        let registeredBook = try await useCase.registerBook(input)

        #expect(!registeredBook.readingProgress.dailyReadingRecords.isEmpty)
        let firstDateKey = makeDate("2025-01-01").readingDateKey.rawValue
        let firstRecord = registeredBook.readingProgress.dailyReadingRecords[firstDateKey]
        #expect(firstRecord != nil)
        #expect((firstRecord?.targetPages ?? 0) > 0)
        #expect(firstRecord?.timeZoneID == "America/Los_Angeles")
    }

    @Test("ReadingLibraryUseCase.deleteBook으로 책 삭제 시 Repo에서 제거")
    func testDeleteBook() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        let testBook = createTestBook(title: "삭제할 책", isCompleted: false)
        await mockRepo.setBooks([testBook])

        var booksInRepo = await mockRepo.books
        #expect(booksInRepo.count == 1)

        try await useCase.deleteBook(id: testBook.id)

        booksInRepo = await mockRepo.books
        let clearCount = await schedulerSpy.clearCount()

        #expect(booksInRepo.isEmpty)
        #expect(clearCount == 1)
    }

    @Test("ReadingLibraryUseCase.deleteBook으로 존재하지 않는 책 삭제 시 에러 없이 처리")
    func testDeleteNonexistentBook() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        try await useCase.deleteBook(id: UUID())

        let booksInRepo = await mockRepo.books
        let clearCount = await schedulerSpy.clearCount()

        #expect(booksInRepo.isEmpty)
        #expect(clearCount == 1)
    }

    @Test("ReadingLibraryUseCase.deleteBook으로 삭제 후 남은 읽는 책이 있으면 해당 책 알림을 재설정")
    func testDeleteBookWithRemainingReadingBookResetsNotification() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy
        )

        let firstBook = createTestBook(title: "첫 번째 책", isCompleted: false)
        let secondBook = createTestBook(title: "두 번째 책", isCompleted: false)
        await mockRepo.setBooks([firstBook, secondBook])

        try await useCase.deleteBook(id: firstBook.id)

        let booksInRepo = await mockRepo.books
        let setupCount = await schedulerSpy.setupCount()
        let lastSetupBook = await schedulerSpy.lastSetupBook()
        let clearCount = await schedulerSpy.clearCount()

        #expect(booksInRepo.count == 1)
        #expect(booksInRepo.first?.id == secondBook.id)
        #expect(setupCount == 1)
        #expect(lastSetupBook?.id == secondBook.id)
        #expect(clearCount == 0)
    }

    @Test("ReadingLibraryUseCase.today는 내부 todayProvider 값을 반환")
    func testReadingLibraryToday() {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let todayProvider = ReadingDateProviderStub(todayValue: makeDate("2025-01-10"))
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: todayProvider
        )

        #expect(useCase.today() == makeDate("2025-01-10"))
    }

    @Test("ReadingLibraryUseCase.rescheduleOnAppOpen은 내부 todayProvider를 통해 기준일을 해상한다")
    func testRescheduleOnAppOpenUsesTodayProvider() async throws {
        let mockRepo = MockBookRepo()
        let schedulerSpy = NotificationSchedulerSpy()
        let todayProvider = ReadingDateProviderSpy(todayValue: makeDate("2025-01-10"))
        let useCase = makeReadingLibraryUseCase(
            repo: mockRepo,
            notificationScheduler: schedulerSpy,
            todayProvider: todayProvider
        )

        let testBook = createTestBook(totalPages: 300, isCompleted: false)
        await mockRepo.setBooks([testBook])

        try await useCase.rescheduleOnAppOpen(bookId: testBook.id)

        #expect(todayProvider.callCount == 1)
    }
}
