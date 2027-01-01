//
//  BookChangeTracking.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Foundation

/// 사용자가 이 기기에서 바꾼 책을 백업에 알린다. iCloud에서 받아 저장한 책은 알리지 않는다.
@MainActor
protocol BookChangeTracking: Sendable {
    func bookWasAdded(_ book: FGUserBook)
    func bookWasUpdated(_ book: FGUserBook)
    /// 지우다가 앱이 꺼져도 지운 책이 iCloud에서 되살아나지 않도록, 기기에서 지우기 전에 부른다.
    func bookWillBeDeleted(id: UUID)
    func bookDeletionFailed(id: UUID)
}
