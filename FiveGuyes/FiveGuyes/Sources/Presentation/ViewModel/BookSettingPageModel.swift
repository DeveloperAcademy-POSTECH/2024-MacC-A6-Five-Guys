//
//  BookSettingPageModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 3/9/25.
//

import SwiftUI

@Observable
final class BookSettingPageModel {
    private let minimumPage = 1
    private let maximumPage = 5
    private(set) var currentPage = 1

    /// 다음 페이지로 이동
    func nextPage() {
        withAnimation(.easeOut) {
            currentPage = min(maximumPage, currentPage + 1)
        }
    }

    /// `page`를 보고 있을 때만 다음 페이지로 이동
    /// 화면이 바뀌는 동안 같은 버튼이 한 번 더 눌려도 다음 단계를 건너뛰지 않습니다.
    func nextPage(from page: BookSettingsPage) {
        guard currentPage == page.rawValue else { return }
        nextPage()
    }

    /// 이전 페이지로 이동
    func previousPage() {
        withAnimation(.easeOut) {
            currentPage = max(minimumPage, currentPage - 1)
        }
    }
}
