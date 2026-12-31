//
//  CloudBackupSettingViewModel.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import Observation

@MainActor
@Observable
final class CloudBackupSettingViewModel {
    private(set) var status: CloudBackupStatus

    private let cloudBackupUseCase: any CloudBackupUsing

    init(cloudBackupUseCase: any CloudBackupUsing) {
        self.cloudBackupUseCase = cloudBackupUseCase
        self.status = cloudBackupUseCase.status
    }

    func observeStatus() async {
        for await status in cloudBackupUseCase.statusUpdates() {
            self.status = status
        }
    }

    func setEnabled(_ isEnabled: Bool) {
        cloudBackupUseCase.setEnabled(isEnabled)
        status = cloudBackupUseCase.status
    }
}
