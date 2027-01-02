//
//  MainHomeViewModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 2/13/26.
//

import Foundation
import Observation

@MainActor
@Observable
final class MainHomeViewModel {
    private(set) var readingBooks: [FGUserBook] = []
    private(set) var completedBooks: [FGUserBook] = []
    private(set) var isRestoringFromCloud = false

    /// 읽는 책 중 마지막으로 다룬 책. 홈이 처음 보여 주고 독서 알림을 보내는 책이다.
    var currentBook: FGUserBook? {
        readingBooks.first { $0.id == currentBookID } ?? readingBooks.first
    }

    /// iCloud에서 받은 변경이 아직 홈에 보이지 않으면 그 변경의 번호, 아니면 nil.
    var pendingLibraryRevision: Int? {
        latestLibraryRevision == loadedLibraryRevision ? nil : latestLibraryRevision
    }

    private var currentBookID: UUID?
    private var latestLibraryRevision = 0
    private var loadedLibraryRevision = 0

    private let readingLibraryUseCase: any ReadingLibraryUsing
    private let homeNotificationUseCase: any HomeNotificationUsing
    private let cloudBackupUseCase: any CloudBackupUsing

    /// 앱이 백그라운드에 다녀왔는지. 그 사이 날짜가 바뀌었을 수 있어 돌아오면 홈을 다시 읽는다.
    @ObservationIgnored private var hasEnteredBackground = false

    init(
        readingLibraryUseCase: any ReadingLibraryUsing,
        homeNotificationUseCase: any HomeNotificationUsing,
        cloudBackupUseCase: any CloudBackupUsing
    ) {
        self.readingLibraryUseCase = readingLibraryUseCase
        self.homeNotificationUseCase = homeNotificationUseCase
        self.cloudBackupUseCase = cloudBackupUseCase
    }

    func observeCloudBackup() async {
        for await status in cloudBackupUseCase.statusUpdates() {
            isRestoringFromCloud = status.isRestoring
            latestLibraryRevision = status.libraryRevision
        }
    }

    /// 다른 화면이 열리지 않도록 목표일이 지난 책은 돌려주지 않는다. 그 안내는 다음에 홈이 나타날 때 뜬다.
    func refreshAfterCloudChange() async {
        // 반영했다고 적으면 홈이 이 작업을 취소하므로, 다시 나눈 분량까지 읽은 뒤에 적는다.
        await loadBooks(marksRevisionLoaded: false)
        _ = await rescheduleOnAppOpen()
        if readingBooks.isEmpty { await loadBooks() }
    }

    func loadBooks() async {
        await loadBooks(marksRevisionLoaded: true)
    }

    private func loadBooks(marksRevisionLoaded: Bool) async {
        // 읽는 동안 새 변경이 오면 다시 읽도록, 읽기 전의 번호를 적는다.
        let libraryRevision = cloudBackupUseCase.status.libraryRevision
        do {
            let bookLists = try await readingLibraryUseCase.fetchLibrarySnapshot()
            // 취소된 조회가 늦게 끝나면 새로 읽은 목록을 덮어쓰므로 버린다.
            guard !Task.isCancelled else { return }

            if marksRevisionLoaded { self.loadedLibraryRevision = libraryRevision }
            self.readingBooks = bookLists.readingBooks
            self.completedBooks = bookLists.completedBooks
            self.currentBookID = bookLists.currentBookID
        } catch {
            print("홈 목록 조회 중 오류 발생: \(error.localizedDescription)")
        }
    }

    func deleteBook(id: UUID) async -> Bool {
        do {
            try await readingLibraryUseCase.deleteBook(id: id)
            await loadBooks()
            return true
        } catch {
            print("데이터 삭제 중 오류 발생: \(error.localizedDescription)")
            return false
        }
    }

    func today() -> Date {
        readingLibraryUseCase.today()
    }

    func rescheduleOnAppOpen() async -> [FGUserBook] {
        guard !readingBooks.isEmpty else { return [] }

        let currentBooks = readingBooks
        var overdueBooks: [FGUserBook] = []

        for book in currentBooks {
            do {
                try await readingLibraryUseCase.rescheduleOnAppOpen(bookId: book.id)
            } catch ScheduleCalculationError.targetDatePassed {
                overdueBooks.append(book)
            } catch {
                print("페이지 재분배 중 오류 발생: \(error.localizedDescription)")
            }
        }

        await loadBooks()
        return overdueBooks
    }

    func noteAppEnteredBackground() {
        hasEnteredBackground = true
    }

    /// 백그라운드에서 돌아왔을 때 홈의 책과 오늘 분량을 다시 맞춘다. 알림은 호출한 쪽에서 이어서 맞춘다.
    ///
    /// - Parameter isHomeVisible: 홈이 화면에 보이는지. 다른 화면이 위에 있으면 홈으로 돌아올 때 다시 읽으므로 건너뛴다.
    /// - Returns: 다시 읽었으면 목표일이 지난 책 목록, 건너뛰었으면 `nil`.
    func refreshAfterReturningToForeground(isHomeVisible: Bool) async -> [FGUserBook]? {
        guard hasEnteredBackground else { return nil }
        hasEnteredBackground = false
        guard isHomeVisible else { return nil }

        await loadBooks()
        return await rescheduleOnAppOpen()
    }

    func setupNotificationsForCurrentBook() async {
        guard let currentBook else { return }

        await homeNotificationUseCase.setupNotifications(for: currentBook)
    }
}
