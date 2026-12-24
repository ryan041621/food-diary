# 푸드다이어리 시스템 구성

[화면 흐름](ui-ux.md) · [API 목록](api.md#운영-worker-api-목록) · [DB 관계도](ERD.md) · [권한표](PERMISSIONS.md) · [변경 이력](CHANGELOG.md)

## 운영 웹의 구성

스마트폰과 PC가 같은 Flutter 웹 앱을 사용합니다. 브라우저는 로그인할 때 Supabase Auth와 직접 통신하고, 방문이나 리뷰를 저장할 때는 푸드다이어리의 Cloudflare Worker를 호출합니다.

```mermaid
flowchart TD
    assets["Cloudflare 정적 파일"] -->|웹 앱 전달| app["브라우저의 Flutter Web"]
    app -->|회원 가입과 로그인| auth["Supabase Auth"]
    app -->|설정 조회와 /v1 요청| api["Cloudflare Worker"]
    api -->|사진 업로드 사용자 확인| auth
    api -->|PostgREST 함수 호출| rpc["Supabase의 PostgreSQL 함수"]
    rpc --> data["회원 · 식당 · 방문 · 리뷰 · XP"]
    rpc --> pilot["비공개 사진 시범 테이블"]
    api -->|한도 예약 후 검색어 전송| search["네이버 지역 검색"]
    api -->|세션 확인 후 상호·동네 전송| mois["공공데이터 일반음식점"]
    app -->|지도 프레임| maps["네이버 지도 SDK"]
```

| 영역 | 코드와 책임 |
|---|---|
| 정적 파일과 경로 | [배포 설정](../wrangler.flutter.jsonc)이 `app/build/web`을 제공하고 `/v1/*`, `/visit-check`, `/visit-check/*`는 Worker에서 먼저 처리합니다. 메뉴판 글자 인식 실행기와 모델(`/ocr/ort/*`, `/ocr/models/*`, 약 33MB)은 Worker 스크립트 한도 때문에 [정적 자산](../scripts/fetch_ocr_assets.mjs)으로 올리며 같은 주소에서 받습니다. |
| 로그인과 앱 | [DiaryApi](../app/lib/diary_api.dart)가 `GET /visit-check/config`로 공개 설정을 읽고 로그인합니다. [홈](../app/lib/hosted_visits.dart)이 방문 입력과 최근 기록을 연결합니다. |
| 서비스 API | [운영 Worker](../worker/supabase.mjs)가 요청 형식·헤더를 검사하고 경로에 따라 DB 함수나 별도 서비스로 전달합니다. [오류 코드](ERROR_CODES.md)를 참고합니다. |
| 인증과 데이터 | PostgREST가 토큰을 검증합니다. [인증 사용자 확인](../db/supabase-visits.sql)과 각 함수가 탈퇴, 소유권, 역할 및 중복 처리를 검사합니다. [실제 테이블](TABLE_SPEC.md)은 `food_diary` 스키마에 있습니다. |
| 사진 | [사진 처리](../worker/food-photos.mjs)와 [사진 시범 SQL](../db/photo-pilot.sql)이 검증한 이미지 데이터를 비공개로 관리합니다. R2 전환과 간판 증거 제출은 [별도 조건](rollout.md#사진-리뷰-시범-적용--2026-12-13)이 있습니다. |
| 외부 검색·지도 | [검색 Worker](../worker/naver.mjs)가 외부 검색을 중계합니다. [웹 지도 프레임](../app/web/naver-map.html)은 브라우저에서 지도를 그립니다. [비용과 한도](COST.md)를 별도로 관리합니다. |

## 예시로 보는 방문 저장

로그인한 회원이 한 식당에서 18,000원을 결제한 가상 사례입니다. 앱은 요청 본문의 `paidKrw`에 정수 `18000`을 넣고 Worker는 이를 DB 함수의 `paid_krw_input`으로 전달합니다. 앱이 보내는 HTTP 요청과 DB 함수 호출은 서로 다른 단계입니다.

```mermaid
sequenceDiagram
    participant A as Flutter 앱
    participant W as Worker
    participant D as Supabase RPC
    A->>W: POST /v1/visits + 인증 헤더 + Idempotency-Key
    W->>W: 식당 ID, 기록일, 결제액과 요청 키 확인
    W->>D: food_diary_create_visit
    D->>D: 회원과 요청 키 확인 후 방문 저장 또는 기존 결과 조회
    D-->>W: 방문 ID와 저장 결과
    W-->>A: HTTP 201과 JSON
    A->>W: GET /v1/visits
    W->>D: food_diary_recent_visits
    D-->>W: 최근 방문과 월 지출
    W-->>A: HTTP 200과 JSON
```

- 응답이 끊기면 같은 입력과 같은 요청 키로 재시도합니다. 같은 키에 다른 입력을 보내면 충돌할 수 있습니다. [요청 예시](api.md#처음-읽는-예시--최근-방문-조회)
- 메뉴 두 개에 리뷰를 각각 써도 결제액은 방문 한 건에 남습니다. [리뷰](../db/visit-reviews.sql)는 사진을 먼저 업로드한 뒤 별도 요청으로 저장합니다. [지출과 XP 집계](data.md#기록-저장과-집계)
- [GPS 인증](../db/verification.sql)은 선택입니다. 리뷰 저장 후 인증만 실패하면 인증 단계만 다시 시도합니다. 평가 태그의 [운영 SQL 적용 기록](DB_CHANGELOG.md)과 [실기기 확인 결과](acceptance.md#qa-125-tc04)를 구분합니다.

## 위치가 전달되는 경로

| 사용자가 한 일 | 처리 위치와 전달 정보 |
|---|---|
| 내 주변 식당 찾기 | `GET /v1/search/map-stores`에서 검토된 식당 목록을 받아 기기에서 거리와 반경을 계산합니다. 이 요청에는 사용자 좌표를 넣지 않습니다. |
| 공공데이터 일반음식점 | `GET /v1/search/public-restaurants`로 회원 세션 확인 후 상호·동네를 행정안전부 API에 보냅니다. 결과는 등록 신청 양식에 채웁니다. [API](api.md#공공데이터-일반음식점-검색) |
| 네이버 지역 검색 | `GET /v1/search/naver`로 검색어를 보냅니다. 검색 결과는 별도 화면에서 대조하고 직접 확인한 정보를 등록합니다. [외부 자동 입력 검토](../BACKLOG.md#외부-검색-결과-자동-입력-검토) |
| 식당 위치 검토 | [핀 선택](../app/lib/store_map_picker.dart)은 검토할 식당의 좌표를 정합니다. 권한을 가진 검토자가 확정하면 위치와 [검토 이력](../db/location-review.sql)이 기록됩니다. |
| 현장 방문 인증 | 촬영 동의 후 좌표·정확도를 서버에 보내 판정합니다. [보안 문서](SECURITY.md)에서 위치와 로그의 취급 범위를 확인합니다. |

## 안드로이드 설치형 앱

DEV-099 · 스토어에는 올리지 않은 시험 설치용입니다. [같은 화면 코드](../app/lib)를 [안드로이드 프로젝트](../app/android)로 빌드하고 운영 Worker와 Supabase Auth를 그대로 호출합니다. 기기 기능만 웹과 다릅니다. [확인 결과](acceptance.md#android-설치형-앱)

| 기능 | 웹 | 안드로이드 앱 |
|---|---|---|
| 촬영 | 브라우저 카메라 | [기기 카메라 앱](../app/lib/capture_stub.dart). 원본은 변환 후 앱 임시 폴더에서 삭제 |
| 위치 | 브라우저 위치 | [기기 위치](../app/lib/store_position_stub.dart). 사용할 때만 권한 요청 |
| 지도 | 격리한 iframe의 naver-map.html | [WebView](../app/lib/naver_frame_stub.dart)에서 운영 주소의 같은 페이지를 같은 방식으로 격리 |
| 메뉴판 글자 인식 | 브라우저의 Web Worker | [별도 프로세스의 보이지 않는 WebView](../app/android/app/src/main/kotlin/io/github/ryan041621/food_diary/MenuBoard.kt)에서 운영 주소의 같은 인식 도구를 실행 |
| 외부 링크 | 새 탭 | [네이버 지도 앱 또는 브라우저](../app/lib/external_stub.dart) |
| CSV | 내려받기 | [저장할 위치 선택 창](../app/android/app/src/main/kotlin/io/github/ryan041621/food_diary/MainActivity.kt) |

## 개발과 운영의 차이

`npm run dev`의 [로컬 API](../worker/local-api.mjs)와 [로컬 DB](../worker/local-db.mjs)는 개발용입니다. 자동 검사에서는 빈 PGlite, 모의 계정 및 Worker를 사용합니다. 운영 반영은 [배포 기록](../PROGRESS.md), [DB 적용 상태](DB_CHANGELOG.md), [실기기 검증](../BACKLOG.md#2-sql-및-휴대폰-확인-대기)을 따로 확인합니다.

## 물리 배포와 신뢰 경계

| 경계 | 배포 단위·저장 위치 | 확인 기준 |
|---|---|---|
| 회원 기기 | 웹 브라우저의 Flutter, 탭별 [방문 초안](../app/lib/visit_draft.dart) | 식당·날짜·금액·재시도 정보만 사용. 탭이나 화면 숨김을 서버 권한으로 쓰지 않습니다. |
| 공개 진입점 | Cloudflare의 동일 배포에서 정적 웹과 Worker 경로 처리 | 앱과 API 버전을 [배포 이력](CHANGELOG.md)에 남깁니다. 서버 전용 키는 Worker에서 관리합니다. |
| 인증·영속 저장 | Supabase의 Auth와 PostgREST·PostgreSQL. 시범 사진도 DB에 저장 | [접근 권한](PERMISSIONS.md), [운영 SQL](DB_CHANGELOG.md), [백업 검증](photo-recovery.md)을 구분합니다. |
| 외부 제공자 | NAVER API HUB는 Worker 경유, Dynamic Map은 기기에서 직접 로드 | 공개 지도 식별자와 서버 검색 인증을 분리합니다. [비용·제한](COST.md)을 확인합니다. |

관리형 서비스의 실제 서버 수·리전별 이중화는 저장소만으로 확정할 수 없습니다. Supabase 자동 백업은 Free 플랜이라 없으며, [논리 백업과 격리 복원](photo-recovery.md#운영-db-논리-백업과-격리-복원)으로 대신합니다. 화면 요청과 별도로 수행하는 [사진 정리](../worker/photo-cleanup.mjs)는 운영 예약을 확인하기 전까지 자동 완료로 간주하지 않습니다.

## 외부 연동과 실패 처리

| 호출 시점·방향 | 입력 → 결과 | 인증·오류·재시도 |
|---|---|---|
| 가입·로그인 때 브라우저 → Auth | 이메일·인증 정보 또는 소셜 콜백 → 세션 | 공개 설정으로 초기화. 취소·중복 콜백·가입 응답 유실은 [로그인 절차](api.md#웹-소셜-로그인)와 수신함 확인. 소셜 설정 대기 |
| 다시 열 때·만료 1분 전·401 응답 때 앱 → Auth | 갱신 토큰 → 새 접근·갱신 토큰 | 동시 요청은 한 번만 갱신. 연결 오류·5xx는 로그인을 유지하고 재시도, 4xx는 만료로 처리. 로그아웃 때 해당 세션 폐기(DEV-101) |
| 기록 조회·저장 때 브라우저 → Worker → PostgREST | [메서드별 JSON 계약](../api/openapi.json) → 본인 데이터 또는 오류 | 회원 토큰과 SQL 권한 검증. 방문 저장 응답 유실 시 동일 요청 키 재사용. 버전 충돌은 재조회 |
| 매일 04:30(한국 시간) DB 내부 예약(pg_cron) | [1년 보관 기록 삭제](../db/retention.sql). 외부로 보내는 정보 없음 | 실패하면 전체 취소되고 다음 날 다시 실행(DEV-097, 2026-12-22 운영 적용) |
| 별도 지역 검색 때 Worker → 한도 예약 → NAVER API HUB | 검색어 문자열 → 최대 5개 결과. [반환 필드](api.md#네이버-지역-검색) | [구현](../worker/naver.mjs)에서 예약 3초, 검색 4초 제한. 자동 재시도 0회. 429 한도·503 장애는 자체 검색 유지 |
| 지도 표시 때 브라우저 → 지도 SDK | 표시할 좌표·번호 → 지도, 선택 이벤트 | 허용 웹 주소와 지도 ID 사용. 실패 시 목록 또는 수동 좌표 입력. [지도 QA](acceptance.md#지도에서-식당-위치-선택) |
| 업로드 때 브라우저 → Worker → 시범 저장소 | 사진 ID·이미지 → 비공개 사진 참조 | 토큰과 소유권 확인. 리뷰 저장 후 인증만 실패하면 사진과 리뷰를 재등록하지 않습니다. [인증 계약](api.md#웹-방문-인증) |

실패는 [오류 코드](ERROR_CODES.md)와 요청 ID로 대조합니다. [로그 정책](SECURITY.md)에 따라 토큰·정확한 위치·사진 URL·결제액을 증거에 남기지 않습니다. 플랫폼 로그 보관과 실제 접근 권한은 [확인 대기](../BACKLOG.md)입니다.
