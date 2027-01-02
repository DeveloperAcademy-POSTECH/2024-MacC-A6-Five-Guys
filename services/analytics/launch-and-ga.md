# Analytics (Firebase / GA)

앱 시작 시 Firebase 초기화와 GA 수집을 정하는 규칙과 앱이 남기는 이벤트, GA 확인 모드 사용법.

범위: GA 수집뿐 아니라 앱 시작 정책(`AppLaunchPolicy`) 전체를 다룬다. Firebase 초기화도 이 문서가 기준이다.

## 시작 동작

판단은 `FiveGuyes/FiveGuyes/Sources/App/AppLaunchPolicy.swift`의 `AppLaunchPolicy.decide(_:)`가 한다. `AppDelegate`는 환경 값을 모아 넘기고 결과대로 호출만 한다. 조합별 테스트는 `FiveGuyes/FiveGuyesTests/App/AppLaunchPolicyTests.swift`.

| 구성 | Firebase 초기화 | GA 수집 설정 |
|---|---|---|
| Release | 항상 | 건드리지 않음 (Info.plist 값 `YES`) |
| Debug + 테스트 호스트 실행 | 안 함 | 건드리지 않음 |
| Debug + plist 없음 | 안 함 | 건드리지 않음 |
| Debug + plist 있음 | 한다 | 확인 모드면 `true`, 아니면 `false` (매 실행 명시) |

- 테스트 호스트 감지: `ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil`. 값은 빈 문자열로 들어오므로 존재 여부만 본다.
- plist 감지: 번들에 `GoogleService-Info.plist` 파일이 있는지만 본다. 값이 틀린 plist는 `FirebaseApp.configure()`가 시작 중 크래시한다.
- `FIREBASE_ANALYTICS_COLLECTION_ENABLED`는 앱 타깃 빌드 설정(Debug `NO`, Release `YES`)을 `Info.plist`가 받는다. Firebase가 시작하자마자 보내는 자동 이벤트(`first_open` 등)까지 막기 위한 것이다. `Config.xcconfig`는 gitignore 대상이라 여기에 넣지 않는다.
- Crashlytics 수집은 앱 타깃 빌드 설정 `FIREBASE_CRASHLYTICS_COLLECTION_ENABLED`(Debug `NO`, Release `YES`)를 `Info.plist`의 `FirebaseCrashlyticsCollectionEnabled`가 받는다. Debug에서 난 크래시가 실서비스 집계에 섞이지 않게 한다. GA 확인 모드를 켜도 바뀌지 않는다.
- 추적 허용 창(ATT)을 띄우지 않고 광고 식별자(IDFA)도 수집하지 않는다. 1.6.0 이하에서 추적을 허용한 기기에서도 수집하지 않도록, Firebase Analytics는 IDFA 모듈이 없는 `FirebaseAnalyticsWithoutAdIdSupport` 제품으로 링크한다.
- 수집 설정은 앱을 다시 실행해도 유지되므로, 코드가 Debug 실행마다 `true`/`false`를 명시한다.

## 앱이 남기는 이벤트

### 완료 이벤트

저장에 성공한 뒤 UseCase가 `AnalyticsEventLogging`으로 남긴다. 저장에 실패하거나 거절된 입력은 남기지 않는다. `book_complete`는 완독 상태가 저장되면 남긴다. 이어지는 종료일 저장이 실패해도 완독으로 센다.

| 이벤트 | 남기는 때 | 매개변수 |
|---|---|---|
| `book_register` | 책을 등록했다 | `isbn13`, `planned_pages` 읽기로 한 쪽수, `planned_days` 읽기로 한 날수(쉬는 날 제외) |
| `reading_record` | 오늘 읽은 쪽을 저장했다. 같은 날 고쳐도 매번 남긴다 | `pages_advanced` 직전 기록보다 더 읽은 쪽수. 낮춰 고치면 0 |
| `book_complete` | 읽던 책을 완독 처리했다. 책마다 한 번 | `isbn13`, `completion_type` 마지막 쪽까지 읽었으면 `finished`, 아니면 `ended_early`. `planned_pages` 완독할 때의 계획 쪽수(등록 뒤 목표를 바꾸면 `book_register`와 다르다). `reading_days` 읽은 쪽이 기록된 날수(완독 축하 화면의 날수와 같은 기준. 전날과 같은 쪽을 기록한 날도 센다) |

- 이벤트 정의는 `Domain/Service/AnalyticsEventLogging.swift`, GA 이름과 매개변수 변환은 `Platform/Analytics/FirebaseAnalyticsEventLogger.swift`에 있다.
- 책은 `isbn13`으로만 구분한다. ISBN이 없는 책이면 이 매개변수를 넣지 않는다. 책 제목, 저자, 검색어, 소감은 보내지 않는다.
- 매개변수를 GA 보고서에서 보려면 GA 관리 화면의 맞춤 정의에 등록해야 한다. 이벤트 횟수는 등록하지 않아도 보인다.

### 관찰 이벤트

사용자가 한 행동이 아니라 앱이 만난 상황을 센다. 드문 상황이 실제로 얼마나 생기는지 보려는 것이다.

