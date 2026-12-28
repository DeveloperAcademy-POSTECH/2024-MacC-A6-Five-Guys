//
//  EndPageEditSheet.swift
//  FiveGuyes
//
//  Created by zaehorang on 2026-12-28.
//

import SwiftUI

/// 등록한 책의 마지막 쪽을 입력받는 시트. 저장은 수정 화면의 마지막 단계에서 합니다.
struct EndPageEditSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var viewModel: ReadingDateEditViewModel

    @State private var isFieldFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("마지막 쪽을 입력해주세요")
                .fontStyle(.title2, weight: .semibold)
                .foregroundStyle(Color.Labels.primaryBlack1)
                .padding(.bottom, 16)

            CustomTextFieldRepresentable(
                text: $viewModel.endPageInput,
                isFocused: $isFieldFocused
            )
            .frame(height: 40)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .foregroundStyle(Color.Fills.lightGreen)
            }
            .padding(.bottom, 10)

            Text(guideText)
                .fontStyle(.body)
                .foregroundStyle(viewModel.isEndPageInputValid ? Color.Labels.secondaryBlack2 : Color.red)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 16)

            applyButton()
        }
        .padding(.top, 32)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .background(Color.Fills.white)
        // 키패드가 없을 때도(외장 키보드) 안내 두 줄과 버튼이 하단 안전 영역 위에 들어가는 높이
        .presentationDetents([.height(310)])
        .presentationDragIndicator(.visible)
        .onAppear {
            isFieldFocused = true
        }
    }

    private var guideText: String {
        let minimumPage = viewModel.minimumEndPage
        // 아직 읽은 쪽이 없으면 시작 쪽이 최솟값을 정한다.
        let reason = viewModel.lastReadPage == minimumPage - 1
            ? "\(viewModel.lastReadPage)쪽까지 읽었어요."
            : "\(minimumPage - 1)쪽부터 읽는 책이에요."

        return viewModel.isEndPageInputValid
            ? "\(reason)\n\(minimumPage)쪽부터 입력할 수 있어요."
            : "\(reason)\n\(minimumPage)쪽 이상으로 입력해주세요."
    }

    private func applyButton() -> some View {
        Button {
            viewModel.applyEndPageInput()
            dismiss()
        } label: {
            Text("적용")
                .fontStyle(.title2, weight: .semibold)
                .foregroundStyle(Color.Fills.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .foregroundStyle(viewModel.isEndPageInputValid ? Color.Colors.green1 : Color.Separators.green)
                }
        }
        .disabled(!viewModel.isEndPageInputValid)
    }
}

#if DEBUG
#Preview("마지막 쪽 입력") {
    let binding = PreviewSupport.bindReadingBook(PreviewSupport.sampleReadingBook)

    Color.Fills.white
        .sheet(isPresented: .constant(true)) {
            EndPageEditSheet(
                viewModel: ReadingDateEditViewModel(
                    userBook: binding.userBook,
                    readingPlanUseCase: binding.useCase
                )
            )
        }
}
#endif
