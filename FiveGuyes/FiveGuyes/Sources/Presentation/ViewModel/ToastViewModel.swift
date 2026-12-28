//
//  ToastViewModel.swift
//  FiveGuyes
//
//  Created by 신혜연 on 11/20/24.
//

import SwiftUI

@MainActor
@Observable
class ToastViewModel {
    var message: String = ""
    var isVisible: Bool = false
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func showToast(message: String, duration: TimeInterval = 2.0) {
        self.message = message
        self.isVisible = true

        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            // 취소된 Task가 새로 띄운 토스트를 숨기지 않게 한다.
            guard !Task.isCancelled else { return }
            self?.hideToast()
        }
    }

    private func hideToast() {
        withAnimation {
            self.isVisible = false
        }
    }
}
