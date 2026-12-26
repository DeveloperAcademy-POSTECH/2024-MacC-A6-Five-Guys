# 네트워크 모듈 (FGNetwork)

외부 HTTP API를 호출하는 공통 코드. `FiveGuyes/Packages/FGNetwork`의 로컬 Swift Package이고, import 허용 범위는 `services/_common/architecture.md`의 Local Packages 절을 따른다. 타입과 오류 종류는 소스의 `///` 주석을 본다. 이 문서에는 코드만 보고 알기 어려운 규칙과 이유를 적는다.

## 1. 원칙

- **앱을 모른다.** Foundation만 import한다. 특정 API(카카오, 국립중앙도서관 등)에 대한 지식은 앱의 Platform과 `services/<서비스>/`에 둔다.
- **Swift 6 언어 모드, 모든 공개 타입은 `Sendable`.** 가변 전역 상태와 싱글턴을 두지 않는다. `Bundle`처럼 Sendable이 아닌 Foundation 타입은 보관하지 않는다.
- **오류는 typed throws.** HTTP 호출은 `HTTPClientError`, 키 조회는 `APIKeyError`만 던진다. `URLRequest` 같은 URLSession 쪽 타입은 공개 API에 드러내지 않는다.
- **취소에 협조한다.** 호출한 Task가 취소되면 진행 중인 요청을 취소하고 `cancelled`로 끝낸다.

## 2. 규칙과 이유

- 쿼리의 이름과 값은 `+`·`&`·`=`까지 퍼센트 인코딩한다. 서버가 `+`를 공백으로 읽으므로 그대로 두면 검색어 "C++"가 "C"로 바뀐다. URL에 이미 있던 쿼리는 인코딩된 그대로 두고 그 뒤에 붙인다.
- 기본 세션은 `.shared`가 아니라 `ephemeral`이다. 캐시를 쓰지 않고, 쿠키·자격증명을 디스크에 남기지 않으며, 데이터가 오지 않을 때 15초만 기다린다(`.shared`는 60초). 요청별로 다른 값이 필요하면 `HTTPRequest.timeout`으로 재정의한다.
- `send`는 상태 코드를 검사하지 않는다. 2xx 검사와 디코딩은 `request(_:)`가 한다. 디코더는 기본 `JSONDecoder`로 고정이고, 키 이름이나 날짜 해석은 DTO에서 처리한다.
- xcconfig 값이 비었거나 `$(…)`로 치환되지 않은 채 남으면 키가 없는 것으로 본다. 그래서 `Config.xcconfig.example`의 값은 비워 둔다. `YOUR_...` 같은 가짜 값은 실제 키로 통과한다.
- 키 값은 로그와 오류에 남기지 않는다. 이름만 담는다.
- 패키지는 테스트 대역을 제공하지 않는다. 테스트와 Preview는 `HTTPClient`를 채택한 대역을 만든다.

## 3. 앱에서 쓰는 방법

```
App/AppDependencies
  └── URLSessionHTTPClient 1개, BundleAPIKeyStore 1개를 만들어 Platform provider들에 주입

Platform/<연동>/<출처>/
  ├── <출처><동작>Endpoint     Endpoint 채택. 키·파라미터 → HTTPRequest
  ├── <출처>DTO               Response + Domain 엔티티 변환. 외부 형식 해석은 여기서 끝낸다
  └── <출처>Provider          Domain의 ...Providing 채택. 키 꺼내기 → client.request → 오류 변환
```

- provider마다 `HTTPClient`를 새로 만들지 않는다. 세션을 공유해야 연결이 재사용된다.
- provider는 `HTTPClientError`와 `APIKeyError`를 Domain 오류로 바꾼다. Domain은 이 패키지의 타입을 모른다.
- provider 테스트는 `HTTPClient` 대역을 주입하고 요청 내용과 DTO 변환만 검증한다.
- 재시도, 로깅, 토큰 갱신이 필요해지면 `HTTPClient`를 감싸는 데코레이터로 추가하고 `URLSessionHTTPClient`는 손대지 않는다.
