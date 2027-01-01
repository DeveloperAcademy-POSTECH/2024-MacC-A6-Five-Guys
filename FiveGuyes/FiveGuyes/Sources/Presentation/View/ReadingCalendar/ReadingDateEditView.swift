//
//  ReadingDateEditView.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/4/25.
//

import SwiftUI

struct ReadingDateEditView: View {
    @Environment(NavigationCoordinator.self) var navigationCoordinator: NavigationCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let userBook: FGUserBook

    @State private var viewModel: ReadingDateEditViewModel
    @State private var readingDateSettingViewModel: ReadingDateSettingViewModel
    @State private var calendarCellModel: CalendarCellModel
    @State private var toastViewModel = ToastViewModel()
    @State private var isEditingEndPage = false
    @State private var isEndPageFieldFocused = false
    @State private var availableHeight: CGFloat?
    /// 키패드가 오르내리는 동안 캘린더와 아래 버튼이 눌리거나 밀리지 않게, 입력을 시작할 때 고정하는 높이
    @State private var fixedPageHeight: CGFloat?

    private var today: Date
    private let calendarCalculator = CalendarCalculator()

    private var dayCount: Int {
        readingDateSettingViewModel.dayCount(
            startDate: calendarCellModel.getStartDate(),
            endDate: calendarCellModel.getEndDate()
        )
    }

    private var selectedPeriod: ReadingPlanPeriod {
        ReadingPlanPeriod(
            startDate: calendarCellModel.getStartDate(),
            endDate: calendarCellModel.getEndDate(),
            excludedReadingDays: calendarCellModel.getExcludedDates()
        )
    }

