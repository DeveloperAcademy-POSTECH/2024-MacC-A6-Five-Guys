//
//  MainHomeViewModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2/14/26.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("MainHomeViewModel 테스트")
@MainActor
struct MainHomeViewModelTests {
    @Test("MainHomeViewModel: 현재 읽는 책 기준으로 알림 재설정")
    func mainHome_setupNotificationsForCurrentBook() async {
        let firstBook = makeBook()
        let secondBook = makeBook()
        let notificationService = NotificationManagerStub()
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(
            readingBooks: [firstBook, secondBook],
            completedBooks: []
        )
        let homeNotificationUseCase = HomeNotificationUseCaseStub(
            notificationService: notificationService
        )
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: homeNotificationUseCase,
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )

        await viewModel.loadBooks()
        await viewModel.setupNotificationsForCurrentBook()

        #expect(homeNotificationUseCase.setupNotificationsCallCount == 1)
        #expect(homeNotificationUseCase.setupNotificationsBookIDs == [firstBook.id])
        #expect(notificationService.setupAllNotificationsCallCount == 1)
        #expect(notificationService.setupAllNotificationsBookIDs == [firstBook.id])
    }

    @Test("MainHomeViewModel: 읽는 책이 없으면 알림 재설정 생략")
    func mainHome_setupNotificationsWithoutReadingBook() async {
        let notificationService = NotificationManagerStub()
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(
            readingBooks: [],
            completedBooks: []
        )
        let homeNotificationUseCase = HomeNotificationUseCaseStub(
            notificationService: notificationService
        )
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: homeNotificationUseCase,
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )

        await viewModel.loadBooks()
        await viewModel.setupNotificationsForCurrentBook()

        #expect(homeNotificationUseCase.setupNotificationsCallCount == 0)
        #expect(notificationService.setupAllNotificationsCallCount == 0)
    }

    @Test("MainHomeViewModel: 목표일 초과 책을 재스케줄 결과로 반환")
    func mainHome_reschedule_returnsOverdueBooks() async {
        let overdueBook = makeBook()
        let today = makeDate("2025-01-15")
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(
            readingBooks: [overdueBook],
            completedBooks: []
        )
        let homeNotificationUseCase = HomeNotificationUseCaseStub()
        readingLibraryUseCase.todayValue = today
        readingLibraryUseCase.rescheduleOnAppOpenError = ScheduleCalculationError.targetDatePassed
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: homeNotificationUseCase,
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )

        await viewModel.loadBooks()
        let overdueBooks = await viewModel.rescheduleOnAppOpen()

        #expect(overdueBooks.count == 1)
        #expect(overdueBooks.first?.id == overdueBook.id)
        #expect(readingLibraryUseCase.rescheduleOnAppOpenCallCount == 1)
        #expect(viewModel.today() == today)
    }

    @Test("MainHomeViewModel: 취소된 조회 결과는 목록에 반영하지 않는다")
    func mainHome_loadBooks_cancelled_keepsCurrentList() async {
        let currentBook = makeBook()
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(readingBooks: [currentBook], completedBooks: [])
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: HomeNotificationUseCaseStub(),
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )
        await viewModel.loadBooks()

        readingLibraryUseCase.fetchReadingBooksResult = [makeBook()]
        let task = Task { await viewModel.loadBooks() }
        task.cancel()
        await task.value

        #expect(viewModel.readingBooks.map(\.id) == [currentBook.id])
        #expect(readingLibraryUseCase.fetchLibrarySnapshotCallCount == 2)
    }

    @Test("MainHomeViewModel: 백그라운드에서 돌아오면 책과 오늘 분량을 다시 맞춘다")
    func mainHome_d2_refreshAfterReturningToForeground_reloads() async {
        let book = makeBook()
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(readingBooks: [book], completedBooks: [])
        let homeNotificationUseCase = HomeNotificationUseCaseStub()
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: homeNotificationUseCase,
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )
        await viewModel.loadBooks()

        // 백그라운드에 있는 동안 날짜가 바뀌어 저장된 일정이 달라진 상황
        let nextDayBook = makeBook()
        readingLibraryUseCase.fetchReadingBooksResult = [nextDayBook]
        viewModel.noteAppEnteredBackground()
        let overdueBooks = await viewModel.refreshAfterReturningToForeground(isHomeVisible: true)

        #expect(overdueBooks?.isEmpty == true)
        #expect(viewModel.readingBooks.map(\.id) == [nextDayBook.id])
        #expect(readingLibraryUseCase.rescheduledBookIDs == [nextDayBook.id])
    }

    @Test("MainHomeViewModel: 백그라운드에서 돌아왔을 때 목표일이 지난 책을 돌려준다")
    func mainHome_refreshAfterReturningToForeground_returnsOverdueBooks() async {
        let overdueBook = makeBook()
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(readingBooks: [overdueBook], completedBooks: [])
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: HomeNotificationUseCaseStub(),
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )
        await viewModel.loadBooks()

        readingLibraryUseCase.rescheduleOnAppOpenError = ScheduleCalculationError.targetDatePassed
        viewModel.noteAppEnteredBackground()
        let overdueBooks = await viewModel.refreshAfterReturningToForeground(isHomeVisible: true)

        #expect(overdueBooks?.map(\.id) == [overdueBook.id])
    }

    @Test("MainHomeViewModel: 백그라운드에 다녀오지 않았으면 다시 읽지 않는다")
    func mainHome_refreshAfterReturningToForeground_skipsWithoutBackground() async {
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(readingBooks: [makeBook()], completedBooks: [])
        let homeNotificationUseCase = HomeNotificationUseCaseStub()
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: homeNotificationUseCase,
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )
        await viewModel.loadBooks()

        // 처음 켤 때와 알림 센터를 내렸다 올릴 때는 active만 온다.
        let overdueBooks = await viewModel.refreshAfterReturningToForeground(isHomeVisible: true)

        #expect(overdueBooks == nil)
        #expect(readingLibraryUseCase.fetchLibrarySnapshotCallCount == 1)
        #expect(readingLibraryUseCase.rescheduleOnAppOpenCallCount == 0)
        #expect(homeNotificationUseCase.setupNotificationsCallCount == 0)
    }

    @Test("MainHomeViewModel: 홈이 보이지 않으면 건너뛰고, 다음 복귀에서 다시 시도하지 않는다")
    func mainHome_refreshAfterReturningToForeground_skipsWhenHomeHidden() async {
        let readingLibraryUseCase = ReadingLibraryUseCaseStub(readingBooks: [makeBook()], completedBooks: [])
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: readingLibraryUseCase,
            homeNotificationUseCase: HomeNotificationUseCaseStub(),
            cloudBackupUseCase: CloudBackupUseCaseStub()
        )
        await viewModel.loadBooks()

        viewModel.noteAppEnteredBackground()
        let hidden = await viewModel.refreshAfterReturningToForeground(isHomeVisible: false)
        let visibleWithoutBackground = await viewModel.refreshAfterReturningToForeground(isHomeVisible: true)

        #expect(hidden == nil)
        #expect(visibleWithoutBackground == nil)
        #expect(readingLibraryUseCase.rescheduleOnAppOpenCallCount == 0)
    }

    @Test("iCloud에서 받은 변경은 홈이 다시 읽을 때까지 남아 있다")
    func cloudChange_isPendingUntilLoaded() async {
        let library = ReadingLibraryUseCaseStub(readingBooks: [])
        let cloudBackup = CloudBackupUseCaseStub()
        let viewModel = MainHomeViewModel(
            readingLibraryUseCase: library,
            homeNotificationUseCase: HomeNotificationUseCaseStub(),
            cloudBackupUseCase: cloudBackup
        )
        await viewModel.loadBooks()
        #expect(viewModel.pendingLibraryRevision == nil)

        library.fetchReadingBooksResult = [.dummy]
        cloudBackup.status.isRestoring = true
        cloudBackup.status.libraryRevision = 1
        await viewModel.observeCloudBackup()
        #expect(viewModel.isRestoringFromCloud)
        #expect(viewModel.pendingLibraryRevision == 1)
        #expect(viewModel.readingBooks.isEmpty)

        // 홈은 이 값이 nil이 되면 새로고침을 취소한다. 다시 나눈 결과를 읽기 전에 nil이 되면 그 결과를 잃는다.
        var revisionWhileRescheduling: Int?
        library.onReschedule = { revisionWhileRescheduling = viewModel.pendingLibraryRevision }
        await viewModel.refreshAfterCloudChange()
        #expect(revisionWhileRescheduling == 1)
        #expect(viewModel.pendingLibraryRevision == nil)
        #expect(viewModel.readingBooks.count == 1)
        #expect(library.rescheduleOnAppOpenCallCount == 1)

        library.fetchReadingBooksResult = []
        cloudBackup.status.libraryRevision = 2
        await viewModel.observeCloudBackup()
        await viewModel.refreshAfterCloudChange()
        #expect(viewModel.pendingLibraryRevision == nil)
        #expect(viewModel.readingBooks.isEmpty)
    }
}
