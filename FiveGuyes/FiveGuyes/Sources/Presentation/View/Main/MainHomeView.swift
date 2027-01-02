//
//  MainHomeView.swift
//  FiveGuyes
//
//  Created by zaehorang on 11/5/24.
//

import SwiftUI

struct MainHomeView: View {
    private enum HomeState {
        case reading(book: FGUserBook)
        case hasCompletedNoReading
        case noCompletedNoReading
    }

    let mainAlertMessage = "삭제 후에는 복원할 수 없어요"

    @Environment(NavigationCoordinator.self) var navigationCoordinator: NavigationCoordinator
    @Environment(\.scenePhase) private var scenePhase

    @State private var viewModel: MainHomeViewModel
    @State private var topSafeAreaInset: CGFloat = 0
    @State private var showReadingBookAlert = false
    @State private var bookIDToDelete: UUID?
    @State private var showCompletedBookAlert = false
    @State private var isHomeVisible = false
    @State private var homeHiddenCount = 0

    @State private var activeBookID: UUID?
    @State private var selectedBookIndex: Int?
    /// 홈이 마지막으로 맞춰 보여 준 현재 책. 그대로면 사용자가 넘겨 보던 책에 머문다.
    @State private var focusedCurrentBook: FGUserBook?

    init(viewModel: MainHomeViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private var readingBooks: [FGUserBook] {
        viewModel.readingBooks
    }

    private var completedBooks: [FGUserBook] {
        viewModel.completedBooks
    }

    private var selectedBook: FGUserBook? {
        if let selectedBookIndex, !readingBooks.isEmpty && selectedBookIndex < readingBooks.count {
            return readingBooks[selectedBookIndex]
        }
        return nil
    }

    /// 홈이 가려져 있거나 삭제를 확인하는 중에는 iCloud에서 받은 변경으로 목록을 바꾸지 않는다.
    private var libraryRevisionToLoad: Int? {
        guard isHomeVisible, !showReadingBookAlert, !showCompletedBookAlert else { return nil }
        return viewModel.pendingLibraryRevision
    }

    private var homeState: HomeState {
        if let selectedBook {
            return .reading(book: selectedBook)
        }
        if let firstReading = readingBooks.first {
            return .reading(book: firstReading)
        }
        return completedBooks.isEmpty ? .noCompletedNoReading : .hasCompletedNoReading
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    notiButton {
                        navigationCoordinator.push(.notiSetting(book: viewModel.currentBook))
                    }
                }
                .padding(.bottom, 12)
                .padding(.trailing, 20)

                HStack(alignment: .center, spacing: 20) {
                    titleView()

                    Spacer()

                    if !readingBooks.isEmpty { // 읽고 있는 책이 있는 경우
                        Menu {
                            ReadingDateEditButton
                            UserBookAddButton
                            DeleteReadingBookButton
                        } label: {
                            Image(systemName: "ellipsis")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 22)
                                .tint(Color.Labels.primaryBlack1)
                        }
                        .fontStyle(.body)
                        .alert(isPresented: $showReadingBookAlert) {
                            Alert(
                                title: Text(getMainAlertText(book: selectedBook))
                                    .alertFontStyle(.title3, weight: .semibold),
                                message: Text(mainAlertMessage)
                                    .alertFontStyle(.caption1),
                                primaryButton: .cancel(Text("취소하기")),
                                secondaryButton: .destructive(Text("삭제")) {
                                    if let bookIDToDelete, let selectedBookIndex {
                                        Task {
                                            await deleteBook(id: bookIDToDelete, at: selectedBookIndex)
                                        }
                                    }
                                }
                            )
                        }
                    }
                }
                .padding(.bottom, 8)
                .padding(.horizontal, 20)

                DotsIndicator(count: readingBooks.count, selectedIndex: $selectedBookIndex)
                    .padding(.bottom, 22)
                    .padding(.horizontal, 20)

                homeMainSection
                    .padding(.bottom, 12)
                    .shadow(color: .black.opacity(0.04), radius: 2, x: 0, y: 4)

                HStack(spacing: 16) {
                    calendarFullScreenButton
                        .frame(width: 107)

                    bookActionButton
                }
                .padding(.bottom, 40)
                .padding(.horizontal, 20)