| 이벤트 | 남기는 때 | 매개변수 |
|---|---|---|
| `today_held` | 기기 날짜가 앱이 이미 지낸 날보다 앞으로 돌아가, 오늘을 그 지낸 날로 붙잡았다([ADR-0012](../../history/decisions/adr-0012-today-never-goes-back.md)). 기기 날짜와 붙잡은 날의 짝이 직전에 남긴 것과 같으면 다시 남기지 않는다 | `days_held` 돌아간 날수(1 또는 2) |

- `today_held`는 `DefaultReadingDateProvider`가 남긴다. 시간대 이름, 위치, 책 정보는 보내지 않는다.
- 서쪽으로 시간대를 옮겼거나 기기 날짜를 하루 이틀 앞으로 돌렸다 되돌린 경우에 남는다. 사흘 이상 돌아가면 붙잡지 않으므로 남지 않는다.

### 화면 조회

`Platform/Analytics/Tracking.swift`의 화면 이름을 `screen_view`로 남긴다. Firebase의 자동 화면 보고는 `Info.plist`의 `FirebaseAutomaticScreenReportingEnabled`로 껐다.

화면 이름을 `screen_name`과 `screen_class`에 똑같이 넣는다. `screen_class`를 비우면 Firebase가 SwiftUI 창의 타입 이름으로 채우는데, iOS 27에서는 그 이름이 GA 한도인 100자를 넘어 `screen_name`까지 함께 버려진다(SDK 11.5.0과 13.3.0에서 확인).

## 개인정보 처리방침과 매니페스트

- 설정 화면 맨 아래의 "개인정보 처리방침"을 누르면 브라우저에서 https://zaehorang.github.io/read-a-bite/privacy/ 를 연다. App Store Connect에도 1.7.0부터 이 주소를 넣는다. 페이지 원본은 `zaehorang/read-a-bite` 저장소에 있다.
- 이벤트, 매개변수, iCloud에 저장하는 내용을 바꾸면 출시할 때 이 방침과 App Store Connect의 개인정보 답변도 맞춘다.
- 앱 코드가 쓰는 [사유가 필요한 API](https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest)는 `FiveGuyes/FiveGuyes/PrivacyInfo.xcprivacy`에 적는다. 지금은 `UserDefaults` 하나다. 이 파일은 앱 코드가 직접 쓰는 것만 다루고, SDK가 쓰는 것은 적지 않는다. Firebase SDK 중에는 자체 매니페스트가 있는 것도 있지만 [GA SDK에는 없다](https://support.google.com/analytics/answer/10285841).
- 앱이 직접 보내는 GA 이벤트는 같은 파일의 수집 항목에 적는다. 화면 조회와 완료 이벤트는 "제품 상호작용", 관찰 이벤트(`today_held`)는 "기타 진단 데이터"다. 둘 다 분석 목적이고, 사용자와 연결되며, 추적에는 쓰지 않는다.
- "연결됨"으로 적는 이유: GA가 이벤트마다 앱 설치별 식별자를 붙이는데, Apple은 [기기를 통한 연결도 사용자와 연결된 것](https://developer.apple.com/app-store/app-privacy-details/#linked-data)으로 본다.
- App Store Connect의 개인정보 답변에서도 두 항목을 같은 값(분석 목적, 연결됨, 추적 안 함)으로 답한다.

## 진짜 plist가 필요할 때

plist 없이도 Debug 앱 실행과 테스트가 가능하다. Firebase 동작을 실제로 확인할 때만 넣는다. 넣는 방법은 `handbook/where/setup.md`를 본다.

## GA 확인 모드 켜기/끄기

Debug에서 GA 수집과 DebugView 표시를 켜는 스위치는 공유 스킴의 실행 인자 `-FIRDebugEnabled`다. 인자가 있으면 수집을 켜고, 없으면 끈다.

- 파일: `FiveGuyes/FiveGuyes.xcodeproj/xcshareddata/xcschemes/FiveGuyes.xcscheme`의 `LaunchAction > CommandLineArguments`
- 켜기: `-FIRDebugEnabled`의 `isEnabled`를 `"YES"`로 바꾼다.
- 끄기: `"NO"`로 되돌린다.
- 이 변경은 개인 확인용이다. **커밋하지 않는다.** 공유 스킴이라 `git status`에 변경으로 보이므로 커밋 전에 `"NO"`로 되돌린다.
- 진짜 plist가 있어야 실제로 이벤트가 나간다. 확인 중 이벤트는 실서비스 GA 속성으로 전송되며 DebugView 이벤트로 표시된다.
- 테스트는 이 인자와 상관없이 Firebase를 실행하지 않는다. Release는 항상 수집한다.

### DebugView 모드가 기기에 남는 경우

Firebase는 디버그 모드를 기기(시뮬레이터)에 저장한다. `-FIRDebugEnabled` 또는 `-FIRAnalyticsDebugEnabled`로 한 번 실행하면 이후 인자 없이 실행해도 `Debug mode is on`이 남는다(SDK 11.5.0 확인). 수집 자체는 코드가 매 실행마다 끄므로 데이터는 나가지 않는다. 확인이 끝난 뒤 디버그 모드를 해제하려면 `-FIRDebugDisabled` 인자로 한 번 실행한다(`-FIRAnalyticsDebugDisabled`는 효과 없음).

상세 로그만 보고 싶으면 `-FIRAnalyticsVerboseLoggingEnabled`를 쓴다.
