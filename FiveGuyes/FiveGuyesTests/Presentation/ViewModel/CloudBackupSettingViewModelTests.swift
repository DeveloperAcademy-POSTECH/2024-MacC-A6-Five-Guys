//
//  CloudBackupSettingViewModelTests.swift
//  FiveGuyesTests
//
//  Created by zaehorang on 1/1/27.
//

@testable import FiveGuyes
import Testing

@Suite("CloudBackupSettingViewModel 테스트")
@MainActor
struct CloudBackupSettingViewModelTests {
    @Test("백업 스위치를 바꾸면 저장하고 화면 상태에 바로 반영한다")
    func setEnabled_updatesStatus() async {
        let useCase = CloudBackupUseCaseStub()
        useCase.status.isSupported = true
        useCase.status.isEnabled = true
        let viewModel = CloudBackupSettingViewModel(cloudBackupUseCase: useCase)

        viewModel.setEnabled(false)
        #expect(!useCase.status.isEnabled)
        #expect(!viewModel.status.isEnabled)

        useCase.status.problem = .storageFull
        await viewModel.observeStatus()
        #expect(viewModel.status.problem == .storageFull)
    }
}
