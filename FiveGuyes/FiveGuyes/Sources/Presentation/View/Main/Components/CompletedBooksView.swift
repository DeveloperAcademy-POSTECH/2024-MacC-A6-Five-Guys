//
//  CompletedBooksView.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/5/24.
//

import SwiftUI

struct CompletedBooksView: View {
    @Environment(NavigationCoordinator.self) var navigationCoordinator: NavigationCoordinator
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedBookIndex: Int = 0
    @State private var hasSelectedBook = false

    @Binding var showCompletionAlert: Bool
    var completedBooks: [FGUserBook]
    let onDeleteBook: @MainActor (UUID) async -> Bool

    let completionAlertMessage = "정말로 내용을 삭제할까요?"
    let completionAlertText = "삭제 후에는 복원할 수 없어요"

    var body: some View {
        let completedBooks = Array(completedBooks.reversed())

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("완독 리스트")
                    .fontStyle(.title1, weight: .semibold)
                    .foregroundStyle(Color.Labels.primaryBlack1)

                Spacer()
            }
            .padding(.horizontal, 20)

            if !completedBooks.isEmpty {
                let safeSelectedIndex = min(selectedBookIndex, completedBooks.count - 1)

                VStack(alignment: .leading, spacing: 16) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 20) {
                            ForEach(completedBooks.indices, id: \.self) { index in
                                let book = completedBooks[index]

                                VStack(alignment: .leading, spacing: 6) {
                                    BookCoverImageView(coverURL: book.bookMetaData.coverImageURL)
                                        .scaledToFill()
                                        .frame(width: 115, height: 178)
                                        .clipToBookShape()

                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(book.bookMetaData.title)
                                            .fontStyle(.caption1, weight: .semibold)
                                            .foregroundStyle(Color.Labels.primaryBlack1)
                                        Text(book.bookMetaData.author)
                                            .fontStyle(.caption2)
                                            .foregroundStyle(Color.Labels.secondaryBlack2)
                                    }
                                    .lineLimit(1)
                                }
                                .frame(width: 115)
                                .onTapGesture {
                                    selectedBookIndex = index
                                    hasSelectedBook = true
                                }
                                .opacity(safeSelectedIndex == index ? 1.0 : 0.3)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    let selectedBook = completedBooks[safeSelectedIndex]

                    VStack(alignment: .leading, spacing: 10) {
                        Text(selectedBook.completionStatus.reviewAfterCompletion)
                            .fontStyle(.body)
                            .foregroundStyle(Color.Labels.primaryBlack1)
                            .padding(.bottom, 10)

                        HStack {
                            Text("\(selectedBook.userSettings.targetEndDate.toKoreanDateStringWithoutYear()) 완독완료")
                            Spacer()

                            Menu {
                                Button {
                                    navigationCoordinator.push(
                                        .completionReviewUpdate(book: completedBooks[safeSelectedIndex])
                                    )
                                } label: {
                                    Label("내용 수정하기", systemImage: "pencil")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    showCompletionAlert = true
                                } label: {
                                    Label("삭제", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 20, height: 22)
                                    .tint(Color.Labels.secondaryBlack2)
                                    .padding(.trailing, 3)

                            }
                        }
                        .fontStyle(.caption2)
                        .foregroundStyle(Color.Labels.secondaryBlack2)
                    }
                    .padding(20)
                    .background {
                        RoundedRectangle(cornerRadius: 16)
                            .foregroundStyle(Color.Fills.lightGreen)
                    }
                    .padding(.horizontal, 20)
                }

            } else {
                Rectangle()
                    .frame(width: 115, height: 178)
                    .foregroundStyle(Color.Fills.lightGreen)
                    .padding(.horizontal, 20)
            }
        }
        .onChange(of: completedBooks.map(\.id)) { oldIDs, newIDs in
            // iCloud에서 받은 책이 끼어들어도 골라서 보던 책을 계속 보여 준다. 고르지 않았으면 최근 완독한 책을 보여 준다.
            guard hasSelectedBook,
                  oldIDs.indices.contains(selectedBookIndex),
                  let index = newIDs.firstIndex(of: oldIDs[selectedBookIndex]) else { return }
            selectedBookIndex = index
        }
        .onChange(of: scenePhase) { _, newPhase in
            // 돌아올 때 홈이 종료 화면을 띄울 수 있어 삭제 확인창을 닫아 둔다.
            if newPhase == .background {
                showCompletionAlert = false
            }
        }
        .alert(isPresented: $showCompletionAlert) {
            Alert(
                title: Text(completionAlertText)
                    .alertFontStyle(.title3, weight: .semibold),
                message: Text(completionAlertMessage)
                    .alertFontStyle(.caption1),
                primaryButton: .cancel(Text("취소하기")),
                secondaryButton: .destructive(Text("삭제")) {
                    let safeSelectedIndex = min(selectedBookIndex, completedBooks.count - 1)
                    let book = completedBooks[safeSelectedIndex]

                    Task {
                        await deleteCompletedBook(id: book.id, currentCount: completedBooks.count)
                    }
                }
            )
        }
    }

    @MainActor
    private func deleteCompletedBook(id: UUID, currentCount: Int) async {
        let deleted = await onDeleteBook(id)
        guard deleted else { return }

        if currentCount <= 1 {
            selectedBookIndex = 0
        } else if selectedBookIndex >= currentCount - 1 {
            selectedBookIndex = currentCount - 2
        }
    }
}

#if DEBUG
#Preview("완독 도서 있음") {
    NavigationStack {
        CompletedBooksView(
            showCompletionAlert: .constant(false),
            completedBooks: [
                PreviewSupport.sampleCompletedBook,
                PreviewSupport.makeBook(title: "프리뷰 완독 도서 2", isCompleted: true)
            ],
            onDeleteBook: { _ in true }
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("완독 도서 없음") {
    NavigationStack {
        CompletedBooksView(
            showCompletionAlert: .constant(false),
            completedBooks: [],
            onDeleteBook: { _ in true }
        )
    }
    .environment(PreviewSupport.makeCoordinator())
}
#endif
