# 푸드다이어리 데이터 사전

[설계 안내](data.md) · [관계도](ERD.md) · [테이블 명세](TABLE_SPEC.md) · [데이터 사전](DATA_DICTIONARY.md) · [변경 이력과 운영 상태](DB_CHANGELOG.md)

저장소 SQL을 빈 로컬 DB에 적용한 `food_diary` 스키마입니다. 테이블 44개(열 265개), 외래키 69개, 뷰 5개(출력 열 13개)를 포함합니다.

> 운영 적용 대기분까지 포함합니다. 실제 반영 여부는 [변경 이력](DB_CHANGELOG.md)에서 확인하세요. [생성기](../scripts/db-docs.mjs)와 [용어 정의](../scripts/db-terms.mjs)를 수정한 뒤 `node scripts/db-docs.mjs`로 갱신합니다.

## 표기 기준

`NOT NULL`은 DB가 빈 값(NULL)을 거부하는 열입니다. 기본값이 있으면 입력을 생략할 수 있습니다. `NULL 허용`은 DB 열 기준이며 API 입력 조건과 다를 수 있습니다. 뷰는 조회 결과이므로 입력 제약을 표기하지 않습니다.

PK는 기본키, FK는 외래키, UQ는 유일 제약에 참여하는 열입니다. 복합키의 조합과 조건부 인덱스는 테이블명을 눌러 확인합니다. 시간대가 있는 시각은 `timestamp with time zone`으로 표시합니다. 금액은 원, 경험치는 XP 단위입니다.

사진·좌표·인증·개인 기록은 의미와 형식만 설명합니다. 실제 데이터와 운영 설정값은 싣지 않습니다.

## 회원과 계정

### members

