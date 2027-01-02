//
//  CloudBackupSettingSection.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/1/27.
//

import SwiftUI

/// 설정 화면의 iCloud 백업 구역. iCloud를 쓸 수 없는 앱에서는 보이지 않는다.
struct CloudBackupSettingSection: View {
    @State private var viewModel: CloudBackupSettingViewModel

    init(viewModel: CloudBackupSettingViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private var isEnabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.status.isEnabled },
            set: { viewModel.setEnabled($0) }
        )
    }

    private var stateText: String? {
        guard viewModel.status.isEnabled else { return nil }

        switch viewModel.status.problem {
        case .accountUnavailable:
            return "백업이 멈췄어요. iOS 설정에서 iCloud를 확인해 주세요"
        case .storageFull:
            return "iCloud 저장 공간이 부족해 백업하지 못한 기록이 있어요"
        case nil:
            guard let date = viewModel.status.lastBackupDate else { return "아직 백업한 기록이 없어요" }
            return "마지막 백업 \(date.toKoreanDateTimeString())"
        }
    }

    var body: some View {
        // 구역이 비어 있어도 상태를 계속 받도록 항상 VStack을 둔다.
        VStack(alignment: .leading, spacing: .zero) {
            if viewModel.status.isSupported {
                Rectangle()
                    .frame(height: 1)
                    .foregroundStyle(Color.Separators.gray)
                    .padding(.vertical, 16)

                Toggle("iCloud 백업", isOn: isEnabledBinding)
                    .toggleStyle(.switch)
                    .fontStyle(.title2, weight: .semibold)
                    .foregroundStyle(Color.Labels.primaryBlack1)

                Text("독서 기록을 내 iCloud에 자동으로 저장해요")
                    .fontStyle(.body)
                    .foregroundStyle(Color.Labels.secondaryBlack2)

                if let stateText {
                    Text(stateText)
                        .fontStyle(.caption1)
                        .foregroundStyle(Color.Colors.green2)
                        .padding(.top, 8)
                }
            }
        }
        .task {
            await viewModel.observeStatus()
        }
    }
}
