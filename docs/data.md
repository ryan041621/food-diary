# 데이터 설계

Supabase PostgreSQL의 `food_diary` 스키마를 기준으로 합니다. 처음 읽을 때는 [방문 한 건의 관계도](ERD.md#방문-한-건이-연결하는-정보)부터 보고, 구체적인 제약과 열은 표 안의 링크로 확인하세요.

| 알고 싶은 내용 | 설계 문서 |
|---|---|
| 방문·메뉴·사진은 어떻게 연결되나? | [ERD · 핵심 흐름과 영역별 전체 외래키](ERD.md) |
| 어느 테이블에 저장되고 중복은 어떻게 막나? | [테이블 명세서 · 키, 제약, 인덱스, 트리거, RLS](TABLE_SPEC.md) |
| 열의 뜻, 타입, NULL 허용과 기본값은 무엇인가? | [데이터 사전 · 테이블 열과 뷰 출력](DATA_DICTIONARY.md) |
| 어떤 SQL이 바뀌었고 운영에 적용됐나? | [DB 변경 이력 · 적용 대기와 복구 안내](DB_CHANGELOG.md) |

## 기록 저장과 집계

1. [방문](TABLE_SPEC.md#visits)은 회원과 식당에 연결됩니다. 결제액 `paid_krw`는 한 방문에 한 번 기록하며 미입력(NULL)과 0원을 구분합니다. [홈의 월별 지출](../db/supabase-visits.sql)은 기록일 기준으로 리뷰가 없는 방문도 셉니다. [핵심 SQL](../db/core.sql)의 `monthly_spend` 뷰는 삭제되지 않은 리뷰가 있는 방문만 셉니다.
2. [리뷰](TABLE_SPEC.md#reviews)는 대표 메뉴 한 개, 음식 사진 한 장, 별점 1–5점을 사용합니다. 복합 외래키로 방문자·사진 소유자와 식당·메뉴의 일치를 보장합니다. [저장 함수](../db/visit-reviews.sql)는 방문을 잠그고 사진 검증, 요청 중복 검사, 리뷰와 XP 처리를 한 트랜잭션에서 수행합니다.
3. [방문 XP](TABLE_SPEC.md#visit_xp_slots)는 보상 기준일과 회원별로 최대 5회입니다. 현재 기본 40 XP, GPS 인증 추가 10 XP는 [초기 구현값](requirements.md)입니다. 지급 후 리뷰를 삭제해도 순번을 재사용하지 않습니다. 검토 중인 XP와 취소되지 않은 회수는 [제외 뷰](TABLE_SPEC.md#excluded_visit_xp)에서 확인합니다.
4. [메뉴 가격 이력](../db/menu-candidates.sql)은 제안 가격과 승인 결과·시각으로 조회합니다. [기여 XP](../db/contributions.sql)와 [기록 미션](../db/growth.sql)은 각각 별도 지급 내역을 둡니다. [지역 순위](../db/rankings.sql)는 방문 당시 지역과 유효한 공개 인증 기록을 사용합니다.
5. [식당 병합·이전](../db/store-history.sql)은 과거 방문의 식당 ID를 보존합니다. [영수증](../db/receipts.sql)은 방문당 현재 한 장, [메뉴판](../db/menu-boards.sql)은 제안당 최대 여섯 장입니다. 음식 사진과 서로 다른 접근 규칙을 적용합니다.

## 접근 통제

- [인증 사용자 확인](../db/supabase-visits.sql), 스키마·테이블·함수 권한, 행 수준 보안과 개별 RPC의 소유권·역할 검사를 함께 확인합니다. 비회원 검색, 본인 기록, 타인 공개 리뷰, 관리자 처리를 분리합니다. [운영 절차](rollout.md) · [인수 조건](acceptance.md)
- [탈퇴 접수](../db/withdrawal.sql)와 동시에 기존 세션의 접근을 막고 인증 계정·사진 정리 완료 시각을 따로 남깁니다. [사진 복구 절차](photo-recovery.md)에 따라 삭제·탈퇴 사진을 복구 대상에서 제외합니다. 1년 보관 기록은 [정기 삭제](../db/retention.sql)로 지웁니다(DEV-097). 실제 운영 복구 검증은 [출시 전 확인](../BACKLOG.md) 대상입니다.

## 문서 생성과 대조

Node.js 24와 저장소 의존성이 필요합니다. 저장소 루트에서 실행합니다.

```sh
node scripts/db-docs.mjs
node scripts/db-docs.mjs --check
```

- [생성기](../scripts/db-docs.mjs)는 메모리 안의 빈 PGlite에서 모의 인증 역할과 함수를 만들고 `core → rollout → guest-search → phase2 → photo-pilot → diary-update → nearby → review-tags` 순으로 로컬 SQL을 실행합니다. 운영 접속이나 키 설정이 필요 없습니다. 운영 적용에는 [운영 절차](rollout.md)를 따릅니다.
- `pg_catalog`에서 키와 열, 제약, 인덱스, 트리거, RLS 설정을 읽고 [한국어 용어 정의](../scripts/db-terms.mjs)를 결합합니다. 테이블·뷰·열이 추가되면 설명과 필요한 설치 순서를 먼저 갱신합니다. 변경 이력은 직접 작성합니다.
- `--check`는 파일을 쓰지 않고 생성 문서 3개의 내용, 용어 누락, 변경 이력의 SQL 파일 링크를 확인합니다. `npm test`에도 포함됩니다. RPC 내부 동작·권한의 적합성, 변경 사유, 운영 적용 여부는 별도 테스트와 기록으로 확인합니다.

## DEV-073 주변 식당

[nearby.sql](../db/nearby.sql)은 기존 영업 중 식당 중 최신 관리자 검토 이력과 현재 지역·좌표가 일치하는 국내 범위의 식당만 공개합니다. 식당 ID, 상호, 주소와 소수 넷째 자리로 반올림한 위·경도가 비회원에게도 공개됩니다. 이력, 사유, 검토자, 제안 좌표, 사용자 위치는 제외합니다. 원본 테이블 권한과 방문 인증의 원본 좌표는 유지합니다. 외부 검색 결과를 저장하지 않습니다.

## 리뷰 평가 태그

[운영 적용 상태](DB_CHANGELOG.md) · [DEV-092](../db/review-tags.sql)는 기존 `reviews.tags`에 선택값을 쓰고 `review_requests.initial_tags`에 최초 요청의 태그를 보관합니다. 이전 요청의 NULL은 빈 선택으로 처리합니다. 본인 방문 잠금과 기존 사진 검증·XP 지급을 같은 트랜잭션에서 실행합니다. 최초 등록 재시도는 수정한 태그를 덮어쓰지 않습니다. 수정 시 이전 별점·본문·태그를 비교하며 태그만 바꿔도 타인 접근과 충돌을 검사합니다. 공개 리뷰에만 태그를 노출하며 개인 즐겨찾기 태그와 별개입니다.

## 상태와 삭제 기준

[기능정의서](FUNCTION_SPEC.md#주요-상태-전이)에서 처리 권한과 선행 조건을 확인하고, 열의 타입·기본값은 [데이터 사전](DATA_DICTIONARY.md)에서 확인합니다.

| 기능·값 | 의미와 변경 시점 | 보존·이력 및 검증 |
|---|---|---|
| F-047 · [stores.state](DATA_DICTIONARY.md#stores) | `active` 영업 중에서 `merged` 대표 식당으로 병합, `moved` 새 주소로 이전, `closed` 폐업 중 하나로 변경 | [변경 SQL](../db/store-history.sql)이 기존 위치를 제거하고 [store_events](TABLE_SPEC.md#store_events)에 사유와 대상을 기록합니다. 이전 시 새 좌표를 추정하지 않습니다. |
| F-048 · [store_locations](TABLE_SPEC.md#store_locations) | 지도 참고점과 핀은 폼 입력입니다. 검토 확정 시 버전과 지역·좌표를 반영합니다. | [location_history](TABLE_SPEC.md#location_history)에서 근거를 확인합니다. 과거 방문의 지역을 일괄 변경하지 않습니다. |
| F-025 · [visits](TABLE_SPEC.md#visits) | 허용되는 일반 방문 삭제 시 행을 실제 제거합니다. | [삭제 SQL](../db/phase2.sql)은 기존 요청 키가 있으면 [deleted_keys](TABLE_SPEC.md#deleted_keys)에 남겨 재전송으로 인한 재생성을 막습니다. |
| F-031·032 · [reviews](DATA_DICTIONARY.md#reviews) | `private` 본인 전용, `public` 공개 대상. 삭제 처리 시 `deleted_at`을 기록합니다. | 숨김·차단도 별도 확인합니다. 접근 차단, 사진 파일 정리, 백업 제외를 구분합니다. [직접 URL 검사](../verify/photo-access.test.mjs) |
| F-004·052 · [withdrawals](DATA_DICTIONARY.md#withdrawals) | 접근 차단 후 외부 인증과 사진 정리의 완료 여부를 각각 확인합니다. | [복구 목록](TABLE_SPEC.md#recovery_manifest)과 [파기·복구 절차](photo-recovery.md)를 대조합니다. [보관 정책](SECURITY.md)은 승인 대기입니다. |

### 이관이 있을 때

필드마다 원본 열 → 목적 열, 변환·코드 대응, 필수·중복·길이 위반 건수, 정리 담당과 제외 사유를 기록합니다. 격리 환경에서 전후 행 수·합계·참조 누락과 복구를 검증하고 [변경 이력](DB_CHANGELOG.md)에 결과를 남깁니다. 기존 CSV 내보내기는 사진·메모가 제외돼 전체 백업이 될 수 없습니다. 이 기준으로 새 이관을 시작하거나 실제 회원 데이터를 문서에 첨부하지 않습니다.