                CompletedBooksView(
                    showCompletionAlert: $showCompletedBookAlert,
                    completedBooks: completedBooks,
                    onDeleteBook: { id in
                        await viewModel.deleteBook(id: id)
                    }
                )
            }
            .padding(.top, topSafeAreaInset)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .background(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.81, green: 1, blue: 0.77), Color.Fills.white], startPoint: .top, endPoint: .bottom)
                .frame(height: 561)
                .ignoresSafeArea(edges: .top)
        }
        // iOS 17에서는 화면 여러 개를 한꺼번에 닫고 돌아오면 빈 내비게이션 바가 남아 종 버튼을 가린다.
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: activeBookID) {
            if let activeBookID {
                selectedBookIndex = readingBooks.firstIndex(where: { $0.id == activeBookID })
            } else {
                selectedBookIndex = nil
            }
        }
        // 새 책이 앞에 들어오면 보던 책의 번호가 바뀐다.
        .onChange(of: readingBooks.map(\.id)) {
            if let index = readingBooks.firstIndex(where: { $0.id == activeBookID }) {
                selectedBookIndex = index
            }
        }
        .onAppear {
            calculateTopSafeAreaInset()
            isHomeVisible = true
        }
        .onDisappear {
            isHomeVisible = false
            homeHiddenCount += 1
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                // 돌아와서 다시 읽는 동안 그 책이 삭제되지 않게 삭제 확인창을 닫아 둔다.
                showReadingBookAlert = false
                viewModel.noteAppEnteredBackground()
            case .active:
                Task {
                    await refreshAfterReturningToForeground()
                }
            default:
                break
            }
        }
        // 쓸어넘기기는 경로가 바뀌기 전에 홈이 먼저 나타난다. 그때 읽은 값에는 화면을 벗어나며 저장한 결과가 없으므로 다시 읽는다.
        .task(id: navigationCoordinator.stepPopExitCount) {
            await initializeHomeData()
        }
        .task {
            await viewModel.observeCloudBackup()
        }
        .task(id: libraryRevisionToLoad) {
            guard libraryRevisionToLoad != nil else { return }
            await navigationCoordinator.waitForStepPopExitAction()
            await viewModel.refreshAfterCloudChange()
            restoreBookSelection()
            // 변경 전 목록으로 알림을 맞추던 작업이 늦게 끝났을 수 있다.
            await viewModel.setupNotificationsForCurrentBook()
        }
    }

    // MARK: - View Property & Function

    private var titleText: String {
        switch homeState {
        case .reading(let book):
            return "\(book.bookMetaData.title)"
        case .noCompletedNoReading:
            return "반가워요,\n저와 함께 완독을 시작해볼까요?"
        case .hasCompletedNoReading:
            return "완독의 즐거움,\n다음 책에서도 이어나가볼까요?"
        }
    }

    private var bookActionText: String {
        switch homeState {
        case .reading:
            return "오늘 독서 현황 기록하기"
        case .noCompletedNoReading:
            return "완독할 책 등록하기"
        case .hasCompletedNoReading:
            return "완독할 책 추가하기"
        }
    }

    private func performBookAction() {
        switch homeState {
        case .reading(let book):
            navigationCoordinator.push(.dailyProgress(book: book))
        case .noCompletedNoReading, .hasCompletedNoReading:
            navigationCoordinator.push(.bookSettingsManager)
        }
    }

    private func titleView() -> some View {
        VStack(alignment: .leading) {
            Text(titleText)
        }
        .lineLimit(2)
        .frame(height: 68, alignment: .topLeading)
        .fontStyle(.title1, weight: .semibold)
        .foregroundStyle(Color.Labels.primaryBlack1)
    }

    @ViewBuilder
    private var homeMainSection: some View {
        VStack {
            Spacer()

            switch homeState {
            case .reading:
                ReadingBooksCarousel(
                    readingBooks: readingBooks,
                    today: viewModel.today(),
                    activeID: $activeBookID
                )
            case .hasCompletedNoReading:
                EmptyReadingBooksView(state: .hasCompleted)
                    .padding(.horizontal, 24)
            case .noCompletedNoReading:
                EmptyReadingBooksView(state: viewModel.isRestoringFromCloud ? .restoring : .noCompleted)
                    .padding(.horizontal, 24)
            }
        }
        .frame(height: 275)
    }

    private func notiButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "bell")
                .resizable()
                .scaledToFit()
                .frame(width: 21, height: 50)
                .tint(Color.Labels.primaryBlack1)
        }
    }

    private var calendarFullScreenButton: some View {
        let isReadingBookAvailable = !readingBooks.isEmpty
        let backgroundColor = isReadingBookAvailable ? Color.Fills.white : Color.Fills.lightGreen
        let opacity = isReadingBookAvailable ? 1 : 0.2

        return Button {
            if !readingBooks.isEmpty {
                navigationCoordinator.push(
                    .totalCalendar(
                        books: readingBooks,
                        today: viewModel.today()
                    )
                )
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                Text("전체")
            }
            .fontStyle(.title2, weight: .semibold)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .foregroundStyle(Color.Labels.primaryBlack1)
            .opacity(opacity)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .foregroundStyle(backgroundColor)
            }
            .commonShadow()
            .overlay(
                isReadingBookAvailable ? nil : RoundedRectangle(cornerRadius: 16)
                    .inset(by: 0.5)
                    .stroke(Color.Separators.green, lineWidth: 1)
            )
        }
        .disabled(!isReadingBookAvailable)
    }

    private var bookActionButton: some View {
        Button {
            performBookAction()
        } label: {
            Text(bookActionText)
                .fontStyle(.title2, weight: .semibold)
                .foregroundStyle(Color.Fills.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .foregroundStyle(Color.Colors.green1)
                }
        }
    }

    private var ReadingDateEditButton: some View {
        Button {
            if let selectedBook {
                navigationCoordinator.push(.readingDateEdit(book: selectedBook))
            }
        } label: {
            Label("수정하기", systemImage: "pencil")
                .foregroundStyle(Color.Labels.primaryBlack1)
        }
    }

    private var UserBookAddButton: some View {
        Button {
            navigationCoordinator.push(.bookSettingsManager)
        } label: {
            Label("책 추가하기", systemImage: "plus")
                .foregroundStyle(Color.Labels.primaryBlack1)
        }
    }

    private var DeleteReadingBookButton: some View {
        Button(role: .destructive) {
            // 확인하는 동안 목록이 바뀌어도 고른 책을 지운다.
            bookIDToDelete = selectedBook?.id
            showReadingBookAlert = true
        } label: {
            Label("삭제", systemImage: "trash")
        }
    }

    // MARK: - Helper Method
    private func getMainAlertText(book: FGUserBook?) -> String {
        if let book {
            let title = book.bookMetaData.title
            return "현재 읽고 있는 <\(title)>\(title.postPositionParticle()) 책장에서 삭제할까요?"
        } else {
            return ""
        }
    }

    @MainActor
    private func deleteBook(id: UUID, at index: Int) async {
        let deleted = await viewModel.deleteBook(id: id)
        guard deleted else { return }

        if readingBooks.isEmpty {
            selectedBookIndex = nil
        } else {
            // 지운 책의 id가 남으면 다음에 홈을 맞출 때 보던 책을 잃는다.
            let nextIndex = min(index, readingBooks.count - 1)
            selectedBookIndex = nextIndex
            activeBookID = readingBooks[nextIndex].id
        }
        focusedCurrentBook = viewModel.currentBook
    }

    private func trackScreen() {
        if readingBooks.isEmpty {
            Tracking.Screen.homeBeforeBookSetting.setTracking()
        } else {
            Tracking.Screen.homeAfterBookSetting.setTracking()
        }
    }

    private func calculateTopSafeAreaInset() {
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first?.windows.first {
            topSafeAreaInset = window.safeAreaInsets.top
        }
    }

    @MainActor
    private func reassignReadingSchedules(exitCount: Int) async {
        let overdueBooks = await viewModel.rescheduleOnAppOpen()
        await pushUnfinishReading(for: overdueBooks, exitCount: exitCount)
    }

    @MainActor
    private func pushUnfinishReading(for overdueBooks: [FGUserBook], exitCount: Int) async {
        // 다시 읽는 동안 다른 화면이 열렸거나 쓸어넘기는 중이면 띄우지 않는다. 홈으로 돌아오면 `.task`가 다시 띄운다.
        // 한 권씩 띄운다. 홈으로 돌아올 때마다 다시 읽으므로 다음 책은 그때 열린다.
        guard navigationCoordinator.paths.isEmpty, let book = overdueBooks.first else { return }
        await navigationCoordinator.waitForTransition()

        // 읽는 사이 안내가 닫혀 저장이 시작됐으면 목록에 방금 닫은 책이 들어 있을 수 있다.
        guard navigationCoordinator.paths.isEmpty,
              !Task.isCancelled,
              exitCount == navigationCoordinator.stepPopExitCount else { return }
        navigationCoordinator.push(.unfinishReading(book: book))
    }

    /// 앱을 켜 둔 채 날짜가 바뀐 뒤 돌아오면 `.task`가 다시 돌지 않으므로 여기서 다시 읽는다.
    @MainActor
    private func refreshAfterReturningToForeground() async {
        let exitCount = navigationCoordinator.stepPopExitCount
        let hiddenCount = homeHiddenCount
        await navigationCoordinator.waitForStepPopExitAction()

        guard let overdueBooks = await viewModel.refreshAfterReturningToForeground(
            isHomeVisible: isHomeVisible
        ) else { return }
        restoreBookSelection()

        // 이 작업은 `.task`와 달리 취소되지 않는다. 그 사이 홈이 가려졌거나 저장이 시작됐으면 `.task`가 다시 읽으므로 맡긴다.
        guard hiddenCount == homeHiddenCount,
              exitCount == navigationCoordinator.stepPopExitCount else { return }
        await viewModel.setupNotificationsForCurrentBook()

        guard hiddenCount == homeHiddenCount else { return }
        await pushUnfinishReading(for: overdueBooks, exitCount: exitCount)
    }

    /// 목록이 바뀌어도 보고 있던 책을 계속 보여 준다. 그 책이 없어졌으면 현재 책을 보여 준다.
    private func restoreBookSelection() {
        if let index = readingBooks.firstIndex(where: { $0.id == activeBookID }) {
            selectedBookIndex = index
        } else {
            initializeActiveBookID()
        }
        focusedCurrentBook = viewModel.currentBook
    }

    private func initializeActiveBookID() {
        activeBookID = viewModel.currentBook?.id
    }

    /// 기록하거나 등록해 현재 책이 바뀌었으면 그 책을 보여 주고, 아니면 보던 책에 머문다.
    /// 다른 책을 보다가 목표일이 지난 현재 책의 기간을 연장할 수 있어 계획이 바뀐 것도 본다.
    private func focusCurrentBookIfChanged() {
        let currentBook = viewModel.currentBook
        if currentBook?.id == focusedCurrentBook?.id,
           currentBook?.userSettings == focusedCurrentBook?.userSettings {
            restoreBookSelection()
        } else {
            initializeActiveBookID()
            focusedCurrentBook = currentBook
        }
    }

    @MainActor
    private func initializeHomeData() async {
        let exitCount = navigationCoordinator.stepPopExitCount
        await navigationCoordinator.waitForStepPopExitAction()

        await viewModel.loadBooks()
        await reassignReadingSchedules(exitCount: exitCount)
        // 그 사이 저장이 시작됐으면 새로 시작한 작업이 이어받는다. 저장 전 목록으로 알림을 다시 맞추지 않는다.
        guard exitCount == navigationCoordinator.stepPopExitCount else { return }

        trackScreen()
        focusCurrentBookIfChanged()
        await viewModel.setupNotificationsForCurrentBook()
    }
}

#if DEBUG
#Preview("읽는 책 있음") {
    MainHomeView(
        viewModel: PreviewSupport.makeMainHomeViewModel()
    )
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("읽는 책 없음 + 완독 있음") {
    MainHomeView(
        viewModel: PreviewSupport.makeMainHomeViewModel(
            readingBooks: [],
            completedBooks: [PreviewSupport.sampleCompletedBook]
        )
    )
    .environment(PreviewSupport.makeCoordinator())
}

#Preview("읽는 책/완독 모두 없음") {
    MainHomeView(
        viewModel: PreviewSupport.makeMainHomeViewModel(
            readingBooks: [],
            completedBooks: []
        )
    )
    .environment(PreviewSupport.makeCoordinator())
}
#endif
