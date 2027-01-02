//
//  NotiSettingView.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/27/24.
//

import SwiftUI

struct NotiSettingView: View {
    @Environment(\.scenePhase) private var scenePhase // 앱 상태 감지

    @State private var viewModel: NotiSettingViewModel
    let userBook: FGUserBook?
    private let cloudBackupViewModel: CloudBackupSettingViewModel

    init(
        userBook: FGUserBook?,
        viewModel: NotiSettingViewModel,
        cloudBackupViewModel: CloudBackupSettingViewModel
    ) {
        self.cloudBackupViewModel = cloudBackupViewModel
        self.userBook = userBook
        self._viewModel = State(initialValue: viewModel)
    }

    private var notificationDisabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isNotificationDisabled },
            set: { viewModel.setNotificationDisabled($0, userBook: userBook) }
        )
    }

    private var selectedTimeBinding: Binding<Date> {
        Binding(
            get: { viewModel.selectedTime },
            set: { viewModel.updateReminderTime($0, userBook: userBook) }
        )
    }

    var body: some View {
        ZStack {
            Color.Fills.white // 배경색 지정
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: .zero) {
                    if viewModel.isSystemNotificationBannerVisible {
                        notificationDisabledView
                    }

                    // 시간 선택기를 펼쳐도 밀려나지 않도록 알림 설정보다 위에 둔다.
                    CloudBackupSettingSection(viewModel: cloudBackupViewModel)

                    toggleSection

                    dividerLine
                        .padding(.top, 12)

                    timePickerSection
                        .padding(.top, 16)

                    if viewModel.isReminderTimePickerVisible {
                        timePicker
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: .zero) {
                PrivacyPolicySection()
                    .padding(.bottom, 8)
                    .background(Color.Fills.white)
            }
        }
        .navigationTitle("설정")
        .customNavigationBackButton()
        .task {
            await viewModel.handleScreenEntry()
        }
        .onAppear {
            viewModel.loadPersistedSettings()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { // 시스템 설정에 갔다가 다시 오는 상황 체크
                Task {
                    await viewModel.handleReturnToForeground(userBook: userBook)
                }
            }
        }
    }

    // MARK: - View Property
    private func primaryTitle(_ title: String) -> some View {
        Text(title)
            .fontStyle(.title2, weight: .semibold)
            .foregroundStyle(Color.Labels.primaryBlack1)
            .multilineTextAlignment(.leading)
    }

    private func secondaryTitle(_ title: String) -> some View {
        Text(title)
            .fontStyle(.body)
            .foregroundStyle(Color.Labels.secondaryBlack2)
            .multilineTextAlignment(.leading)
    }

    private var notificationDisabledView: some View {
        Button(action: viewModel.openSystemSettings) {
            HStack {
                VStack(alignment: .leading, spacing: .zero) {
                    primaryTitle("기기의 알림 설정이 꺼져 있어요!")
                    secondaryTitle("설정을 변경하고, 완독에 도움이 되는 알림을\n받아보세요")
                }
                .padding(.leading, 16)

                Spacer()

                Image(systemName: "chevron.forward")
                    .frame(width: 15, height: 22)
                    .scaledToFit()
                    .foregroundStyle(Color.Colors.green2)
                    .padding(.trailing, 12)
            }
            .padding(.vertical, 14)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .foregroundStyle(Color.Fills.lightGreen)
            }
            .padding(.bottom, 32)
        }
    }

    private var toggleSection: some View {
        VStack(alignment: .leading, spacing: .zero) {
            Toggle("알림 끄기", isOn: notificationDisabledBinding)
                .toggleStyle(.switch)
                .fontStyle(.title2, weight: .semibold)
                .foregroundStyle(Color.Labels.primaryBlack1)

            secondaryTitle("한입독서와 관련된 알림 수신이 중단돼요")
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .frame(height: 1)
            .foregroundStyle(Color.Separators.gray)
    }

    private var timePickerSection: some View {
        VStack(alignment: .leading, spacing: .zero) {
            HStack {
                primaryTitle("리마인드 알림")
                Spacer()
                timerPickerButton
            }
            secondaryTitle("지정된 시간에 오늘의 독서 목표를 알릴게요")
        }
    }

    private var timerPickerButton: some View {
        Button {
            withAnimation(.easeIn) {
                viewModel.isReminderTimePickerVisible.toggle()
            }
        } label: {
            Text(viewModel.selectedTime, style: .time)
                .fontStyle(.body)
                .foregroundStyle(Color.Colors.green2)
                .multilineTextAlignment(.center)
                .frame(width: 80, alignment: .center)
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .foregroundStyle(Color.Fills.lightGreen)
        }
    }

    private var timePicker: some View {
        return VStack {
            DatePicker(
                "",
                selection: selectedTimeBinding,
                in: viewModel.timeSelectionRange,
                displayedComponents: .hourAndMinute
            )
            .datePickerStyle(WheelDatePickerStyle())
            .labelsHidden()
        }
        .transition(.scale(scale: 1, anchor: .top).combined(with: .opacity))
        .onAppear {
            UIDatePicker.appearance().minuteInterval = 5
        }
        .onDisappear {
            UIDatePicker.appearance().minuteInterval = 1
        }
    }
}

