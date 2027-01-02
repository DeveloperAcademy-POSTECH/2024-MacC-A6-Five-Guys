//
//  OrderedBookRepoTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/2/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@MainActor
@Suite("OrderedBookRepo 테스트")
struct OrderedBookRepoTests {
    private let base = MockBookRepo()
    private let store = ReadingBookOrderStoreStub()
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("네 권 중 두 번째 책을 기록해도 순서는 그대로이고 그 책만 현재 책이 된다")
    func recordingKeepsOrderAndMakesBookCurrent() async throws {
        let repo = makeRepo()
        let books = [makeBook(), makeBook(), makeBook(), makeBook()]
        for book in books { try await repo.addBook(book) }
        let order = Array(books.map(\.id).reversed())

        try await repo.updateBook(books[2])

        #expect(try await repo.getReadingBooks().map(\.id) == order)
        #expect(try await repo.currentReadingBook()?.id == order[1])
        // 앱을 새로 연 것과 같다.
        #expect(try await makeRepo().getReadingBooks().map(\.id) == order)
        #expect(try await makeRepo().currentReadingBook()?.id == order[1])
    }

    @Test("저장소가 다른 순서로 돌려주거나 시작일이 바뀌어도 순서를 유지한다")
    func orderSurvivesStorageOrderAndStartDateChanges() async throws {
        let repo = makeRepo()
        let old = makeBook(startDate: day)
        let new = makeBook(startDate: day.addingTimeInterval(86_400))
        base.setBooks([old, new])
        #expect(try await repo.getReadingBooks().map(\.id) == [new.id, old.id])

        base.setBooks([makeBook(id: old.id, startDate: day.addingTimeInterval(864_000)), new])

        #expect(try await repo.getReadingBooks().map(\.id) == [new.id, old.id])
    }

    @Test("이전 버전에서 등록한 책이 있어도 새로 등록한 책이 맨 앞이다")
    func addedBookComesBeforeExistingBooks() async throws {
        let repo = makeRepo()
        let existing = makeBook(startDate: day.addingTimeInterval(864_000))
        base.setBooks([existing])
        let added = makeBook(startDate: day)

        try await repo.addBook(added)

        #expect(try await repo.getReadingBooks().map(\.id) == [added.id, existing.id])
        #expect(try await repo.currentReadingBook()?.id == added.id)
    }

    @Test("iCloud에서 받은 책은 끝에 붙고 현재 책을 바꾸지 않는다")
    func restoredBookIsAppended() async throws {
        let repo = makeRepo()
        let added = makeBook(startDate: day)
        try await repo.addBook(added)
        let restored = makeBook(startDate: day.addingTimeInterval(864_000), lastReadDate: day)
        base.setBooks([restored, added])

        #expect(try await repo.getReadingBooks().map(\.id) == [added.id, restored.id])
        #expect(try await repo.currentReadingBook()?.id == added.id)
    }

    @Test("현재 책은 넘긴 목록 안에서만 고른다")
    func currentBookIsChosenFromGivenBooks() async throws {
        let repo = makeRepo()
        let first = makeBook()
        let second = makeBook()
        try await repo.addBook(first)
        try await repo.addBook(second)

        #expect(repo.currentReadingBook(in: [first])?.id == first.id)
    }

    @Test("앱이 목표를 다시 나눈 저장은 현재 책을 바꾸지 않는다")
    func automaticRescheduleKeepsCurrentBook() async throws {
        let repo = makeRepo()
        let first = makeBook()
        let second = makeBook()
        try await repo.addBook(first)
        try await repo.addBook(second)

        try await repo.updateBook(first, ifUnchangedFrom: first)

        #expect(try await repo.currentReadingBook()?.id == second.id)
    }

    @Test("다룬 책을 모르면 같은 날이라도 마지막으로 기록한 책, 기록이 없으면 앞에 있는 책이 현재 책이다")
    func unknownCurrentBookFallsBackToLastReadDate() async throws {
        let repo = makeRepo()
        let unread = makeBook(startDate: day.addingTimeInterval(864_000))
        let front = makeBook(startDate: day.addingTimeInterval(86_400), lastReadDate: day)
        let back = makeBook(startDate: day, lastReadDate: day.addingTimeInterval(3_600))
        base.setBooks([front, unread, back])
        #expect(try await repo.currentReadingBook()?.id == back.id)

        base.setBooks([unread])
        #expect(try await repo.currentReadingBook()?.id == unread.id)

        base.setBooks([])
        #expect(try await repo.currentReadingBook() == nil)
    }

    @Test("현재 책을 삭제하거나 완독하면 그 전에 다룬 책이 현재 책이 된다")
    func removingCurrentBookFallsBackToPreviousOne() async throws {
        let repo = makeRepo()
        let books = [makeBook(), makeBook(), makeBook()]
        for book in books { try await repo.addBook(book) }
        try await repo.updateBook(books[0])

        try await repo.updateCompletionStatus(
            bookId: books[0].id,
            status: FGCompletionStatus(isCompleted: true, reviewAfterCompletion: "")
        )
        #expect(try await repo.currentReadingBook()?.id == books[2].id)

        try await repo.deleteBook(by: books[2].id)
        #expect(try await repo.currentReadingBook()?.id == books[1].id)
        #expect(try await repo.getReadingBooks().map(\.id) == [books[1].id])
    }

    private func makeRepo() -> OrderedBookRepo {
        OrderedBookRepo(base: base, orderStore: store)
    }

    private func makeBook(id: UUID = UUID(), startDate: Date? = nil, lastReadDate: Date? = nil) -> FGUserBook {
        let startDate = startDate ?? day
        return FGUserBook(
            id: id,
            bookMetaData: FGBookMetaData(title: "책", author: "작가", coverImageURL: nil, isbn13: "9781234567890", totalPages: 300),
            userSettings: FGUserSetting(
                startPage: 1,
                targetEndPage: 300,
                startDate: startDate,
                targetEndDate: startDate.addingTimeInterval(8_640_000),
                excludedReadingDays: []
            ),
            readingProgress: FGReadingProgress(dailyReadingRecords: [:], lastReadDate: lastReadDate, lastReadPage: 0),
            completionStatus: FGCompletionStatus(isCompleted: false, reviewAfterCompletion: "")
        )
    }
}

@MainActor
private final class ReadingBookOrderStoreStub: ReadingBookOrderStoring {
    private var order: [UUID] = []
    private var recent: [UUID] = []

    func displayOrder() -> [UUID] { order }
    func saveDisplayOrder(_ ids: [UUID]) { order = ids }
    func recentBookIDs() -> [UUID] { recent }
    func saveRecentBookIDs(_ ids: [UUID]) { recent = ids }
}
