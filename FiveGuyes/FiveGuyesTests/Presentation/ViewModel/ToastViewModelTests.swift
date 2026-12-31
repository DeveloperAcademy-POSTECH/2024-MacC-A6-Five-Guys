//
//  ToastViewModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 2026-12-29.
//

@testable import FiveGuyes
import Testing

@Suite("ToastViewModel 테스트")
@MainActor
struct ToastViewModelTests {
    @Test("토스트는 지정한 시간이 지나면 사라진다")
    func showToast_hidesAfterDuration() async {
        let viewModel = ToastViewModel()

        viewModel.showToast(message: "안내", duration: 0.05)

        #expect(viewModel.isVisible)
        #expect(viewModel.message == "안내")
        #expect(await waitUntil(timeoutNanoseconds: 5_000_000_000) { !viewModel.isVisible })
    }

    @Test("새 토스트를 띄우면 이전 토스트의 숨김 예약이 새 토스트를 숨기지 않는다")
    func showToast_whenShownAgain_previousHideDoesNotHideNewToast() async throws {
        let viewModel = ToastViewModel()

        viewModel.showToast(message: "첫 번째", duration: 0.05)
        viewModel.showToast(message: "두 번째", duration: 60)
        try await Task.sleep(for: .milliseconds(300))

        #expect(viewModel.isVisible)
        #expect(viewModel.message == "두 번째")
    }
}
