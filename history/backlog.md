# Backlog

문서(SoT)와 다른 코드 중 아직 착수하지 않은 것. 해결 방법은 착수할 때 정한다.

- 문서와 다른 코드를 발견하면 한 줄 추가한다. 이미 GitHub 이슈가 있는 버그는 이슈로만 관리하므로, 버그를 고치기 전에는 열린 이슈도 확인한다.
- 착수하면 GitHub 이슈를 만들고 이슈 열에 번호를 적는다.
- 고치면 줄을 지운다.

경로는 `FiveGuyes/FiveGuyes/Sources/` 기준이다.

| 위반 | 어긋난 규칙 (문서:절) | 위치 | 이슈 |
|---|---|---|---|
| Presentation의 `NavigationCoordinator`가 `AppDependencies`를 보유하고 화면과 ViewModel을 만든다. architecture의 `ScreenFactory`는 아직 없다 | architecture Dependency Direction: 다이어그램에 없는 방향의 참조는 허용하지 않는다<br>architecture Presentation: `NavigationCoordinator`는 화면 이동 상태만 관리하고 의존성을 갖지 않는다 | `Presentation/ViewModel/NavigationCoordinator.swift:174,189,354`, `App/NavigationRootView.swift:16,23,25` | |
| `Presentation/Preview/PreviewSupport.swift`가 App의 `AppDependencies`를 만든다 | architecture Dependency Direction: 다이어그램에 없는 방향의 참조는 허용하지 않는다 | `Presentation/Preview/PreviewSupport.swift:14-28` | |
| View가 Platform의 `Tracking`을 직접 호출한다 | architecture Dependency Direction: layer를 넘어 기능(UseCase, Repository, Service)에 의존할 때는 Domain의 protocol을 거친다 | `MainHomeView.swift:341,343`, `MultiBookProgressView.swift:55`, `DailyProgressView.swift:114`, `BookSearchView.swift:66`, `BookPageSettingView.swift:136`, `ReadingDateSettingView.swift:62`, `FinishGoalView.swift:160` (모두 `Presentation/View/` 아래) | |
| Domain이 Data의 저장 모델을 만든다 | architecture Dependency Direction: Data·Platform의 외부 표현 타입(저장 모델, API DTO)은 그 layer 밖으로 노출하지 않는다 | `Domain/Entity/Extension/FGUserBook+toUserBookV2.swift:9-64` | |
| Shared가 Domain의 `ReadingDateKey`를 참조한다 | architecture Dependency Direction: 다이어그램에 없는 방향의 참조는 허용하지 않는다 | `Shared/Extensions/Foundation/Date+Extension.swift:56-57`, `Shared/Extensions/Foundation/String+Extension.swift:56-57` | |
| 조립 코드 밖에서 기본 인자나 전역 인스턴스로 구체 타입을 만든다 | architecture Dependency Direction: 구체 타입을 알고 생성·연결하는 곳은 조립 코드(App, `Presentation/Preview/`)뿐이다 | `Platform/Notification/NotificationManager.swift:16-18`, `Data/RepoImpl/SwiftDataBookRepo.swift:28-42`, `Domain/Service/ReadingDateProviding.swift:19` | |
| View 파일의 `#Preview`가 구체 타입(`DefaultReadingDateProvider`, `ReadingGoalMetricsUseCase`)을 만든다 | architecture Dependency Direction: 구체 타입을 알고 생성·연결하는 곳은 조립 코드(App, `Presentation/Preview/`)뿐이다 | `Presentation/View/` 아래 `FinishGoalView.swift:207,223`, `ReadingDateSettingView.swift:176`, `ReadingDateEditView.swift:360,368,389`, `CalendarGridView.swift:159,169`, `ReadingDatePickerView.swift:52,61`, `MultiBookProgressView.swift:131,142`, `ReadingBookProgressCell.swift:118`, `WeeklyProgressCalendar.swift:283`, `ReadingBooksCarousel.swift:37` | |
| Domain이 `os`를 import하고 `Bundle.main`을 쓴다 | architecture Domain: Foundation 외 프레임워크(`os` 포함)는 import하지 않는다<br>architecture Domain: 저장·네트워크·앱 환경 API는 Repository나 Service로 요구한다 | `Domain/Service/MigrationDiagnosticLogging.swift:9,28,31-34` | |
| 여러 Preview가 함께 쓰는 지원 코드가 `Presentation/Preview/` 밖에 있다 | architecture Presentation: 여러 Preview가 함께 쓰는 조립·대역·샘플 데이터는 `Presentation/Preview/`에 둔다 | `Presentation/View/Main/MainPreviewSupport.swift`, `Presentation/View/BookSetting/BookSettingPreviewSupport.swift`, `Presentation/View/Shared/Preview/PreviewBookFixtureFactory.swift`, `Domain/Entity/Extension/FGUserBook+PreviewDummy.swift` | |
| 테스트 전용 대역이 앱 타깃에 있다 | architecture Dependency Direction: 테스트 전용 대역은 테스트 타깃에 둔다 | `Data/RepoImpl/MockBookRepo.swift` | |
| ViewModel이 화면에 그릴 결과를 메서드 반환값으로 넘긴다 | architecture Presentation: 화면에 그릴 결과는 상태 프로퍼티로 드러낸다 | `MainHomeViewModel.today`, `.deleteBook`; `DailyProgressViewModel.today`, `.requestSubmit`; `BookSettingsManagerViewModel.today`; `BookSearchViewModel.completeSelection`; `ReadingDateEditViewModel.today`; `CompletionCelebrationViewModel.summary`; `ReadingDateSettingViewModel.dayCount`, `.pagesPerDay` | |
| 화면 이동용 반환값이 성공 여부나 행선지 enum이 아니다 | architecture Presentation: 이동 여부나 행선지에 판단이 필요하면 ViewModel이 메서드 반환값(성공 여부, 행선지 enum)으로 돌려준다 | `MainHomeViewModel.rescheduleOnAppOpen() -> [FGUserBook]`, `MainHomeViewModel.refreshAfterReturningToForeground(isHomeVisible:) -> [FGUserBook]?` | |
| ViewModel이 `...Using` 외의 의존성을 주입받는다 | architecture Presentation: ViewModel은 `...Using`만 주입받는다 | `Presentation/ViewModel/NotiSettingViewModel.swift:24-32` (`nowProvider`) | |
| 오늘·날짜 정규화 값이 `Date`로 오간다 | `services/_common/dates.md` 3장: 달력 날짜를 `Date`로 들지 않는다 | `Domain/Service/ReadingDateProviding.swift:13`, `Domain/Service/DayBoundaryProviding.swift:13`, `Shared/Extensions/Foundation/Date+Extension.swift:63` |  |
| 하루 경계에 맞추는 시(hour) 보정이 `DayBoundaryProviding` 밖에 있다 | `services/_common/dates.md` 3장: 하루 경계를 맞추려고 시(hour) 단위로 보정하는 코드를 다른 곳에 두지 않는다 | `Domain/Entity/FGUserBook.swift:141-150` (`readingState(on:boundaryStartHour:calendar:)`) |  |
| 서머타임 전환일에는 하루 경계가 04:00이 아니다. 1시간을 바꾸는 시간대라면 앞당기는 날은 05:00, 늦추는 날은 03:00에 날짜가 바뀐다 | `services/_common/dates.md` 2장: 하루 경계는 기기 시간대 04:00이다 | `Domain/Service/DayBoundaryProviding.swift`의 `adjustedDate(from:)` (경과 시간 4시간을 뺀다) | |
| 저장에 실패해도 메모리에서 바꾼 책 상태를 되돌리지 않는다. 완독 상태 저장이 실패한 뒤 앱을 끄지 않고 다시 완독 처리하면 `book_complete`가 빠진다 | `services/analytics/launch-and-ga.md` 완료 이벤트: `book_complete`는 완독 상태가 저장되면 남긴다 | `Data/RepoImpl/SwiftDataBookRepo.swift`의 `updateCompletionStatus` 등 저장 메서드 | |
| 완독하면 독서 알림을 모두 지우고, 홈에 돌아올 때까지 남은 읽는 책의 알림을 예약하지 않는다. 축하 화면에서 앱을 닫으면 다음에 열 때까지 알림이 없다 | `services/notification/spec.md` D10: 완독하면 알림을 다시 예약한다 | `Domain/UseCase/BookManagement/CompletionUseCases.swift:140`, `Presentation/ViewModel/DailyProgressViewModel.swift:88` | |
