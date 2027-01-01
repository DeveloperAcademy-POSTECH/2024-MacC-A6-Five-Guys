# ADR-0011: iCloud Backup with CKSyncEngine

- Status: Accepted
- Date: 2027-01-01
- Owners: FiveGuyes team
- Related: [ADR-0003](adr-0003-reading-record-key-migration-policy.md), [ADR-0004](adr-0004-reading-record-timezone-forward-only-policy.md), GitHub #272, #260

## Decision

1. SwiftData 저장소는 그대로 두고, `CKSyncEngine`으로 책을 사용자의 개인 iCloud 데이터베이스에 따로 백업한다. SwiftData의 CloudKit 자동 동기화는 `cloudKitDatabase: .none`으로 끈다.
2. 책 한 권을 레코드 하나로 저장하고, 내용은 JSON 한 덩어리로 넣는다.
3. 충돌은 책 단위로, 마지막 사용자 수정이 늦은 쪽을 남긴다. 자동 재분배는 사용자 수정으로 보지 않는다.
4. 백업에 필요한 상태(수정 시각, 지운 책, 엔진 상태)는 SwiftData가 아니라 별도 파일에 둔다.
5. 무엇을 남기고 덮을지는 CloudKit을 모르는 코드가 정하고, CloudKit 호출은 한 파일에 둔다.

동작 규칙은 `services/icloud-backup/spec.md`를 본다.

## Context

책과 독서 기록이 기기에만 있어 앱을 지우거나 기기를 바꾸면 사라진다. 앱에는 서버와 계정이 없고, 팀이 운영할 서버도 두지 않는다.

지금의 SwiftData 모델은 `@Attribute(.unique)`와 기본값 없는 필수 속성을 써서 CloudKit 자동 동기화 조건에 맞지 않는다. iCloud 권한만 더하고 `.none`을 지정하지 않으면 앱이 시작할 때 종료되는 것도 시험 앱에서 확인했다.

## Options considered

| 안 | 내용 | 판단 |
|---|---|---|
| A. SwiftData 자동 동기화 | 모델을 CloudKit 조건에 맞게 바꾸고 맡긴다 | 모든 사용자의 저장소를 마이그레이션해야 하고, 중복 책 처리와 충돌 규칙을 정할 수 없다 |
| B. iCloud Drive에 파일 백업 | 전체를 파일 하나로 올린다 | 두 기기가 쓰면 파일 전체가 덮인다 |
| C. CloudKit API 직접 호출 | 변경 토큰, 재시도, 구독을 직접 만든다 | `CKSyncEngine`이 이미 하는 일이다 |
| D. `CKSyncEngine` | 전송 시점, 재시도, 구독은 엔진에 맡기고 내용과 충돌만 정한다 | 채택. iOS 17부터 쓸 수 있어 최소 버전과 맞는다 |

## Rationale

- 기존 저장소를 건드리지 않으므로 백업에 문제가 생겨도 기기의 기록은 안전하다. 백업만 끌 수 있다.
- 기록을 날짜별로 합치지 않는다. 남은 목표 쪽수가 책 전체의 계획에서 나오므로, 날짜별로 합치면 어느 기기에도 없던 계획이 만들어진다.
- 앱을 열기만 해도 자동 재분배가 저장된다. 이를 수정으로 치면 오래 안 쓴 기기를 여는 순간 다른 기기의 새 기록을 덮는다.
- 배포한 CloudKit 스키마의 필드는 지울 수 없다. JSON에 넣으면 도서 정보의 출처가 바뀌어 저장할 수 없게 되어도(#260) 스키마를 바꾸지 않는다.
- 판단하는 코드가 CloudKit을 모르면 충돌, 계정 변경, 두 기기 상황을 실제 iCloud 없이 테스트할 수 있다.

## Consequences

- 같은 책을 두 기기에서 오프라인으로 기록하면 먼저 고친 기기의 기록은 사라진다.
- 수정 시각은 기기 시계를 따른다. 시계가 틀린 기기의 수정이 이기거나 질 수 있다.
- 로그아웃한 동안 다른 기기에서 지운 책은 다시 로그인하면 되살아날 수 있다. 책을 잃는 쪽보다 낫다고 보았다.
- 책을 저장하는 메서드를 `BookRepo`에 더하면 `BackupTrackingBookRepo`에서도 백업에 알려야 한다.
- 자동 동기화하는 엔진은 푸시를 받은 뒤에만 서버에 묻고, 충돌로 실패한 뒤에는 다음 전송을 1분 넘게 미뤘다(iOS 27 실기기). 앱을 열 때와 충돌했을 때는 `automaticallySync`를 끈 엔진으로 잠시 바꿔 바로 주고받는다.
- 앱 ID에 iCloud와 푸시 알림 권한이 필요하다. 출시 전에 CloudKit 스키마를 Production에 배포해야 한다.

## References

- Apple, [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5)
- Apple, [Syncing model data across a person's devices](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) — SwiftData 자동 동기화의 모델 조건
- Apple, [Deploying an iCloud Container's Schema](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema)