    init(
        userBook: FGUserBook,
        viewModel: ReadingDateEditViewModel,
        readingDateSettingViewModel: ReadingDateSettingViewModel,
        calendarCellModel: CalendarCellModel? = nil
    ) {
        self.today = viewModel.today()
        self.userBook = userBook
        _viewModel = State(initialValue: viewModel)
        _readingDateSettingViewModel = State(initialValue: readingDateSettingViewModel)

        if let calendarCellModel {
            self._calendarCellModel = State(initialValue: calendarCellModel)
            return
        }

        let userSettings = userBook.userSettings
        let defaultCalendarCellModel = CalendarCellModel(
            today: today,
            startDate: userSettings.startDate,
            endDate: userSettings.targetEndDate,
            excludedDates: userSettings.excludedReadingDays,
            isConfirmed: false
        )
        self._calendarCellModel = State(initialValue: defaultCalendarCellModel)
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 0) {
                descriptionText()
                    .padding(.top, 32)
                    .padding(.bottom, 26)

                // 보던 달과 스크롤 위치를 유지하기 위해 쪽수를 입력하는 동안에도 없애지 않고 감춘다.
                calendarSection()
                    .hiddenWhile(isEditingEndPage)
            }
            .frame(height: fixedPageHeight)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)

            if isEditingEndPage {
                endPageInputSection()
                    .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
        .navigationTitle("독서 계획 수정하기")
        .customNavigationBackButton(
            routeKey: .readingDateEdit,
            beforeBackAction: {
                // 쪽수 입력 중에는 화면을 나가지 않고, 입력을 버린 뒤 캘린더로 돌아간다.
                if isEditingEndPage {
                    finishEndPageEditing()
                    return .cancel
                }

                return .proceed
            }
        )
        .onChange(of: selectedPeriod, initial: true) { _, period in
            viewModel.updatePeriod(period)
        }
    }

    private func calendarSection() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CalendarWeekdayHeader(calendarCalculator: calendarCalculator)
                .padding(.bottom, 12)

            DividerLine()

            ReadingDatePickerView(today: today, calendarCalculator: calendarCalculator, calendarCellManager: calendarCellModel)

            DividerLine()

            nextButton()
        }
    }

    /// 책 등록의 쪽수 입력 단계와 같은 모양으로, 안내 메시지와 버튼을 키패드 위에 둡니다.
    private func endPageInputSection() -> some View {
        VStack(spacing: 22) {
            ToastView(viewModel: toastViewModel)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Button(action: applyEndPage) {
                Text("적용")
                    .fontStyle(.title2, weight: .semibold)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Color.Colors.green1)
                    .foregroundStyle(Color.Fills.white)
            }
        }
    }

    private func descriptionText() -> some View {
        Group {
            if !calendarCellModel.getConfirmed() {
                goalSelectionText()
            } else {
                restDaySelectionText()
            }
        }
        .fontStyle(.title2, weight: .semibold)
        .foregroundStyle(Color.Labels.primaryBlack1)
        .padding(.horizontal, 20)
    }

    private func nextButton() -> some View {
        Button {
            if !calendarCellModel.getConfirmed() {
                withAnimation(.easeOut) {
                    calendarCellModel.confirmDates()
                }
            } else {
                Task {
                    await submitReadingPlanUpdate()
                }
            }
        } label: {
            RoundedRectangle(cornerRadius: 16)
                .fill(viewModel.canSubmit ? Color.Colors.green1 : Color.Fills.lightGreen)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .overlay {
                    Text(calendarCellModel.getConfirmed() ? "\(dayCount)일 동안 목표하기" : "다음")
                        .foregroundStyle(Color.Fills.white)
                        .fontStyle(.title2, weight: .semibold)
                }

        }
        .padding(.top, 14)
        .padding(.bottom, 21)
        .padding(.horizontal, 16)
        .disabled(!viewModel.canSubmit)
    }

    private func goalSelectionText() -> some View {
        let title = userBook.bookMetaData.title
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("<\(title)")

                Text(">\(title.subjectParticle())")

                endPageControl()
                    .padding(.horizontal, 8)

                Text("쪽까지예요")
                    .fixedSize()

                // 연필이 빠진 자리를 줄 끝에 남겨, 긴 제목이 다시 늘어나며 움직이지 않게 한다.
                if isEditingEndPage {
                    Image(systemName: "pencil")
                        .padding(.leading, 4)
                        .hidden()
                }
            }
            .lineLimit(1)
            .transaction { if reduceMotion { $0.animation = nil } }

            planStatusText()
                .hiddenWhile(isEditingEndPage)
        }
    }

    /// 숫자는 제자리에서 바로 바뀌고, 연필이 흐려지는 만큼만 칸의 너비가 줄어든다.
    private func endPageControl() -> some View {
        HStack(spacing: 4) {
            if isEditingEndPage {
                CustomTextFieldRepresentable(
                    text: $viewModel.endPageInput,
                    isFocused: $isEndPageFieldFocused
                )
                .frame(height: 30)
                .transition(.identity)
            } else {
                Text("\(viewModel.targetEndPage)")
                    .fontStyle(.title2, weight: .semibold)
                    .transition(.identity)
                    .accessibilityHidden(true)

                Image(systemName: "pencil")
                    .fontStyle(.title2, weight: .semibold)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize()
        .foregroundStyle(Color.Colors.green2)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.Fills.lightGreen)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if !isEditingEndPage {
                Button(action: startEndPageEditing) {
                    Color.clear.contentShape(Rectangle())
                }
                .accessibilityLabel("마지막 쪽 \(viewModel.targetEndPage)쪽 수정하기")
            }
        }
    }

    @ViewBuilder
    private func planStatusText() -> some View {
        switch viewModel.planStatus {
        case .periodIncomplete:
            planGuideText("목표기간을 선택해주세요")
        case .noRemainingDays:
            planGuideText("읽을 날이 없어요. 종료일을 미뤄주세요")
        case .ready(let pagesPerDay):
            HStack(spacing: 8) {
                Text("매일")

                Text("\(pagesPerDay)")
                    .contentTransition(.numericText(value: Double(pagesPerDay)))
                    .pageTextStyle()

                Text("쪽만 읽으면 돼요")
            }
        }
    }

    /// 안내가 바뀌어도 아래 캘린더가 밀리지 않게 `pageTextStyle` 줄과 높이를 맞춘다.
    private func planGuideText(_ text: String) -> some View {
        Text(text)
            .fontStyle(.title2, weight: .semibold)
            .padding(.vertical, 4)
    }

    private func restDaySelectionText() -> some View {
        HStack(alignment: .top) {
            Text(viewModel.planStatus == .noRemainingDays
                ? "읽을 날이 없어요.\n쉬는 날을 줄여주세요"
                : "쉬는 날을 다시 설정할 수 있어요!\n건너뛰어도 괜찮아요")
            Spacer()
        }
    }

    @MainActor
    private func submitReadingPlanUpdate() async {
        let isUpdated = await viewModel.submitReadingPlanUpdate()

        if isUpdated {
            navigationCoordinator.popToRoot()
        }
    }
}

