//
//  BookBackupPayload.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import CryptoKit
import Foundation

/// iCloud에 올리는 책 한 권의 내용. CloudKit에는 이 값을 JSON 한 덩어리로 넣는다.
///
/// 이미 올라간 백업을 계속 읽어야 하므로 필드 이름과 뜻을 바꾸지 않는다. 필드를 더할 때는 optional로 더하고,
/// 예전 앱이 읽으면 안 되는 변경이면 `currentVersion`을 올린다.
struct BookBackupPayload: Codable, Equatable {
    static let currentVersion = 1
    /// 필드를 더하거나 빼서 같은 책의 지문이 달라지면 올린다. 앱 업데이트를 사용자의 수정으로 보지 않기 위한 값이다.
    static let fingerprintVersion = 1

    struct Record: Codable, Equatable {
        let targetPages: Int
        let pagesRead: Int
        let timeZoneID: String
    }

    struct BookInfo: Codable, Equatable {
        let title: String
        let author: String
        let coverImageURL: String?
        let totalPages: Int
    }

    enum PayloadError: Error {
        case invalidDateKey
    }

    let isbn13: String?
    let startPage: Int
    let targetEndPage: Int
    let startDateKey: String
    let targetEndDateKey: String
    let excludedReadingDayKeys: [String]
    let dailyReadingRecords: [String: Record]
    let lastReadDate: Date?
    let lastReadPage: Int
    let isCompleted: Bool
    let review: String
    /// 없어도 복원할 수 있다. 도서 정보의 출처가 저장을 허용하지 않으면 이 값만 뺀다.
    let bookInfo: BookInfo?

    init(book: FGUserBook) {
        isbn13 = book.bookMetaData.isbn13
        startPage = book.userSettings.startPage
        targetEndPage = book.userSettings.targetEndPage
        startDateKey = book.userSettings.startDateKey.rawValue
        targetEndDateKey = book.userSettings.targetEndDateKey.rawValue
        excludedReadingDayKeys = book.userSettings.excludedReadingDayKeys.map(\.rawValue).sorted()
        dailyReadingRecords = book.readingProgress.dailyReadingRecords.mapValues {
            Record(targetPages: $0.targetPages, pagesRead: $0.pagesRead, timeZoneID: $0.timeZoneID)
        }
        lastReadDate = book.readingProgress.lastReadDate
        lastReadPage = book.readingProgress.lastReadPage
        isCompleted = book.completionStatus.isCompleted
        review = book.completionStatus.reviewAfterCompletion
        bookInfo = BookInfo(
            title: book.bookMetaData.title,
            author: book.bookMetaData.author,
            coverImageURL: book.bookMetaData.coverImageURL,
            totalPages: book.bookMetaData.totalPages
        )
    }

    /// - Parameter existing: 기기에 이미 있는 같은 책. 도서 정보는 기기의 값을 유지한다.
    func makeBook(id: UUID, existing: FGUserBook?) throws -> FGUserBook {
        guard let startKey = ReadingDateKey(parsing: startDateKey),
              let endKey = ReadingDateKey(parsing: targetEndDateKey) else {
            throw PayloadError.invalidDateKey
        }

        return FGUserBook(
            id: id,
            bookMetaData: existing?.bookMetaData ?? FGBookMetaData(
                title: bookInfo?.title ?? "",
                author: bookInfo?.author ?? "",
                coverImageURL: bookInfo?.coverImageURL,
                isbn13: isbn13,
                totalPages: bookInfo?.totalPages ?? targetEndPage
            ),
            userSettings: FGUserSetting(
                startPage: startPage,
                targetEndPage: targetEndPage,
                startDateKey: startKey,
                targetEndDateKey: endKey,
                excludedReadingDayKeys: excludedReadingDayKeys.compactMap { ReadingDateKey(parsing: $0) }
            ),
            readingProgress: FGReadingProgress(
                dailyReadingRecords: dailyReadingRecords.mapValues {
                    ReadingRecord(targetPages: $0.targetPages, pagesRead: $0.pagesRead, timeZoneID: $0.timeZoneID)
                },
                lastReadDate: lastReadDate,
                lastReadPage: lastReadPage
            ),
            completionStatus: FGCompletionStatus(isCompleted: isCompleted, reviewAfterCompletion: review)
        )
    }
}

/// 책 내용이 바뀌었는지 비교하는 값
struct BookBackupFingerprint: Codable, Equatable {
    /// 백업하는 내용 전체
    let content: String
    /// 그중 사용자가 정한 내용. 앱이 남은 날에 다시 나눈 목표 쪽수는 넣지 않는다.
    let userContent: String

    init(book: FGUserBook) throws {
        let payload = BookBackupPayload(book: book)
        content = try Self.hash(payload)
        userContent = try Self.hash(UserContent(payload: payload))
    }

    private struct UserContent: Encodable {
        let startPage: Int
        let targetEndPage: Int
        let startDateKey: String
        let targetEndDateKey: String
        let excludedReadingDayKeys: [String]
        let readPages: [String: Int]
        let lastReadDate: Date?
        let lastReadPage: Int
        let isCompleted: Bool
        let review: String

        init(payload: BookBackupPayload) {
            startPage = payload.startPage
            targetEndPage = payload.targetEndPage
            startDateKey = payload.startDateKey
            targetEndDateKey = payload.targetEndDateKey
            excludedReadingDayKeys = payload.excludedReadingDayKeys
            readPages = payload.dailyReadingRecords.compactMapValues { $0.pagesRead > 0 ? $0.pagesRead : nil }
            lastReadDate = payload.lastReadDate
            lastReadPage = payload.lastReadPage
            isCompleted = payload.isCompleted
            review = payload.review
        }
    }

    private static func hash(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: try encoder.encode(value)).map { String(format: "%02x", $0) }.joined()
    }
}
