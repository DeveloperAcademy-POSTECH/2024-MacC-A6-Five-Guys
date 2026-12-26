# Code

Swift 코드를 쓸 때의 관례 중 lint(`FiveGuyes/.swiftlint.yml`)가 잡지 못하는 것만 적는다.

- **import**: 공식 프레임워크 블록, 한 줄 띄고 외부 프레임워크 블록(로컬 패키지 포함). `@testable import FiveGuyes`는 첫 블록에 둔다. 패키지 테스트(`FiveGuyes/Packages/*/Tests`)는 한 블록으로 둔다.
- **주석**: 타입에는 역할 한 줄, 메서드에는 코드로 안 보이는 전제·예외·이유만 `///`로 쓴다.
- **파일**: 주요 타입 하나에 파일 하나. 앱 소스의 헤더 주석은 Xcode 기본 형식을 따른다.
- **테스트 대역**: `...Stub`(고정 응답), `...Spy`(호출 기록). 공통 픽스처는 `*TestSupport.swift`에 둔다.
- **테스트 이름**: 기능 요구사항을 검증하면 `spec.md`의 요구사항 ID를 넣는다. 예: `notiSetting_c6_returnWithNotDetermined_hidesBanner`.
- **테스트 범위**: 동작 기준이 있는 코드(계산기, 정책, UseCase, ViewModel 상태 전이)를 바꾸면 테스트를 같이 바꾼다.