#if DEBUG
#Preview("기본 상태") {
    NavigationStack {
        NotiSettingView(
            userBook: PreviewSupport.sampleReadingBook,
            viewModel: makeNotiSettingPreviewViewModel(),
            cloudBackupViewModel: makeCloudBackupPreviewViewModel()
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("시스템 알림 비활성화") {
    NavigationStack {
        NotiSettingView(
            userBook: PreviewSupport.sampleReadingBook,
            viewModel: makeNotiSettingPreviewViewModel(systemAuthorizationStatus: .denied),
            cloudBackupViewModel: makeCloudBackupPreviewViewModel()
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("리마인드 시간 피커 열림") {
    NavigationStack {
        NotiSettingView(
            userBook: PreviewSupport.sampleReadingBook,
            viewModel: makeNotiSettingPreviewViewModel(
                isNotificationDisabled: true,
                isReminderTimePickerVisible: true
            ),
            cloudBackupViewModel: makeCloudBackupPreviewViewModel()
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}

@MainActor
private func makeNotiSettingPreviewViewModel(
    systemAuthorizationStatus: NotificationAuthorizationStatus = .authorized,
    isNotificationDisabled: Bool = false,
    isReminderTimePickerVisible: Bool = false
) -> NotiSettingViewModel {
    let notificationService = PreviewNotificationManager()
    notificationService.currentStatus = systemAuthorizationStatus

    let settingsStore = PreviewNotificationSettingsStore(
        isDisabled: isNotificationDisabled,
        reminderHour: 8,
        reminderMinute: 30
    )
    let notificationSettingUseCase = NotificationSettingUseCase(
        notificationService: notificationService,
        systemSettingsOpener: SystemSettingsManager(),
        settingsStore: settingsStore
    )

    let viewModel = NotiSettingViewModel(
        notificationSettingUseCase: notificationSettingUseCase
    )
    viewModel.systemAuthorizationStatus = systemAuthorizationStatus
    viewModel.isNotificationDisabled = isNotificationDisabled
    viewModel.isReminderTimePickerVisible = isReminderTimePickerVisible
    viewModel.loadPersistedSettings()
    viewModel.isReminderTimePickerVisible = isReminderTimePickerVisible
    return viewModel
}

@MainActor
private func makeCloudBackupPreviewViewModel() -> CloudBackupSettingViewModel {
    CloudBackupSettingViewModel(
        cloudBackupUseCase: CloudBackupUseCase(cloudBackup: PreviewCloudBackup())
    )
}
#endif
