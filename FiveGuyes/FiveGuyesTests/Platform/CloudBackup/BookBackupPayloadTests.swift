//
//  BookBackupPayloadTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Foundation
import Testing

@Suite("백업 내용 형식")
struct BookBackupPayloadTests {
    @Test("책을 JSON으로 바꿨다가 되돌려도 모든 기록이 그대로다")
    func roundTrip_keepsEverything() throws {
        let book = CloudBackupFixture.book(review: "소감")

        let restored = try decode(try encode(book)).makeBook(id: book.id, existing: nil)

        #expect(restored.bookMetaData == book.bookMetaData)
        #expect(restored.readingProgress == book.readingProgress)
        #expect(restored.completionStatus == book.completionStatus)
        #expect(restored.userSettings.startPage == 5)
        #expect(restored.userSettings.targetEndPage == 300)
        #expect(restored.userSettings.startDateKey == book.userSettings.startDateKey)
        #expect(restored.userSettings.targetEndDateKey == book.userSettings.targetEndDateKey)
        #expect(Set(restored.userSettings.excludedReadingDayKeys) == Set(book.userSettings.excludedReadingDayKeys))
    }

    @Test("도서 정보가 없는 백업도 읽는 기록을 되찾는다")
    func missingBookInfo_restoresRecords() throws {
        let book = CloudBackupFixture.book()
        let payload = try decode(try removing("bookInfo", from: encode(book)))

        let restored = try payload.makeBook(id: book.id, existing: nil)
        let merged = try payload.makeBook(id: book.id, existing: book)

        #expect(restored.readingProgress == book.readingProgress)
        #expect(restored.bookMetaData.isbn13 == "9781234567890")
        #expect(restored.bookMetaData.totalPages == 300)
        #expect(merged.bookMetaData == book.bookMetaData)
    }

    @Test("모르는 필드는 무시한다")
    func unknownField_isIgnored() throws {
        let book = CloudBackupFixture.book()
        var object = try #require(JSONSerialization.jsonObject(with: encode(book)) as? [String: Any])
        object["futureField"] = ["a": 1]

        let payload = try decode(JSONSerialization.data(withJSONObject: object))

        #expect(payload == BookBackupPayload(book: book))
    }

    @Test("쉬는 날의 순서만 다르면 같은 내용이다")
    func fingerprint_ignoresExcludedDayOrder() throws {
        let book = CloudBackupFixture.book()
        let reordered = FGUserBook(
            id: book.id,
            bookMetaData: book.bookMetaData,
            userSettings: FGUserSetting(
                startPage: 5,
                targetEndPage: 300,
                startDateKey: book.userSettings.startDateKey,
                targetEndDateKey: book.userSettings.targetEndDateKey,
                excludedReadingDayKeys: book.userSettings.excludedReadingDayKeys.reversed()
            ),
            readingProgress: book.readingProgress,
            completionStatus: book.completionStatus
        )

        #expect(try BookBackupFingerprint(book: book) == BookBackupFingerprint(book: reordered))
    }

    @Test("앱이 목표만 다시 나누면 사용자가 고친 내용은 그대로다")
    func fingerprint_separatesRedistribution() throws {
        let book = CloudBackupFixture.book()
        let before = try BookBackupFingerprint(book: book)
        let after = try BookBackupFingerprint(book: CloudBackupFixture.redistributed(book, targetPages: 99))

        #expect(before.content != after.content)
        #expect(before.userContent == after.userContent)
    }

    private func encode(_ book: FGUserBook) throws -> Data {
        try JSONEncoder().encode(BookBackupPayload(book: book))
    }

    private func decode(_ data: Data) throws -> BookBackupPayload {
        try JSONDecoder().decode(BookBackupPayload.self, from: data)
    }

    private func removing(_ key: String, from data: Data) throws -> Data {
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object[key] = nil
        return try JSONSerialization.data(withJSONObject: object)
    }
}