[members](TABLE_SPEC.md#members) · 회원별 프로필

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 회원 ID · 인증 사용자의 UUID |
| `nickname` | `text` | NOT NULL | — | — | 표시 닉네임 |
| `profile_completed` | `boolean` | NOT NULL | `false` | — | 프로필 설정 완료 여부 |
| `favorite_food` | `text` | NULL 허용 | — | — | 선호 음식 |
| `activity_region` | `text` | NULL 허용 | — | — | 활동 지역 표시명 |
| `region_id` | `uuid` | NULL 허용 | — | — | 프로필에 선택한 지역 ID |

### staff

[staff](TABLE_SPEC.md#staff) · 운영자별 권한

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 운영자 회원 ID |
| `role` | `text` | NOT NULL | — | — | 감사 또는 조치 역할 |

### withdrawal_challenges

[withdrawal_challenges](TABLE_SPEC.md#withdrawal_challenges) · 회원별 탈퇴 재인증 요청

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK | 탈퇴 신청자 ID |
| `challenge` | `uuid` | NOT NULL | `gen_random_uuid()` | — | 재인증 확인용 난수 |
| `session_hash` | `bytea` | NOT NULL | — | — | 인증 세션의 해시 |
| `issued_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 발급 시각 |

### withdrawals

[withdrawals](TABLE_SPEC.md#withdrawals) · 탈퇴 후 접근 차단과 외부 정리 상태

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK | 차단할 인증 사용자 ID |
| `requested_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 탈퇴 접수 시각 |
| `auth_removed_at` | `timestamp with time zone` | NULL 허용 | — | — | 인증 계정 정리 완료 시각 |
| `media_removed_at` | `timestamp with time zone` | NULL 허용 | — | — | 사진 정리 완료 시각 |

## 방문과 개인 기록

### deleted_keys

[deleted_keys](TABLE_SPEC.md#deleted_keys) · 삭제한 방문의 재생성 방지 키

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 방문 작성자 ID |
| `request_key` | `text` | NOT NULL | — | PK | 삭제 전에 쓴 방문 생성 요청 키 |

### monthly_budgets

[monthly_budgets](TABLE_SPEC.md#monthly_budgets) · 회원별 월간 식비 목표

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 예산 소유자 ID |
| `month_key` | `text` | NOT NULL | — | PK | 목표를 세운 월 |
| `amount` | `integer` | NULL 허용 | — | — | 월 식비 목표액(원) |
| `version` | `integer` | NOT NULL | `1` | — | 수정 충돌 확인용 버전 |

### receipts

[receipts](TABLE_SPEC.md#receipts) · 영수증 한 장의 연결과 교체 이력

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 영수증 소유자 ID |
| `id` | `uuid` | NOT NULL | — | PK | 영수증 업로드 ID |
| `visit_id` | `uuid` | NOT NULL | — | FK | 연결한 방문 ID |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 등록 시각 |
| `retired_at` | `timestamp with time zone` | NULL 허용 | — | — | 교체·해제 시각 · NULL이면 현재 연결 |
| `erased_at` | `timestamp with time zone` | NULL 허용 | — | — | 사진 삭제 처리 시각 |

### review_requests

[review_requests](TABLE_SPEC.md#review_requests) · 리뷰 생성 요청별 중복 저장 방지 기록

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 작성자 ID |
| `request_key` | `text` | NOT NULL | — | PK | 생성 재시도 식별 키 |
| `payload` | `jsonb` | NOT NULL | — | — | 최초 요청 비교용 방문·메뉴·사진·평가 등 |
| `result` | `jsonb` | NOT NULL | — | — | 재시도 시 돌려줄 저장 결과 |
| `initial_tags` | `text[]` | NULL 허용 | — | — | 최초 생성 때 선택한 태그 · 이전 요청의 NULL은 빈 선택 |

### reviews

[reviews](TABLE_SPEC.md#reviews) · 방문에서 먹은 메뉴 하나에 대한 사진 리뷰

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 리뷰 ID |
| `member_id` | `uuid` | NOT NULL | — | FK | 방문자이자 사진 소유자인 회원 ID |
| `store_id` | `uuid` | NOT NULL | — | FK | 방문과 메뉴에 공통인 식당 ID |
| `visit_id` | `uuid` | NOT NULL | — | FK | 방문 ID |
| `menu_id` | `uuid` | NULL 허용 | — | FK | 평가한 메뉴 ID · 승인 전 이름만 적은 비공개 리뷰는 NULL |
| `food_asset_id` | `uuid` | NOT NULL | — | FK·UQ | 필수 음식 사진 ID · 재사용 불가 |
| `stars` | `smallint` | NOT NULL | — | — | 별점 1–5점 |
| `body` | `text` | NULL 허용 | — | — | 리뷰 본문 |
| `tags` | `text[]` | NOT NULL | `'{}'::text[]` | — | 메뉴 리뷰 평가 태그 목록 |
| `visibility` | `text` | NOT NULL | — | — | 공개 또는 비공개 범위 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 작성 시각 |
| `deleted_at` | `timestamp with time zone` | NULL 허용 | — | — | 삭제 처리 시각 |
| `hidden_at` | `timestamp with time zone` | NULL 허용 | — | — | 관리자 숨김 시각 |
| `hidden_by_report` | `uuid` | NULL 허용 | — | FK | 숨김 근거가 된 신고 ID |
| `public_since` | `timestamp with time zone` | NULL 허용 | — | — | 현재 공개 기간의 시작 시각 |
| `custom_menu` | `text` | NULL 허용 | — | — | 승인 전 직접 적은 메뉴 이름 · 비공개 리뷰에만 저장 |

### saved_stores

[saved_stores](TABLE_SPEC.md#saved_stores) · 회원과 식당별 개인 즐겨찾기

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 소유자 ID |
| `store_id` | `uuid` | NOT NULL | — | PK·FK | 즐겨찾는 식당 ID |
| `added_at` | `timestamp with time zone` | NOT NULL | `clock_timestamp()` | — | 즐겨찾기 추가 시각 |
| `plan` | `text` | NOT NULL | `'saved'::text` | — | 저장·방문 희망·재방문 계획 |
| `tags` | `text` | NOT NULL | `''::text` | — | 개인 분류 태그 문자열 |
| `note` | `text` | NOT NULL | `''::text` | — | 개인 메모 |
| `revision` | `uuid` | NOT NULL | `gen_random_uuid()` | — | 편집 충돌 확인용 식별자 |

### visits

[visits](TABLE_SPEC.md#visits) · 식당 방문 한 번과 결제 총액

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK·UQ | 방문 ID |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 작성자 ID |
| `store_id` | `uuid` | NOT NULL | — | FK·UQ | 방문한 식당 ID |
| `recorded_date` | `date` | NOT NULL | — | — | 사용자가 기록한 방문일 · 지출 집계 기준 |
| `activity_date` | `date` | NOT NULL | — | UQ | 방문 XP 한도 기준일 |
| `verification` | `text` | NOT NULL | `'general'::text` | — | 방문 인증 상태 |
| `paid_krw` | `integer` | NULL 허용 | — | — | 결제 총액(원) · NULL은 미입력, 0은 0원 |
| `request_key` | `text` | NULL 허용 | — | — | 방문 생성 재시도 식별 키 |
| `created_at` | `timestamp with time zone` | NULL 허용 | `now()` | — | 방문 저장 시각 |
| `expense_version` | `integer` | NOT NULL | `0` | — | 지출 수정 충돌 확인용 버전 |
| `private_note` | `text` | NULL 허용 | — | — | 작성자 전용 메모 |

## 식당과 지역

### location_history

[location_history](TABLE_SPEC.md#location_history) · 식당 위치 검토 버전마다 남긴 근거

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `store_id` | `uuid` | NOT NULL | — | PK·FK | 식당 ID |
| `version` | `integer` | NOT NULL | — | PK | 식당별 위치 검토 버전 |
| `region_id` | `uuid` | NOT NULL | — | FK | 확인한 읍면동 ID |
| `latitude` | `double precision` | NOT NULL | — | — | 검토한 식당 위도(도) |
| `longitude` | `double precision` | NOT NULL | — | — | 검토한 식당 경도(도) |
| `reviewer` | `uuid` | NOT NULL | — | FK | 검토자 ID |
| `reason` | `text` | NOT NULL | — | — | 위치 확인 근거 |
| `reviewed_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 검토 시각 |

### naver_budget

[naver_budget](TABLE_SPEC.md#naver_budget) · 네이버 지역 검색의 서비스 공용 일일 한도

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `singleton` | `boolean` | NOT NULL | `true` | PK | 단일 설정 행 표시 |
| `secret_hash` | `bytea` | NOT NULL | — | — | 요청 인증용 비밀값의 해시 |
| `daily_limit` | `integer` | NOT NULL | — | — | 일일 허용 횟수 |
| `usage_day` | `date` | NULL 허용 | — | — | 사용량을 집계한 한국 날짜 |
| `used` | `integer` | NOT NULL | `0` | — | 해당 일자 사용 횟수 |

### regions

[regions](TABLE_SPEC.md#regions) · 시도·시군구·읍면동 계층

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK·UQ | 지역 ID |
| `name` | `text` | NOT NULL | — | — | 지역 이름 |
| `depth` | `integer` | NOT NULL | — | UQ | 시도 1, 시군구 2, 읍면동 3 |
| `parent_id` | `uuid` | NULL 허용 | — | FK | 바로 위 지역 ID |
| `parent_depth` | `integer` | NULL 허용 | 계산식 `(depth - 1)` | FK | 상위 지역 단계 · 현재 단계에서 1을 뺀 값 |

### store_events

[store_events](TABLE_SPEC.md#store_events) · 식당별 병합·이전·폐업 결정

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `source_id` | `uuid` | NOT NULL | — | PK·FK | 변경 전 식당 ID |
| `target_id` | `uuid` | NULL 허용 | — | FK | 병합·이전 대상 식당 ID |
| `actor` | `uuid` | NOT NULL | — | FK·UQ | 처리한 회원 ID |
| `action` | `text` | NOT NULL | — | — | 병합·이전·폐업 구분 |
| `reason` | `text` | NOT NULL | — | — | 결정 사유 |
| `request_key` | `text` | NOT NULL | — | UQ | 처리 재시도 식별 키 |
| `decided_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 결정 시각 |

### store_location_candidates

[store_location_candidates](TABLE_SPEC.md#store_location_candidates) · 바로 등록 때 회원이 지도에서 확인한 식당 위치 후보(위치 인증에는 쓰지 않음)

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `store_id` | `uuid` | NOT NULL | — | PK·FK | 대상 식당 ID |
| `author` | `uuid` | NOT NULL | — | PK·FK | 후보를 남긴 회원 ID(검토 화면에 공개하지 않음) |
| `latitude` | `double precision` | NOT NULL | — | — | 후보 위도(도, 국내 범위) |
| `longitude` | `double precision` | NOT NULL | — | — | 후보 경도(도, 국내 범위) |
| `from_public` | `boolean` | NOT NULL | `false` | — | 공공데이터 좌표에서 시작했는지 여부 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 후보 저장·갱신 시각 |
| `wrong_reported` | `boolean` | NOT NULL | `false` | — | 회원이 ‘위치가 달라요’로 공공데이터 위치가 실제와 다르다고 알렸는지 여부(운영자 검토 대기, DEV-102) |

### store_locations

[store_locations](TABLE_SPEC.md#store_locations) · 식당별 현재 확인 좌표

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `store_id` | `uuid` | NOT NULL | — | PK·FK | 대상 식당 ID |
| `latitude` | `double precision` | NOT NULL | — | — | 식당 위도(도) |
| `longitude` | `double precision` | NOT NULL | — | — | 식당 경도(도) |

### store_submissions

[store_submissions](TABLE_SPEC.md#store_submissions) · 식당 신규 등록 또는 기존 정보 정정 제안

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 제안 ID |
| `author` | `uuid` | NOT NULL | — | FK·UQ | 제안자 ID |
| `name` | `text` | NOT NULL | — | — | 제안 상호 |
| `address` | `text` | NOT NULL | — | — | 제안 주소 |
| `lat` | `double precision` | NOT NULL | — | — | 제안한 식당 위도 |
| `lng` | `double precision` | NOT NULL | — | — | 제안한 식당 경도 |
| `photo` | `uuid` | NOT NULL | — | UQ | 증거 사진 ID |
| `digest` | `text` | NOT NULL | — | UQ | 증거 사진 중복 확인용 해시 |
| `request_key` | `text` | NOT NULL | — | UQ | 제안 재시도 식별 키 |
| `submitted_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 제출 시각 |
| `reviewer` | `uuid` | NULL 허용 | — | FK | 검토자 ID |
| `reason` | `text` | NULL 허용 | — | — | 처리 사유 |
| `decided_at` | `timestamp with time zone` | NULL 허용 | — | — | 결정 시각 |
| `store_id` | `uuid` | NULL 허용 | — | FK | 승인 결과 식당 ID |
| `correction_id` | `uuid` | NULL 허용 | — | FK | 정정 대상 식당 ID |
| `original_name` | `text` | NULL 허용 | — | — | 제안 당시 원래 상호 |
| `original_address` | `text` | NULL 허용 | — | — | 제안 당시 원래 주소 |
| `original_version` | `bigint` | NULL 허용 | — | — | 제안 당시 식당 정정 버전 |

### stores

[stores](TABLE_SPEC.md#stores) · 식당의 기본 정보와 영업 상태

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 식당 ID |
| `name` | `text` | NOT NULL | — | — | 상호 |
| `address` | `text` | NOT NULL | — | — | 식당 주소 |
| `origin` | `text` | NOT NULL | — | — | 정보 등록 출처 |
| `state` | `text` | NOT NULL | `'active'::text` | — | 영업·병합·이전·폐업 상태 |
| `canonical_id` | `uuid` | NULL 허용 | — | FK | 병합·이전 후 대표 식당 ID |
| `region_id` | `uuid` | NULL 허용 | — | — | 식당의 읍면동 ID |
| `correction_version` | `bigint` | NOT NULL | `0` | — | 정정 요청이 기준으로 삼는 버전 |

### visit_regions

[visit_regions](TABLE_SPEC.md#visit_regions) · 방문에 연결한 세 단계 지역 기록

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `visit_id` | `uuid` | NOT NULL | — | PK·FK | 방문 ID |
| `neighborhood` | `uuid` | NOT NULL | — | FK | 읍면동 ID |
| `district` | `uuid` | NOT NULL | — | FK | 시군구 ID |
| `province` | `uuid` | NOT NULL | — | FK | 시도 ID |

## 메뉴와 가격 제안

### menu_boards

[menu_boards](TABLE_SPEC.md#menu_boards) · 메뉴 제안의 증거 사진 한 장

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | — | PK | 메뉴판 사진 ID |
| `candidate_id` | `uuid` | NOT NULL | — | FK·UQ | 연결한 제안 ID |
| `position` | `integer` | NOT NULL | — | UQ | 제안 안에서의 사진 순서 1–6 |
| `sha256` | `text` | NOT NULL | — | UQ | 사진 중복 확인용 SHA-256 |

### menu_candidates

[menu_candidates](TABLE_SPEC.md#menu_candidates) · 메뉴·가격 제안 한 건

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 제안 ID |
| `store_id` | `uuid` | NOT NULL | — | FK | 식당 ID |
| `contributor_id` | `uuid` | NOT NULL | — | — | 제안자 ID |
| `name` | `text` | NOT NULL | — | — | 제안한 메뉴명 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 제안 시각 |
| `price_krw` | `integer` | NULL 허용 | — | — | 제안 가격(원) · NULL은 가격 미제시 |
| `request_key` | `text` | NULL 허용 | — | — | 제안 재시도 식별 키 |

### menu_decisions

[menu_decisions](TABLE_SPEC.md#menu_decisions) · 메뉴 제안별 최종 결정

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `candidate_id` | `uuid` | NOT NULL | — | PK·FK | 대상 제안 ID |
| `approved` | `boolean` | NOT NULL | — | — | 승인 여부 |
| `menu_id` | `uuid` | NULL 허용 | — | FK | 승인으로 연결한 메뉴 ID |
| `reviewer` | `text` | NOT NULL | — | — | 결정 주체 표시 문자열 |
| `reviewed_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 검토 시각 |
| `change_kind` | `text` | NULL 허용 | — | — | 메뉴 또는 가격 변경 구분 |
| `moderator_id` | `uuid` | NULL 허용 | — | FK | 담당 운영자 회원 ID |
| `reason` | `text` | NULL 허용 | — | — | 결정 사유 |
| `decision_key` | `text` | NULL 허용 | — | — | 검토 재시도 식별 키 |

### menu_votes

[menu_votes](TABLE_SPEC.md#menu_votes) · 메뉴 제안 하나에 대한 회원 한 명의 검증 의견

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `candidate_id` | `uuid` | NOT NULL | — | PK·FK | 대상 제안 ID |
| `voter_id` | `uuid` | NOT NULL | — | PK | 투표자 ID |
| `agrees` | `boolean` | NOT NULL | — | — | 제안에 동의했는지 여부 |
| `voted_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 투표 시각 |

### menus

[menus](TABLE_SPEC.md#menus) · 식당별 메뉴

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK·UQ | 메뉴 ID |
| `store_id` | `uuid` | NOT NULL | — | FK·UQ | 소속 식당 ID |
| `name` | `text` | NOT NULL | — | — | 메뉴명 |
| `specialty` | `text` | NULL 허용 | — | — | 대표 음식 분류 |

## 사진과 인증

### captures

[captures](TABLE_SPEC.md#captures) · 현장 촬영 요청별 인증 결과

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `token` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 촬영 요청 토큰 |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 인증 요청자 ID |
| `visit_id` | `uuid` | NOT NULL | — | FK | 대상 방문 ID |
| `issue_key` | `text` | NOT NULL | — | UQ | 발급 재시도 식별 키 |
| `issued_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 발급 시각 |
| `submit_key` | `text` | NULL 허용 | — | UQ | 제출 재시도 식별 키 |
| `photo_id` | `uuid` | NULL 허용 | — | FK | 제출한 음식 사진 ID |
| `outcome` | `text` | NULL 허용 | — | — | 일반·검토 대기·인증 결과 |

### food_assets

[food_assets](TABLE_SPEC.md#food_assets) · 음식 사진의 소유권과 중복 확인 정보

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK·UQ | 음식 사진 ID |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 사진 소유자 ID |
| `storage_key` | `text` | NOT NULL | — | UQ | 사진 저장소 객체 키 |
| `sha256` | `text` | NOT NULL | — | UQ | 사진 내용의 SHA-256 |
| `pattern_v1` | `bit(64)` | NULL 허용 | — | — | 유사 사진 비교용 64비트 패턴 |

### photo_signing

[photo_signing](TABLE_SPEC.md#photo_signing) · 사진 검증용 서명 설정

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `singleton` | `boolean` | NOT NULL | `true` | PK | 단일 설정 행 표시 |
| `secret` | `text` | NOT NULL | — | — | 서명 검증용 비밀값 · 출력 금지 |

### pilot_objects

[pilot_objects](TABLE_SPEC.md#pilot_objects) · 시범 저장소의 비공개 사진 객체

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `path` | `text` | NOT NULL | — | PK | 저장 경로 |
| `owner_id` | `uuid` | NOT NULL | — | FK | 소유자 ID |
| `photo_id` | `uuid` | NOT NULL | — | — | 종류별 업로드 ID |
| `kind` | `text` | NOT NULL | — | — | 음식·영수증·메뉴판 구분 |
| `pixels` | `bytea` | NOT NULL | — | — | 이미지 바이트 · 최대 1,600,000바이트 |
| `digest` | `text` | NOT NULL | — | — | 이미지 무결성 확인용 해시 |
| `pattern` | `text` | NULL 허용 | — | — | 유사 이미지 비교용 패턴 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 저장 시각 |

### retired_objects

[retired_objects](TABLE_SPEC.md#retired_objects) · 복구에서 제외할 사진 객체 지문

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `fingerprint` | `bytea` | NOT NULL | — | PK | 객체 키의 SHA-256 |
| `retired_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 복구 제외 처리 시각 |

### revisit_decisions

[revisit_decisions](TABLE_SPEC.md#revisit_decisions) · 재방문 검토 대상의 방문별 결정

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `visit_id` | `uuid` | NOT NULL | — | PK·FK | 검토 대상 방문 ID |
| `reviewer` | `uuid` | NOT NULL | — | FK | 검토자 ID |
| `accepted` | `boolean` | NOT NULL | — | — | 재방문 인정 여부 |
| `reason` | `text` | NOT NULL | — | — | 검토 사유 |
| `decided_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 결정 시각 |

## 경험치와 미션

### contribution_credits

[contribution_credits](TABLE_SPEC.md#contribution_credits) · 승인된 정보 기여별 지급 기록

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK·UQ | 수령자 ID |
| `event_id` | `uuid` | NOT NULL | — | PK | 기여 근거 이벤트 ID |
| `kind` | `text` | NOT NULL | — | UQ | 기여 유형 |
| `day` | `date` | NOT NULL | — | UQ | 기여 보상 기준일(한국 시간) |
| `slot` | `integer` | NOT NULL | — | UQ | 기여 유형별 일일 지급 순번 |
| `xp` | `integer` | NOT NULL | — | — | 지급 경험치(XP) |
| `rule_version` | `integer` | NOT NULL | — | — | 지급 규칙 버전 |

### record_mission_credits

[record_mission_credits](TABLE_SPEC.md#record_mission_credits) · 회원별 기록 미션의 기간별 지급 내역

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 수령자 ID |
| `mission` | `text` | NOT NULL | — | PK | 미션 구분 키 |
| `period_start` | `date` | NOT NULL | — | PK | 미션 집계 기간 시작일 |
| `rule_version` | `integer` | NOT NULL | — | — | 지급 규칙 버전 |
| `xp` | `integer` | NOT NULL | — | — | 지급 경험치(XP) |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 지급 시각 |

### visit_xp_days

[visit_xp_days](TABLE_SPEC.md#visit_xp_days) · 회원과 보상일별 동시 지급 제어용 잠금 행

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 회원 ID |
| `activity_date` | `date` | NOT NULL | — | PK | XP 한도 기준일 |

### visit_xp_ledger

[visit_xp_ledger](TABLE_SPEC.md#visit_xp_ledger) · 방문별 보상 종류마다 한 번 기록하는 원장

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `visit_id` | `uuid` | NOT NULL | — | PK·FK | 보상 순번이 있는 방문 ID |
| `event_type` | `text` | NOT NULL | — | PK | 기본·GPS 추가·회수 구분 |
| `delta` | `smallint` | NOT NULL | — | — | 경험치 증감량(XP) |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 원장 기입 시각 |

### visit_xp_slots

[visit_xp_slots](TABLE_SPEC.md#visit_xp_slots) · 방문별 기본 보상 인정 순번

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `visit_id` | `uuid` | NOT NULL | — | PK·FK | 보상 대상 방문 ID |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 수령자 ID |
| `activity_date` | `date` | NOT NULL | — | FK·UQ | XP 한도 기준일 |
| `slot` | `smallint` | NOT NULL | — | UQ | 회원별 해당 일자 순번 1–5 |

## 공개 활동과 신고

### admin_audit

[admin_audit](TABLE_SPEC.md#admin_audit) · 신고 처리 버전별 조치 이력

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `report_id` | `uuid` | NOT NULL | — | PK·FK | 신고 ID |
| `version` | `integer` | NOT NULL | — | PK | 조치에 해당하는 신고 버전 |
| `actor` | `uuid` | NOT NULL | — | FK·UQ | 조치한 운영자 ID |
| `action` | `text` | NOT NULL | — | — | 처리 종류 |
| `reason` | `text` | NOT NULL | — | — | 조치 사유 |
| `request_key` | `text` | NOT NULL | — | UQ | 조치 재시도 식별 키 |
| `recorded_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 기록 시각 |

### appeals

[appeals](TABLE_SPEC.md#appeals) · 제재에 대한 이의 신청과 처리 결과

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 신청 ID |
| `sanction_id` | `uuid` | NOT NULL | — | FK·UQ | 이의 대상 제재 ID |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 신청 회원 ID |
| `reason` | `text` | NOT NULL | — | — | 신청 사유 |
| `request_key` | `text` | NOT NULL | — | UQ | 신청 재시도 식별 키 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 신청 시각 |
| `decision` | `text` | NULL 허용 | — | — | 수용 또는 기각 결과 |
| `decision_reason` | `text` | NULL 허용 | — | — | 결정 사유 |
| `decided_at` | `timestamp with time zone` | NULL 허용 | — | — | 결정 시각 |

### blocks

[blocks](TABLE_SPEC.md#blocks) · 회원 간 차단 관계

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `blocker` | `uuid` | NOT NULL | — | PK·FK | 차단한 회원 ID |
| `blocked` | `uuid` | NOT NULL | — | PK·FK | 차단 대상 회원 ID |

### comments

[comments](TABLE_SPEC.md#comments) · 리뷰에 달린 댓글 한 건

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 댓글 ID |
| `seq` | `bigint` | NOT NULL | IDENTITY ALWAYS | UQ | 페이지 조회용 정렬 순번 |
| `member_id` | `uuid` | NOT NULL | — | FK·UQ | 댓글 작성자 ID |
| `review_id` | `uuid` | NOT NULL | — | FK | 대상 리뷰 ID |
| `body` | `text` | NOT NULL | — | — | 댓글 본문 |
| `request_key` | `text` | NOT NULL | — | UQ | 작성 재시도 식별 키 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 작성 시각 |
| `hidden_at` | `timestamp with time zone` | NULL 허용 | — | — | 숨김 처리 시각 |
| `hidden_by_report` | `uuid` | NULL 허용 | — | FK | 숨김 근거가 된 신고 ID |

### follows

[follows](TABLE_SPEC.md#follows) · 회원 간 팔로우 관계

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `follower` | `uuid` | NOT NULL | — | PK·FK | 팔로우한 회원 ID |
| `followed` | `uuid` | NOT NULL | — | PK·FK | 팔로우 대상 회원 ID |

### likes

[likes](TABLE_SPEC.md#likes) · 리뷰에 대한 회원 한 명의 좋아요

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `review_id` | `uuid` | NOT NULL | — | PK·FK | 리뷰 ID |
| `member_id` | `uuid` | NOT NULL | — | PK·FK | 좋아요를 누른 회원 ID |

### reports

[reports](TABLE_SPEC.md#reports) · 신고 한 건의 대상과 현재 처리 상태

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 신고 ID |
| `reporter` | `uuid` | NOT NULL | — | FK·UQ | 신고자 ID |
| `entity_type` | `text` | NOT NULL | — | — | 신고 대상 종류 |
| `entity_id` | `uuid` | NOT NULL | — | — | 대상 종류에 따른 개체 ID |
| `reason` | `text` | NOT NULL | — | — | 신고 사유 |
| `request_key` | `text` | NOT NULL | — | UQ | 접수 재시도 식별 키 |
| `status` | `text` | NOT NULL | `'pending'::text` | — | 접수·종결 상태 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 접수 시각 |
| `version` | `integer` | NOT NULL | `1` | — | 현재 처리 버전 |
| `queue_no` | `bigint` | NOT NULL | IDENTITY ALWAYS | — | 신고 대기열 순번 |

### sanctions

[sanctions](TABLE_SPEC.md#sanctions) · 신고에 따른 제재와 취소 이력

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `id` | `uuid` | NOT NULL | `gen_random_uuid()` | PK | 제재 ID |
| `report_id` | `uuid` | NULL 허용 | — | FK·UQ | 근거 신고 ID(처리 완료 1년 후 신고가 삭제되면 NULL) |
| `member_id` | `uuid` | NOT NULL | — | FK | 대상 회원 ID |
| `kind` | `text` | NOT NULL | — | — | 경고·제한·XP 회수 구분 |
| `reason` | `text` | NOT NULL | — | — | 제재 사유 |
| `created_at` | `timestamp with time zone` | NOT NULL | `now()` | — | 제재 시각 |
| `days` | `integer` | NULL 허용 | — | — | 이용 제한 기간(일) |
| `expires_at` | `timestamp with time zone` | NULL 허용 | — | — | 제한 종료 시각 |
| `visit_id` | `uuid` | NULL 허용 | — | FK | XP 회수 대상 방문 ID |
| `xp` | `integer` | NULL 허용 | — | — | 회수 대상 경험치(XP) |
| `overturned_at` | `timestamp with time zone` | NULL 허용 | — | — | 제재 취소 시각 |

## 조회용 뷰

### active_xp_holds

[active_xp_holds](TABLE_SPEC.md#active_xp_holds) · 최신 조치가 XP 보류인 미종결 리뷰 신고

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `report_id` | `uuid` | 조회 결과 | — | — | 신고 ID |
| `visit_id` | `uuid` | 조회 결과 | — | — | 보류 대상 방문 ID |
| `member_id` | `uuid` | 조회 결과 | — | — | 리뷰 작성자 ID |

### equivalent_menus

[equivalent_menus](TABLE_SPEC.md#equivalent_menus) · 현재 메뉴와 자기 자신 또는 병합 전 동명 메뉴의 대응

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `current_id` | `uuid` | 조회 결과 | — | — | 현재 메뉴 ID |
| `historical_id` | `uuid` | 조회 결과 | — | — | 이력 조회에 포함할 메뉴 ID |

### excluded_visit_xp

[excluded_visit_xp](TABLE_SPEC.md#excluded_visit_xp) · 보류 또는 회수로 XP에서 제외하는 방문

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `visit_id` | `uuid` | 조회 결과 | — | — | 제외 대상 방문 ID |

### monthly_spend

[monthly_spend](TABLE_SPEC.md#monthly_spend) · 삭제되지 않은 리뷰가 있는 방문의 월별 합계

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `member_id` | `uuid` | 조회 결과 | — | — | 작성자 ID |
| `month_start` | `date` | 조회 결과 | — | — | 기록일 기준 월의 첫날 |
| `visits` | `bigint` | 조회 결과 | — | — | 방문 수 |
| `visits_with_amount` | `bigint` | 조회 결과 | — | — | 결제액을 입력한 방문 수 |
| `paid_krw` | `bigint` | 조회 결과 | — | — | 결제액 합계(원) · 전부 미입력이면 NULL |

### recovery_manifest

[recovery_manifest](TABLE_SPEC.md#recovery_manifest) · 복구 후보 사진의 객체 지문과 내용 검증값

| 열 | SQL 타입 | NULL 조건 | 기본값 또는 생성 방식 | 키 | 의미 |
|---|---|---|---|---|---|
| `fingerprint` | `bytea` | 조회 결과 | — | — | 객체 키의 SHA-256 |
| `content_hash` | `text` | 조회 결과 | — | — | 사진 내용의 해시 |