// MARK: - 마지막 쪽 입력

private extension ReadingDateEditView {
    func startEndPageEditing() {
        viewModel.resetEndPageInput()
        // 입력하고 돌아온 직후에 다시 누르면 아직 줄어든 높이일 수 있어, 처음 값을 계속 쓴다.
        fixedPageHeight = fixedPageHeight ?? availableHeight
        isEndPageFieldFocused = true
        withAnimation(.easeOut) {
            isEditingEndPage = true
        }
    }

    func finishEndPageEditing() {
        isEndPageFieldFocused = false
        withAnimation(.easeOut) {
            isEditingEndPage = false
        }
    }

    func applyEndPage() {
        guard viewModel.isEndPageInputValid else {
            toastViewModel.showToast(message: endPageErrorMessage)
            return
        }

        // 캘린더가 다시 보인 뒤에 하루 분량이 바뀌는 것이 보이도록 늦춘다.
        withAnimation(reduceMotion ? nil : .easeOut.delay(0.3)) {
            viewModel.applyEndPageInput()
        }
        finishEndPageEditing()
    }

    var endPageErrorMessage: String {
        let minimumPage = viewModel.minimumEndPage
        // 아직 읽은 쪽이 없으면 시작 쪽이 최솟값을 정한다.
        let reason = viewModel.lastReadPage == minimumPage - 1
            ? "\(viewModel.lastReadPage)쪽까지 읽었어요."
            : "\(minimumPage - 1)쪽부터 읽는 책이에요."

        return "\(reason)\n\(minimumPage)쪽 이상으로 입력해주세요!"
    }
}

private extension View {
    /// 자리는 그대로 두고 화면, 터치, VoiceOver에서 감춥니다.
    func hiddenWhile(_ isHidden: Bool) -> some View {
        opacity(isHidden ? 0 : 1)
            .allowsHitTesting(!isHidden)
            .accessibilityHidden(isHidden)
    }
}

#if DEBUG
#Preview("기간 재설정 단계") {
    let binding = PreviewSupport.bindReadingBook(PreviewSupport.sampleReadingBook)

    NavigationStack {
        ReadingDateEditView(
            userBook: binding.userBook,
            viewModel: ReadingDateEditViewModel(
                userBook: binding.userBook,
                readingPlanUseCase: binding.useCase
            ),
            readingDateSettingViewModel: ReadingDateSettingViewModel(
                readingGoalMetricsUseCase: ReadingGoalMetricsUseCase()
            )
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("쉬는 날 재설정 단계") {
    let today = DefaultReadingDateProvider().today()
    let startDate = Calendar.app.date(byAdding: .day, value: 1, to: today) ?? today
    let endDate = Calendar.app.date(byAdding: .day, value: 10, to: today) ?? today
    let excludedDate = Calendar.app.date(byAdding: .day, value: 4, to: today) ?? today
    let calendarCellModel = CalendarCellModel(
        today: today,
        startDate: startDate,
        endDate: endDate,
        excludedDates: [excludedDate],
        isConfirmed: true
    )
    let binding = PreviewSupport.bindReadingBook(PreviewSupport.sampleReadingBook)

    NavigationStack {
        ReadingDateEditView(
            userBook: binding.userBook,
            viewModel: ReadingDateEditViewModel(
                userBook: binding.userBook,
                readingPlanUseCase: binding.useCase
            ),
            readingDateSettingViewModel: ReadingDateSettingViewModel(
                readingGoalMetricsUseCase: ReadingGoalMetricsUseCase()
            ),
            calendarCellModel: calendarCellModel
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}
#endif
