# 푸드다이어리 테이블 명세서

[설계 안내](data.md) · [관계도](ERD.md) · [테이블 명세](TABLE_SPEC.md) · [데이터 사전](DATA_DICTIONARY.md) · [변경 이력과 운영 상태](DB_CHANGELOG.md)

저장소 SQL을 빈 로컬 DB에 적용한 `food_diary` 스키마입니다. 테이블 44개(열 265개), 외래키 69개, 뷰 5개(출력 열 13개)를 포함합니다.

> 운영 적용 대기분까지 포함합니다. 실제 반영 여부는 [변경 이력](DB_CHANGELOG.md)에서 확인하세요. [생성기](../scripts/db-docs.mjs)와 [용어 정의](../scripts/db-terms.mjs)를 수정한 뒤 `node scripts/db-docs.mjs`로 갱신합니다.

## 읽는 법

기본키(PK)는 한 행을 식별하고, 외래키(FK)는 참조할 수 있는 행을 제한합니다. `UNIQUE`는 중복을 막고 `CHECK`는 값의 범위를 제한합니다. 열별 `NOT NULL`은 데이터 사전에 표시합니다. PK·유일 제약의 자동 인덱스는 별도 인덱스 목록에서 생략합니다.

RLS는 행 수준 보안 설정입니다. 접근 가능 여부는 스키마·테이블 권한, 함수 실행 권한, 함수 내부의 본인·역할 검사까지 함께 판단합니다. [접근 통제](data.md#접근-통제)와 [API 명세](api.md)를 참고하세요.

## 빠른 찾기

- **회원과 계정** · [members](#members) · [staff](#staff) · [withdrawal_challenges](#withdrawal_challenges) · [withdrawals](#withdrawals)
- **방문과 개인 기록** · [deleted_keys](#deleted_keys) · [monthly_budgets](#monthly_budgets) · [receipts](#receipts) · [review_requests](#review_requests) · [reviews](#reviews) · [saved_stores](#saved_stores) · [visits](#visits)
- **식당과 지역** · [location_history](#location_history) · [naver_budget](#naver_budget) · [regions](#regions) · [store_events](#store_events) · [store_location_candidates](#store_location_candidates) · [store_locations](#store_locations) · [store_submissions](#store_submissions) · [stores](#stores) · [visit_regions](#visit_regions)
- **메뉴와 가격 제안** · [menu_boards](#menu_boards) · [menu_candidates](#menu_candidates) · [menu_decisions](#menu_decisions) · [menu_votes](#menu_votes) · [menus](#menus)
- **사진과 인증** · [captures](#captures) · [food_assets](#food_assets) · [photo_signing](#photo_signing) · [pilot_objects](#pilot_objects) · [retired_objects](#retired_objects) · [revisit_decisions](#revisit_decisions)
- **경험치와 미션** · [contribution_credits](#contribution_credits) · [record_mission_credits](#record_mission_credits) · [visit_xp_days](#visit_xp_days) · [visit_xp_ledger](#visit_xp_ledger) · [visit_xp_slots](#visit_xp_slots)
- **공개 활동과 신고** · [admin_audit](#admin_audit) · [appeals](#appeals) · [blocks](#blocks) · [comments](#comments) · [follows](#follows) · [likes](#likes) · [reports](#reports) · [sanctions](#sanctions)
- **조회용 뷰** · [active_xp_holds](#active_xp_holds) · [equivalent_menus](#equivalent_menus) · [excluded_visit_xp](#excluded_visit_xp) · [monthly_spend](#monthly_spend) · [recovery_manifest](#recovery_manifest)

## 회원과 계정

### members

회원별 프로필 · 테이블 · [열 6개](DATA_DICTIONARY.md#members) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `CHECK (((length(activity_region) >= 1) AND (length(activity_region) <= 80)))`
- `CHECK (((length(favorite_food) >= 1) AND (length(favorite_food) <= 80)))`
- `CHECK (((length(TRIM(BOTH FROM nickname)) >= 1) AND (length(TRIM(BOTH FROM nickname)) <= 30)))`

### staff

운영자별 권한 · 테이블 · [열 2개](DATA_DICTIONARY.md#staff) · 최초 정의 [profile.sql](../db/profile.sql)

RLS 미사용

- `PRIMARY KEY (member_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `CHECK ((role = ANY (ARRAY['auditor'::text, 'moderator'::text])))`

### withdrawal_challenges

회원별 탈퇴 재인증 요청 · 테이블 · [열 4개](DATA_DICTIONARY.md#withdrawal_challenges) · 최초 정의 [withdrawal.sql](../db/withdrawal.sql)

RLS 미사용

- `PRIMARY KEY (member_id)`

### withdrawals

탈퇴 후 접근 차단과 외부 정리 상태 · 테이블 · [열 4개](DATA_DICTIONARY.md#withdrawals) · 최초 정의 [supabase-visits.sql](../db/supabase-visits.sql)

RLS 미사용

- `PRIMARY KEY (member_id)`
- 트리거 `CREATE TRIGGER clear_budgets AFTER INSERT ON food_diary.withdrawals FOR EACH ROW EXECUTE FUNCTION clear_budgets()`
- 트리거 `CREATE TRIGGER clear_diary AFTER INSERT ON food_diary.withdrawals FOR EACH ROW EXECUTE FUNCTION clear_diary()`
- 트리거 `CREATE TRIGGER erase_pilot AFTER INSERT ON food_diary.withdrawals FOR EACH ROW EXECUTE FUNCTION erase_pilot()`

## 방문과 개인 기록

### deleted_keys

삭제한 방문의 재생성 방지 키 · 테이블 · [열 2개](DATA_DICTIONARY.md#deleted_keys) · 최초 정의 [phase2.sql](../db/phase2.sql)

RLS 미사용

- `PRIMARY KEY (member_id, request_key)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`

### monthly_budgets

회원별 월간 식비 목표 · 테이블 · [열 4개](DATA_DICTIONARY.md#monthly_budgets) · 최초 정의 [monthly-budget.sql](../db/monthly-budget.sql)

RLS 사용

- `PRIMARY KEY (member_id, month_key)`
- `FOREIGN KEY (member_id) REFERENCES members(id) ON DELETE CASCADE`
- `CHECK (((amount >= 1) AND (amount <= 999999999)))`

### receipts

영수증 한 장의 연결과 교체 이력 · 테이블 · [열 6개](DATA_DICTIONARY.md#receipts) · 최초 정의 [receipts.sql](../db/receipts.sql)

RLS 미사용

- `PRIMARY KEY (member_id, id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (visit_id) REFERENCES visits(id)`
- 인덱스 `CREATE UNIQUE INDEX one_current_receipt ON food_diary.receipts USING btree (visit_id) WHERE (retired_at IS NULL)`
- 트리거 `CREATE TRIGGER check_receipt_object BEFORE INSERT ON food_diary.receipts FOR EACH ROW EXECUTE FUNCTION guard_photo_attachment()`
- 트리거 `CREATE TRIGGER erase_pilot AFTER UPDATE OF retired_at ON food_diary.receipts FOR EACH ROW WHEN ((new.retired_at IS NOT NULL)) EXECUTE FUNCTION erase_pilot()`

### review_requests

리뷰 생성 요청별 중복 저장 방지 기록 · 테이블 · [열 5개](DATA_DICTIONARY.md#review_requests) · 최초 정의 [visit-reviews.sql](../db/visit-reviews.sql)

RLS 미사용

- `PRIMARY KEY (member_id, request_key)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`

### reviews

방문에서 먹은 메뉴 하나에 대한 사진 리뷰 · 테이블 · [열 16개](DATA_DICTIONARY.md#reviews) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (food_asset_id)`
- `FOREIGN KEY (food_asset_id, member_id) REFERENCES food_assets(id, member_id)`
- `FOREIGN KEY (hidden_by_report) REFERENCES reports(id)`
- `FOREIGN KEY (menu_id, store_id) REFERENCES menus(id, store_id)`
- `FOREIGN KEY (visit_id, member_id, store_id) REFERENCES visits(id, member_id, store_id)`
- `CHECK ((((menu_id IS NULL) = (custom_menu IS NOT NULL)) AND ((custom_menu IS NULL) OR ((visibility = 'private'::text) AND ((length(TRIM(BOTH FROM custom_menu)) >= 1) AND (length(TRIM(BOTH FROM custom_menu)) <= 120))))))`
- `CHECK ((length(body) <= 1000))`
- `CHECK (((stars >= 1) AND (stars <= 5)))`
- `CHECK ((visibility = ANY (ARRAY['public'::text, 'private'::text])))`
- 인덱스 `CREATE INDEX first_review_day ON food_diary.reviews USING btree (visit_id, created_at)`
- 인덱스 `CREATE INDEX public_review_ratings ON food_diary.reviews USING btree (store_id, menu_id, stars) WHERE ((visibility = 'public'::text) AND (deleted_at IS NULL))`
- 인덱스 `CREATE INDEX public_visit_scores ON food_diary.reviews USING btree (visit_id, public_since) WHERE ((visibility = 'public'::text) AND (deleted_at IS NULL) AND (hidden_at IS NULL))`
- 인덱스 `CREATE INDEX review_by_visit ON food_diary.reviews USING btree (visit_id) WHERE (deleted_at IS NULL)`
- 인덱스 `CREATE INDEX review_feed_order ON food_diary.reviews USING btree (created_at DESC, id DESC) WHERE ((deleted_at IS NULL) AND (hidden_at IS NULL) AND (visibility = 'public'::text))`
- 인덱스 `CREATE INDEX review_record_days ON food_diary.reviews USING btree (member_id, created_at) WHERE (deleted_at IS NULL)`
- 트리거 `CREATE TRIGGER erase_pilot AFTER UPDATE OF deleted_at ON food_diary.reviews FOR EACH ROW WHEN ((new.deleted_at IS NOT NULL)) EXECUTE FUNCTION erase_pilot()`
- 트리거 `CREATE TRIGGER guard_publications BEFORE INSERT OR UPDATE OF visibility ON food_diary.reviews FOR EACH ROW EXECUTE FUNCTION guard_community_write()`
- 트리거 `CREATE TRIGGER mark_public BEFORE INSERT OR UPDATE OF visibility ON food_diary.reviews FOR EACH ROW EXECUTE FUNCTION mark_public()`

### saved_stores

회원과 식당별 개인 즐겨찾기 · 테이블 · [열 7개](DATA_DICTIONARY.md#saved_stores) · 최초 정의 [phase2.sql](../db/phase2.sql)

RLS 미사용

- `PRIMARY KEY (member_id, store_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK ((length(note) <= 500))`
- `CHECK ((plan = ANY (ARRAY['saved'::text, 'want'::text, 'again'::text])))`
- `CHECK ((length(tags) <= 100))`

### visits

식당 방문 한 번과 결제 총액 · 테이블 · [열 11개](DATA_DICTIONARY.md#visits) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (id, member_id, activity_date)`
- `UNIQUE (id, member_id, store_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK ((paid_krw >= 0))`
- `CHECK ((length(private_note) <= 500))`
- `CHECK ((verification = ANY (ARRAY['general'::text, 'pending'::text, 'verified'::text, 'rejected'::text])))`
- 인덱스 `CREATE INDEX verified_dates ON food_diary.visits USING btree (activity_date, member_id) WHERE (verification = 'verified'::text)`
- 인덱스 `CREATE INDEX visits_member_date ON food_diary.visits USING btree (member_id, recorded_date)`
- 인덱스 `CREATE UNIQUE INDEX visits_member_request_key ON food_diary.visits USING btree (member_id, request_key)`
- 트리거 `CREATE TRIGGER active_visit AFTER INSERT ON food_diary.visits FOR EACH ROW EXECUTE FUNCTION require_active_store()`
- 트리거 `CREATE TRIGGER moved_region AFTER UPDATE OF store_id ON food_diary.visits FOR EACH ROW WHEN ((old.store_id <> new.store_id)) EXECUTE FUNCTION snapshot_region()`
- 트리거 `CREATE TRIGGER prevent_replay AFTER INSERT ON food_diary.visits FOR EACH ROW EXECUTE FUNCTION prevent_replay()`
- 트리거 `CREATE TRIGGER snapshot_region AFTER INSERT ON food_diary.visits FOR EACH ROW EXECUTE FUNCTION snapshot_region()`

## 식당과 지역

### location_history

식당 위치 검토 버전마다 남긴 근거 · 테이블 · [열 8개](DATA_DICTIONARY.md#location_history) · 최초 정의 [location-review.sql](../db/location-review.sql)

RLS 미사용

- `PRIMARY KEY (store_id, version)`
- `FOREIGN KEY (region_id) REFERENCES regions(id)`
- `FOREIGN KEY (reviewer) REFERENCES members(id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)))`
- `CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision)))`
- `CHECK (((length(TRIM(BOTH FROM reason)) >= 1) AND (length(TRIM(BOTH FROM reason)) <= 500)))`
- `CHECK ((version > 0))`

### naver_budget

네이버 지역 검색의 서비스 공용 일일 한도 · 테이블 · [열 5개](DATA_DICTIONARY.md#naver_budget) · 최초 정의 [naver.sql](../db/naver.sql)

RLS 미사용

- `PRIMARY KEY (singleton)`
- `CHECK (((daily_limit >= 0) AND (daily_limit <= 10000)))`
- `CHECK ((octet_length(secret_hash) = 32))`
- `CHECK (singleton)`
- `CHECK ((used >= 0))`

### regions

시도·시군구·읍면동 계층 · 테이블 · [열 5개](DATA_DICTIONARY.md#regions) · 최초 정의 [rankings.sql](../db/rankings.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (id, depth)`
- `FOREIGN KEY (parent_id, parent_depth) REFERENCES regions(id, depth)`
- `CHECK (((depth = 1) = (parent_id IS NULL)))`
- `CHECK (((depth >= 1) AND (depth <= 3)))`
- `CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 80)))`
- 인덱스 `CREATE UNIQUE INDEX region_names ON food_diary.regions USING btree (parent_id, name) NULLS NOT DISTINCT`

### store_events

식당별 병합·이전·폐업 결정 · 테이블 · [열 7개](DATA_DICTIONARY.md#store_events) · 최초 정의 [store-history.sql](../db/store-history.sql)

RLS 미사용

- `PRIMARY KEY (source_id)`
- `UNIQUE (actor, request_key)`
- `FOREIGN KEY (actor) REFERENCES members(id)`
- `FOREIGN KEY (source_id) REFERENCES stores(id)`
- `FOREIGN KEY (target_id) REFERENCES stores(id)`
- `CHECK ((action = ANY (ARRAY['merge'::text, 'move'::text, 'close'::text])))`
- `CHECK (((length(TRIM(BOTH FROM reason)) >= 1) AND (length(TRIM(BOTH FROM reason)) <= 500)))`

### store_location_candidates

바로 등록 때 회원이 지도에서 확인한 식당 위치 후보(위치 인증에는 쓰지 않음) · 테이블 · [열 7개](DATA_DICTIONARY.md#store_location_candidates) · 최초 정의 [store-location-candidates.sql](../db/store-location-candidates.sql)

RLS 미사용

- `PRIMARY KEY (store_id, author)`
- `FOREIGN KEY (author) REFERENCES members(id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK (((latitude >= (33)::double precision) AND (latitude <= (39)::double precision)))`
- `CHECK (((longitude >= (124)::double precision) AND (longitude <= (132)::double precision)))`

### store_locations

식당별 현재 확인 좌표 · 테이블 · [열 3개](DATA_DICTIONARY.md#store_locations) · 최초 정의 [verification.sql](../db/verification.sql)

RLS 미사용

- `PRIMARY KEY (store_id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)))`
- `CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision)))`

### store_submissions

식당 신규 등록 또는 기존 정보 정정 제안 · 테이블 · [열 18개](DATA_DICTIONARY.md#store_submissions) · 최초 정의 [store-submissions.sql](../db/store-submissions.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (author, request_key)`
- `UNIQUE (digest)`
- `UNIQUE (photo)`
- `FOREIGN KEY (author) REFERENCES members(id)`
- `FOREIGN KEY (correction_id) REFERENCES stores(id)`
- `FOREIGN KEY (reviewer) REFERENCES members(id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK ((reviewer <> author))`
- `CHECK (((lat >= ('-90'::integer)::double precision) AND (lat <= (90)::double precision)))`
- `CHECK (((lng >= ('-180'::integer)::double precision) AND (lng <= (180)::double precision)))`
- 인덱스 `CREATE UNIQUE INDEX pending_store_name_address ON food_diary.store_submissions USING btree (lower(name), lower(address)) WHERE (decided_at IS NULL)`
- 트리거 `CREATE TRIGGER check_store_object BEFORE INSERT ON food_diary.store_submissions FOR EACH ROW EXECUTE FUNCTION guard_photo_attachment()`
- 트리거 `CREATE TRIGGER credit_store_submission AFTER UPDATE ON food_diary.store_submissions FOR EACH ROW WHEN (((old.decided_at IS NULL) AND (new.store_id IS NOT NULL))) EXECUTE FUNCTION credit_store_submission()`

### stores

식당의 기본 정보와 영업 상태 · 테이블 · [열 8개](DATA_DICTIONARY.md#stores) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `FOREIGN KEY (canonical_id) REFERENCES stores(id)`
- `CHECK ((origin = ANY (ARRAY['user_observed'::text, 'admin_observed'::text, 'licensed_dataset'::text])))`
- `CHECK ((state = ANY (ARRAY['active'::text, 'merged'::text, 'moved'::text, 'closed'::text])))`
- 인덱스 `CREATE INDEX store_aliases ON food_diary.stores USING btree (canonical_id) WHERE (canonical_id IS NOT NULL)`

### visit_regions

방문에 연결한 세 단계 지역 기록 · 테이블 · [열 4개](DATA_DICTIONARY.md#visit_regions) · 최초 정의 [rankings.sql](../db/rankings.sql)

RLS 미사용

- `PRIMARY KEY (visit_id)`
- `FOREIGN KEY (district) REFERENCES regions(id)`
- `FOREIGN KEY (neighborhood) REFERENCES regions(id)`
- `FOREIGN KEY (province) REFERENCES regions(id)`
- `FOREIGN KEY (visit_id) REFERENCES visits(id)`

## 메뉴와 가격 제안

### menu_boards

메뉴 제안의 증거 사진 한 장 · 테이블 · [열 4개](DATA_DICTIONARY.md#menu_boards) · 최초 정의 [menu-boards.sql](../db/menu-boards.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (candidate_id, "position")`
- `UNIQUE (sha256)`
- `FOREIGN KEY (candidate_id) REFERENCES menu_candidates(id)`
- `CHECK ((("position" >= 1) AND ("position" <= 6)))`
- `CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text))`
- 트리거 `CREATE TRIGGER check_menu_object BEFORE INSERT ON food_diary.menu_boards FOR EACH ROW EXECUTE FUNCTION guard_photo_attachment()`

### menu_candidates

메뉴·가격 제안 한 건 · 테이블 · [열 7개](DATA_DICTIONARY.md#menu_candidates) · 최초 정의 [menu-candidates.sql](../db/menu-candidates.sql)

RLS 사용

- `PRIMARY KEY (id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 120)))`
- `CHECK ((price_krw >= 0))`
- 인덱스 `CREATE UNIQUE INDEX menu_candidate_request ON food_diary.menu_candidates USING btree (contributor_id, request_key)`
- 인덱스 `CREATE UNIQUE INDEX menu_candidates_unpriced_name ON food_diary.menu_candidates USING btree (store_id, contributor_id, lower(TRIM(BOTH FROM name))) WHERE (price_krw IS NULL)`
- 트리거 `CREATE TRIGGER active_candidate AFTER INSERT ON food_diary.menu_candidates FOR EACH ROW EXECUTE FUNCTION require_active_store()`

### menu_decisions

메뉴 제안별 최종 결정 · 테이블 · [열 9개](DATA_DICTIONARY.md#menu_decisions) · 최초 정의 [menu-candidates.sql](../db/menu-candidates.sql)

RLS 사용

- `PRIMARY KEY (candidate_id)`
- `FOREIGN KEY (candidate_id) REFERENCES menu_candidates(id)`
- `FOREIGN KEY (menu_id) REFERENCES menus(id)`
- `FOREIGN KEY (moderator_id) REFERENCES members(id)`
- `CHECK ((change_kind = ANY (ARRAY['menu'::text, 'price'::text])))`
- `CHECK ((approved = (menu_id IS NOT NULL)))`
- 인덱스 `CREATE UNIQUE INDEX menu_moderator_key ON food_diary.menu_decisions USING btree (moderator_id, decision_key)`
- 트리거 `CREATE TRIGGER credit_change AFTER INSERT ON food_diary.menu_decisions FOR EACH ROW EXECUTE FUNCTION credit_menu_change()`
- 트리거 `CREATE TRIGGER credit_contributor AFTER INSERT ON food_diary.menu_decisions FOR EACH ROW WHEN (new.approved) EXECUTE FUNCTION credit_contributor()`
- 트리거 `CREATE TRIGGER link_custom_reviews AFTER INSERT ON food_diary.menu_decisions FOR EACH ROW WHEN (new.approved) EXECUTE FUNCTION link_custom_reviews()`

### menu_votes

메뉴 제안 하나에 대한 회원 한 명의 검증 의견 · 테이블 · [열 4개](DATA_DICTIONARY.md#menu_votes) · 최초 정의 [menu-candidates.sql](../db/menu-candidates.sql)

RLS 사용

- `PRIMARY KEY (candidate_id, voter_id)`
- `FOREIGN KEY (candidate_id) REFERENCES menu_candidates(id)`

### menus

식당별 메뉴 · 테이블 · [열 4개](DATA_DICTIONARY.md#menus) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (id, store_id)`
- `FOREIGN KEY (store_id) REFERENCES stores(id)`
- `CHECK (((length(TRIM(BOTH FROM specialty)) >= 1) AND (length(TRIM(BOTH FROM specialty)) <= 40)))`

## 사진과 인증

### captures

현장 촬영 요청별 인증 결과 · 테이블 · [열 8개](DATA_DICTIONARY.md#captures) · 최초 정의 [verification.sql](../db/verification.sql)

RLS 미사용

- `PRIMARY KEY (token)`
- `UNIQUE (member_id, issue_key)`
- `UNIQUE (member_id, submit_key)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (photo_id) REFERENCES food_assets(id)`
- `FOREIGN KEY (visit_id) REFERENCES visits(id)`
- `CHECK ((outcome = ANY (ARRAY['general'::text, 'pending'::text, 'verified'::text])))`
- 인덱스 `CREATE INDEX recent_captures ON food_diary.captures USING btree (member_id, issued_at) WHERE (outcome = 'verified'::text)`

### food_assets

음식 사진의 소유권과 중복 확인 정보 · 테이블 · [열 5개](DATA_DICTIONARY.md#food_assets) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (id, member_id)`
- `UNIQUE (sha256)`
- `UNIQUE (storage_key)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text))`
- 인덱스 `CREATE INDEX member_pattern_candidates ON food_diary.food_assets USING btree (member_id) WHERE (pattern_v1 IS NOT NULL)`
- 트리거 `CREATE TRIGGER check_food_object BEFORE INSERT ON food_diary.food_assets FOR EACH ROW EXECUTE FUNCTION guard_photo_attachment()`

### photo_signing

사진 검증용 서명 설정 · 테이블 · [열 2개](DATA_DICTIONARY.md#photo_signing) · 최초 정의 [visit-reviews.sql](../db/visit-reviews.sql)

RLS 미사용

- `PRIMARY KEY (singleton)`
- `CHECK ((secret ~ '^[0-9a-f]{64}$'::text))`
- `CHECK (singleton)`

### pilot_objects

시범 저장소의 비공개 사진 객체 · 테이블 · [열 8개](DATA_DICTIONARY.md#pilot_objects) · 최초 정의 [photo-pilot.sql](../db/photo-pilot.sql)

RLS 사용

- `PRIMARY KEY (path)`
- `FOREIGN KEY (owner_id) REFERENCES members(id)`
- `CHECK ((kind = ANY (ARRAY['food'::text, 'receipt'::text, 'menu'::text])))`
- `CHECK (((octet_length(pixels) >= 1) AND (octet_length(pixels) <= 1600000)))`
- 인덱스 `CREATE INDEX pilot_by_member ON food_diary.pilot_objects USING btree (owner_id)`

### retired_objects

복구에서 제외할 사진 객체 지문 · 테이블 · [열 2개](DATA_DICTIONARY.md#retired_objects) · 최초 정의 [photo-cleanup.sql](../db/photo-cleanup.sql)

RLS 미사용

- `PRIMARY KEY (fingerprint)`

### revisit_decisions

재방문 검토 대상의 방문별 결정 · 테이블 · [열 5개](DATA_DICTIONARY.md#revisit_decisions) · 최초 정의 [verification.sql](../db/verification.sql)

RLS 미사용

- `PRIMARY KEY (visit_id)`
- `FOREIGN KEY (reviewer) REFERENCES members(id)`
- `FOREIGN KEY (visit_id) REFERENCES visits(id)`
- `CHECK (((length(TRIM(BOTH FROM reason)) >= 1) AND (length(TRIM(BOTH FROM reason)) <= 500)))`

## 경험치와 미션

### contribution_credits

승인된 정보 기여별 지급 기록 · 테이블 · [열 7개](DATA_DICTIONARY.md#contribution_credits) · 최초 정의 [contributions.sql](../db/contributions.sql)

RLS 미사용

- `PRIMARY KEY (member_id, event_id)`
- `UNIQUE (member_id, kind, day, slot)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `CHECK (((slot >= 1) AND (slot <= 5)))`
- `CHECK ((xp > 0))`

### record_mission_credits

회원별 기록 미션의 기간별 지급 내역 · 테이블 · [열 6개](DATA_DICTIONARY.md#record_mission_credits) · 최초 정의 [growth.sql](../db/growth.sql)

RLS 미사용

- `PRIMARY KEY (member_id, mission, period_start)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `CHECK ((xp > 0))`

### visit_xp_days

회원과 보상일별 동시 지급 제어용 잠금 행 · 테이블 · [열 2개](DATA_DICTIONARY.md#visit_xp_days) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (member_id, activity_date)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`

### visit_xp_ledger

방문별 보상 종류마다 한 번 기록하는 원장 · 테이블 · [열 4개](DATA_DICTIONARY.md#visit_xp_ledger) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (visit_id, event_type)`
- `FOREIGN KEY (visit_id) REFERENCES visit_xp_slots(visit_id)`
- `CHECK ((((event_type = 'base'::text) AND (delta = 40)) OR ((event_type = 'gps_bonus'::text) AND (delta = 10)) OR ((event_type = 'revoked'::text) AND (delta = ANY (ARRAY['-40'::integer, '-50'::integer])))))`
- `CHECK ((event_type = ANY (ARRAY['base'::text, 'gps_bonus'::text, 'revoked'::text])))`

### visit_xp_slots

방문별 기본 보상 인정 순번 · 테이블 · [열 4개](DATA_DICTIONARY.md#visit_xp_slots) · 최초 정의 [core.sql](../db/core.sql)

RLS 미사용

- `PRIMARY KEY (visit_id)`
- `UNIQUE (member_id, activity_date, slot)`
- `FOREIGN KEY (visit_id, member_id, activity_date) REFERENCES visits(id, member_id, activity_date)`
- `CHECK (((slot >= 1) AND (slot <= 5)))`

## 공개 활동과 신고

### admin_audit

신고 처리 버전별 조치 이력 · 테이블 · [열 7개](DATA_DICTIONARY.md#admin_audit) · 최초 정의 [moderation.sql](../db/moderation.sql)

RLS 미사용

- `PRIMARY KEY (report_id, version)`
- `UNIQUE (actor, request_key)`
- `FOREIGN KEY (actor) REFERENCES members(id)`
- `FOREIGN KEY (report_id) REFERENCES reports(id)`
- `CHECK ((action = ANY (ARRAY['dismiss'::text, 'hide'::text, 'restore'::text, 'warn'::text, 'restrict'::text, 'revoke_xp'::text, 'hold_xp'::text, 'release_xp'::text, 'accept'::text, 'reject'::text])))`
- `CHECK (((length(TRIM(BOTH FROM reason)) >= 1) AND (length(TRIM(BOTH FROM reason)) <= 1000)))`

### appeals

제재에 대한 이의 신청과 처리 결과 · 테이블 · [열 9개](DATA_DICTIONARY.md#appeals) · 최초 정의 [sanctions.sql](../db/sanctions.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (member_id, request_key)`
- `UNIQUE (sanction_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (sanction_id) REFERENCES sanctions(id)`
- `CHECK ((decision = ANY (ARRAY['accept'::text, 'reject'::text])))`

### blocks

회원 간 차단 관계 · 테이블 · [열 2개](DATA_DICTIONARY.md#blocks) · 최초 정의 [public-feed.sql](../db/public-feed.sql)

RLS 미사용

- `PRIMARY KEY (blocker, blocked)`
- `FOREIGN KEY (blocked) REFERENCES members(id)`
- `FOREIGN KEY (blocker) REFERENCES members(id)`
- `CHECK ((blocker <> blocked))`

### comments

리뷰에 달린 댓글 한 건 · 테이블 · [열 9개](DATA_DICTIONARY.md#comments) · 최초 정의 [public-feed.sql](../db/public-feed.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (member_id, request_key)`
- `UNIQUE (seq)`
- `FOREIGN KEY (hidden_by_report) REFERENCES reports(id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (review_id) REFERENCES reviews(id)`
- `CHECK (((length(TRIM(BOTH FROM body)) >= 1) AND (length(TRIM(BOTH FROM body)) <= 500)))`
- 인덱스 `CREATE INDEX comments_by_review ON food_diary.comments USING btree (review_id, seq DESC) WHERE (hidden_at IS NULL)`
- 트리거 `CREATE TRIGGER guard_comments BEFORE INSERT ON food_diary.comments FOR EACH ROW EXECUTE FUNCTION guard_community_write()`

### follows

회원 간 팔로우 관계 · 테이블 · [열 2개](DATA_DICTIONARY.md#follows) · 최초 정의 [public-feed.sql](../db/public-feed.sql)

RLS 미사용

- `PRIMARY KEY (follower, followed)`
- `FOREIGN KEY (followed) REFERENCES members(id)`
- `FOREIGN KEY (follower) REFERENCES members(id)`
- `CHECK ((follower <> followed))`
- 트리거 `CREATE TRIGGER guard_follows BEFORE INSERT ON food_diary.follows FOR EACH ROW EXECUTE FUNCTION guard_community_write()`

### likes

리뷰에 대한 회원 한 명의 좋아요 · 테이블 · [열 2개](DATA_DICTIONARY.md#likes) · 최초 정의 [public-feed.sql](../db/public-feed.sql)

RLS 미사용

- `PRIMARY KEY (review_id, member_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (review_id) REFERENCES reviews(id)`
- 트리거 `CREATE TRIGGER guard_likes BEFORE INSERT ON food_diary.likes FOR EACH ROW EXECUTE FUNCTION guard_community_write()`

### reports

신고 한 건의 대상과 현재 처리 상태 · 테이블 · [열 10개](DATA_DICTIONARY.md#reports) · 최초 정의 [public-feed.sql](../db/public-feed.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (reporter, request_key)`
- `FOREIGN KEY (reporter) REFERENCES members(id)`
- `CHECK ((entity_type = ANY (ARRAY['review'::text, 'member'::text, 'comment'::text, 'store'::text, 'menu'::text])))`
- `CHECK (((length(TRIM(BOTH FROM reason)) >= 1) AND (length(TRIM(BOTH FROM reason)) <= 1000)))`
- `CHECK ((status = ANY (ARRAY['pending'::text, 'closed'::text])))`
- 인덱스 `CREATE UNIQUE INDEX reports_queue ON food_diary.reports USING btree (queue_no)`

### sanctions

신고에 따른 제재와 취소 이력 · 테이블 · [열 11개](DATA_DICTIONARY.md#sanctions) · 최초 정의 [sanctions.sql](../db/sanctions.sql)

RLS 미사용

- `PRIMARY KEY (id)`
- `UNIQUE (report_id)`
- `FOREIGN KEY (member_id) REFERENCES members(id)`
- `FOREIGN KEY (report_id) REFERENCES reports(id)`
- `FOREIGN KEY (visit_id) REFERENCES visits(id)`
- `CHECK (((kind = 'restrict'::text) = ((days IS NOT NULL) AND (expires_at IS NOT NULL))))`
- `CHECK (((kind = 'revoke_xp'::text) = ((visit_id IS NOT NULL) AND (xp IS NOT NULL))))`
- `CHECK (((days >= 1) AND (days <= 365)))`
- `CHECK ((kind = ANY (ARRAY['warn'::text, 'restrict'::text, 'revoke_xp'::text])))`
- 인덱스 `CREATE INDEX member_sanctions ON food_diary.sanctions USING btree (member_id, created_at DESC)`
- 인덱스 `CREATE UNIQUE INDEX one_active_reversal ON food_diary.sanctions USING btree (visit_id) WHERE ((kind = 'revoke_xp'::text) AND (overturned_at IS NULL))`

## 조회용 뷰

### active_xp_holds

최신 조치가 XP 보류인 미종결 리뷰 신고 · 뷰 · [열 3개](DATA_DICTIONARY.md#active_xp_holds) · 최초 정의 [sanctions.sql](../db/sanctions.sql)

### equivalent_menus

현재 메뉴와 자기 자신 또는 병합 전 동명 메뉴의 대응 · 뷰 · [열 2개](DATA_DICTIONARY.md#equivalent_menus) · 최초 정의 [menu-candidates.sql](../db/menu-candidates.sql)

### excluded_visit_xp

보류 또는 회수로 XP에서 제외하는 방문 · 뷰 · [열 1개](DATA_DICTIONARY.md#excluded_visit_xp) · 최초 정의 [sanctions.sql](../db/sanctions.sql)

### monthly_spend

삭제되지 않은 리뷰가 있는 방문의 월별 합계 · 뷰 · [열 5개](DATA_DICTIONARY.md#monthly_spend) · 최초 정의 [core.sql](../db/core.sql)

### recovery_manifest

복구 후보 사진의 객체 지문과 내용 검증값 · 뷰 · [열 2개](DATA_DICTIONARY.md#recovery_manifest) · 최초 정의 [photo-cleanup.sql](../db/photo-cleanup.sql)
