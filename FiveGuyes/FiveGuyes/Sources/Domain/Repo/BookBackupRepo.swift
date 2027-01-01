//
//  BookBackupRepo.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 백업이 기기의 책을 읽고, iCloud에서 받은 변경을 저장하는 통로
@MainActor
protocol BookBackupRepo: Sendable {
    func allBooks() throws -> [FGUserBook]
    func book(id: UUID) throws -> FGUserBook?
    /// 한 번에 저장한다. 실패하면 아무것도 바꾸지 않는다.
    /// - Returns: 저장한 뒤 다시 읽은 `books`
    func applyBackup(saving books: [FGUserBook], deleting ids: [UUID]) throws -> [FGUserBook]
}
