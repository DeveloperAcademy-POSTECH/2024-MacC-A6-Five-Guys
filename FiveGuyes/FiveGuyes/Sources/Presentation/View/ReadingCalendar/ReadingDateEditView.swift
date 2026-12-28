//
//  ReadingDateEditView.swift
//  FiveGuyes
//
//  Created by zaehorang on 1/4/25.
//

import SwiftUI

struct ReadingDateEditView: View {
    @Environment(NavigationCoordinator.self) var navigationCoordinator: NavigationCoordinator

    private let userBook: FGUserBook

    @State private var viewModel: ReadingDateEditViewModel
    @State private var readingDateSettingViewModel: ReadingDateSettingViewModel
    @StateObject private var calendarCellModel: CalendarCellModel
    @State private var isEndPageSheetPresented = false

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
            self._calendarCellModel = StateObject(wrappedValue: calendarCellModel)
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
        self._calendarCellModel = StateObject(wrappedValue: defaultCalendarCellModel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            descriptionText()
                .padding(.top, 32)
                .padding(.bottom, 26)

            CalendarWeekdayHeader(calendarCalculator: calendarCalculator)
                .padding(.bottom, 12)

            DividerLine()

            ReadingDatePickerView(today: today, calendarCalculator: calendarCalculator, calendarCellManager: calendarCellModel)

            DividerLine()

            nextButton()
        }
        .navigationTitle("독서 계획 수정하기")
        .customNavigationBackButton()
        .onChange(of: selectedPeriod, initial: true) { _, period in
            viewModel.updatePeriod(period)
        }
        .sheet(isPresented: $isEndPageSheetPresented) {
            EndPageEditSheet(viewModel: viewModel)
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

                endPageButton()
                    .padding(.horizontal, 8)

                Text("쪽까지예요")
                    .fixedSize()
            }
            .lineLimit(1)

            planStatusText()
        }
    }

    private func endPageButton() -> some View {
        Button {
            viewModel.resetEndPageInput()
            isEndPageSheetPresented = true
        } label: {
            HStack(spacing: 4) {
                Text("\(viewModel.targetEndPage)")
                Image(systemName: "pencil")
            }
            .pageTextStyle()
        }
        .fixedSize()
        .accessibilityLabel("마지막 쪽 \(viewModel.targetEndPage)쪽 수정하기")
    }

    @ViewBuilder
    private func planStatusText() -> some View {
        switch viewModel.planStatus {
        case .periodIncomplete:
            planGuideText("목표기간을 선택해주세요")
        case .noRemainingDays:
            planGuideText("남은 날이 없어요. 종료일을 늘려주세요")
        case .ready(let pagesPerDay):
            HStack(spacing: 8) {
                Text("매일")

                Text("\(pagesPerDay)")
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
            Text("쉬는 날을 다시 설정할 수 있어요!\n건너뛰어도 괜찮아요")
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
