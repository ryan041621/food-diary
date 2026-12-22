# 푸드다이어리 테이블 관계도

[설계 안내](data.md) · [관계도](ERD.md) · [테이블 명세](TABLE_SPEC.md) · [데이터 사전](DATA_DICTIONARY.md) · [변경 이력과 운영 상태](DB_CHANGELOG.md)

저장소 SQL을 빈 로컬 DB에 적용한 `food_diary` 스키마입니다. 테이블 44개(열 264개), 외래키 69개, 뷰 5개(출력 열 13개)를 포함합니다.

> 운영 적용 대기분까지 포함합니다. 실제 반영 여부는 [변경 이력](DB_CHANGELOG.md)에서 확인하세요. [생성기](../scripts/db-docs.mjs)와 [용어 정의](../scripts/db-terms.mjs)를 수정한 뒤 `node scripts/db-docs.mjs`로 갱신합니다.

## 방문 한 건이 연결하는 정보

회원이 한 식당에서 메뉴 두 개를 먹고 각각 리뷰를 쓰면 방문 1행, 리뷰 2행, 음식 사진 2행이 연결됩니다. 결제 총액은 방문 1행에만 있습니다. 리뷰를 나중에 쓰면 그전까지는 리뷰가 0행입니다.

```mermaid
erDiagram
    members ||--o{ visits : records
    stores ||--o{ visits : receives
    stores ||--o{ menus : offers
    visits ||--o{ reviews : contains
    menus ||--o{ reviews : identifies
    food_assets ||--o| reviews : illustrates
    visits ||--o{ receipts : retains
    visits ||--o| visit_xp_slots : earns
    visit_xp_slots ||--o{ visit_xp_ledger : records
```

영수증은 교체 이력까지 여러 건이지만 현재 연결은 [부분 유일 인덱스](TABLE_SPEC.md#receipts)로 최대 한 장입니다. [보상 순번](TABLE_SPEC.md#visit_xp_slots)은 한 방문에 최대 하나이고, 하루 다섯 순번을 다 써도 리뷰는 계속 작성할 수 있습니다.

## 영역별 전체 외래키

화살표는 외래키를 가진 자식에서 참조하는 부모로 향합니다. 각 테이블은 자기 영역에서 한 번 정의하고, 다른 영역의 참조 대상은 다시 표시합니다. 선이 없는 상자는 해당 테이블에서 나가는 외래키가 없다는 뜻입니다.

표의 **부모 수**는 자식 한 행이 참조하는 부모 행 수, **자식 수**는 부모 한 행을 참조할 수 있는 자식 행 수입니다. 기본키·유일 제약과 NULL 허용 여부를 기준으로 합니다. 개별 조건과 서비스 한도는 [명세](TABLE_SPEC.md)에서 확인합니다.

### 회원과 계정

```mermaid
flowchart LR
    members["members"]
    staff["staff"]
    staff -->|"member_id"| members
    withdrawal_challenges["withdrawal_challenges"]
    withdrawals["withdrawals"]
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [staff](TABLE_SPEC.md#staff) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–1 |

### 방문과 개인 기록

```mermaid
flowchart LR
    deleted_keys["deleted_keys"]
    deleted_keys -->|"member_id"| members
    monthly_budgets["monthly_budgets"]
    monthly_budgets -->|"member_id"| members
    receipts["receipts"]
    receipts -->|"member_id"| members
    receipts -->|"visit_id"| visits
    review_requests["review_requests"]
    review_requests -->|"member_id"| members
    reviews["reviews"]
    reviews -->|"food_asset_id, member_id"| food_assets
    reviews -->|"hidden_by_report"| reports
    reviews -->|"menu_id, store_id"| menus
    reviews -->|"visit_id, member_id, store_id"| visits
    saved_stores["saved_stores"]
    saved_stores -->|"member_id"| members
    saved_stores -->|"store_id"| stores
    visits["visits"]
    visits -->|"member_id"| members
    visits -->|"store_id"| stores
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [deleted_keys](TABLE_SPEC.md#deleted_keys) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [monthly_budgets](TABLE_SPEC.md#monthly_budgets) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [receipts](TABLE_SPEC.md#receipts) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [receipts](TABLE_SPEC.md#receipts) · `visit_id` | [visits](TABLE_SPEC.md#visits) · `id` | 1 | 0–N |
| [review_requests](TABLE_SPEC.md#review_requests) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [reviews](TABLE_SPEC.md#reviews) · `food_asset_id, member_id` | [food_assets](TABLE_SPEC.md#food_assets) · `id, member_id` | 1 | 0–1 |
| [reviews](TABLE_SPEC.md#reviews) · `hidden_by_report` | [reports](TABLE_SPEC.md#reports) · `id` | 0–1 | 0–N |
| [reviews](TABLE_SPEC.md#reviews) · `menu_id, store_id` | [menus](TABLE_SPEC.md#menus) · `id, store_id` | 0–1 | 0–N |
| [reviews](TABLE_SPEC.md#reviews) · `visit_id, member_id, store_id` | [visits](TABLE_SPEC.md#visits) · `id, member_id, store_id` | 1 | 0–N |
| [saved_stores](TABLE_SPEC.md#saved_stores) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [saved_stores](TABLE_SPEC.md#saved_stores) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |
| [visits](TABLE_SPEC.md#visits) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [visits](TABLE_SPEC.md#visits) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |

### 식당과 지역

```mermaid
flowchart LR
    location_history["location_history"]
    location_history -->|"region_id"| regions
    location_history -->|"reviewer"| members
    location_history -->|"store_id"| stores
    naver_budget["naver_budget"]
    regions["regions"]
    regions -->|"parent_id, parent_depth"| regions
    store_events["store_events"]
    store_events -->|"actor"| members
    store_events -->|"source_id"| stores
    store_events -->|"target_id"| stores
    store_location_candidates["store_location_candidates"]
    store_location_candidates -->|"author"| members
    store_location_candidates -->|"store_id"| stores
    store_locations["store_locations"]
    store_locations -->|"store_id"| stores
    store_submissions["store_submissions"]
    store_submissions -->|"author"| members
    store_submissions -->|"correction_id"| stores
    store_submissions -->|"reviewer"| members
    store_submissions -->|"store_id"| stores
    stores["stores"]
    stores -->|"canonical_id"| stores
    visit_regions["visit_regions"]
    visit_regions -->|"district"| regions
    visit_regions -->|"neighborhood"| regions
    visit_regions -->|"province"| regions
    visit_regions -->|"visit_id"| visits
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [location_history](TABLE_SPEC.md#location_history) · `region_id` | [regions](TABLE_SPEC.md#regions) · `id` | 1 | 0–N |
| [location_history](TABLE_SPEC.md#location_history) · `reviewer` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [location_history](TABLE_SPEC.md#location_history) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |
| [regions](TABLE_SPEC.md#regions) · `parent_id, parent_depth` | [regions](TABLE_SPEC.md#regions) · `id, depth` | 0–1 | 0–N |
| [store_events](TABLE_SPEC.md#store_events) · `actor` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [store_events](TABLE_SPEC.md#store_events) · `source_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–1 |
| [store_events](TABLE_SPEC.md#store_events) · `target_id` | [stores](TABLE_SPEC.md#stores) · `id` | 0–1 | 0–N |
| [store_location_candidates](TABLE_SPEC.md#store_location_candidates) · `author` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [store_location_candidates](TABLE_SPEC.md#store_location_candidates) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |
| [store_locations](TABLE_SPEC.md#store_locations) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–1 |
| [store_submissions](TABLE_SPEC.md#store_submissions) · `author` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [store_submissions](TABLE_SPEC.md#store_submissions) · `correction_id` | [stores](TABLE_SPEC.md#stores) · `id` | 0–1 | 0–N |
| [store_submissions](TABLE_SPEC.md#store_submissions) · `reviewer` | [members](TABLE_SPEC.md#members) · `id` | 0–1 | 0–N |
| [store_submissions](TABLE_SPEC.md#store_submissions) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 0–1 | 0–N |
| [stores](TABLE_SPEC.md#stores) · `canonical_id` | [stores](TABLE_SPEC.md#stores) · `id` | 0–1 | 0–N |
| [visit_regions](TABLE_SPEC.md#visit_regions) · `district` | [regions](TABLE_SPEC.md#regions) · `id` | 1 | 0–N |
| [visit_regions](TABLE_SPEC.md#visit_regions) · `neighborhood` | [regions](TABLE_SPEC.md#regions) · `id` | 1 | 0–N |
| [visit_regions](TABLE_SPEC.md#visit_regions) · `province` | [regions](TABLE_SPEC.md#regions) · `id` | 1 | 0–N |
| [visit_regions](TABLE_SPEC.md#visit_regions) · `visit_id` | [visits](TABLE_SPEC.md#visits) · `id` | 1 | 0–1 |

### 메뉴와 가격 제안

```mermaid
flowchart LR
    menu_boards["menu_boards"]
    menu_boards -->|"candidate_id"| menu_candidates
    menu_candidates["menu_candidates"]
    menu_candidates -->|"store_id"| stores
    menu_decisions["menu_decisions"]
    menu_decisions -->|"candidate_id"| menu_candidates
    menu_decisions -->|"menu_id"| menus
    menu_decisions -->|"moderator_id"| members
    menu_votes["menu_votes"]
    menu_votes -->|"candidate_id"| menu_candidates
    menus["menus"]
    menus -->|"store_id"| stores
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [menu_boards](TABLE_SPEC.md#menu_boards) · `candidate_id` | [menu_candidates](TABLE_SPEC.md#menu_candidates) · `id` | 1 | 0–N |
| [menu_candidates](TABLE_SPEC.md#menu_candidates) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |
| [menu_decisions](TABLE_SPEC.md#menu_decisions) · `candidate_id` | [menu_candidates](TABLE_SPEC.md#menu_candidates) · `id` | 1 | 0–1 |
| [menu_decisions](TABLE_SPEC.md#menu_decisions) · `menu_id` | [menus](TABLE_SPEC.md#menus) · `id` | 0–1 | 0–N |
| [menu_decisions](TABLE_SPEC.md#menu_decisions) · `moderator_id` | [members](TABLE_SPEC.md#members) · `id` | 0–1 | 0–N |
| [menu_votes](TABLE_SPEC.md#menu_votes) · `candidate_id` | [menu_candidates](TABLE_SPEC.md#menu_candidates) · `id` | 1 | 0–N |
| [menus](TABLE_SPEC.md#menus) · `store_id` | [stores](TABLE_SPEC.md#stores) · `id` | 1 | 0–N |

### 사진과 인증

```mermaid
flowchart LR
    captures["captures"]
    captures -->|"member_id"| members
    captures -->|"photo_id"| food_assets
    captures -->|"visit_id"| visits
    food_assets["food_assets"]
    food_assets -->|"member_id"| members
    photo_signing["photo_signing"]
    pilot_objects["pilot_objects"]
    pilot_objects -->|"owner_id"| members
    retired_objects["retired_objects"]
    revisit_decisions["revisit_decisions"]
    revisit_decisions -->|"reviewer"| members
    revisit_decisions -->|"visit_id"| visits
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [captures](TABLE_SPEC.md#captures) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [captures](TABLE_SPEC.md#captures) · `photo_id` | [food_assets](TABLE_SPEC.md#food_assets) · `id` | 0–1 | 0–N |
| [captures](TABLE_SPEC.md#captures) · `visit_id` | [visits](TABLE_SPEC.md#visits) · `id` | 1 | 0–N |
| [food_assets](TABLE_SPEC.md#food_assets) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [pilot_objects](TABLE_SPEC.md#pilot_objects) · `owner_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [revisit_decisions](TABLE_SPEC.md#revisit_decisions) · `reviewer` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [revisit_decisions](TABLE_SPEC.md#revisit_decisions) · `visit_id` | [visits](TABLE_SPEC.md#visits) · `id` | 1 | 0–1 |

### 경험치와 미션

```mermaid
flowchart LR
    contribution_credits["contribution_credits"]
    contribution_credits -->|"member_id"| members
    record_mission_credits["record_mission_credits"]
    record_mission_credits -->|"member_id"| members
    visit_xp_days["visit_xp_days"]
    visit_xp_days -->|"member_id"| members
    visit_xp_ledger["visit_xp_ledger"]
    visit_xp_ledger -->|"visit_id"| visit_xp_slots
    visit_xp_slots["visit_xp_slots"]
    visit_xp_slots -->|"visit_id, member_id, activity_date"| visits
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [contribution_credits](TABLE_SPEC.md#contribution_credits) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [record_mission_credits](TABLE_SPEC.md#record_mission_credits) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [visit_xp_days](TABLE_SPEC.md#visit_xp_days) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [visit_xp_ledger](TABLE_SPEC.md#visit_xp_ledger) · `visit_id` | [visit_xp_slots](TABLE_SPEC.md#visit_xp_slots) · `visit_id` | 1 | 0–N |
| [visit_xp_slots](TABLE_SPEC.md#visit_xp_slots) · `visit_id, member_id, activity_date` | [visits](TABLE_SPEC.md#visits) · `id, member_id, activity_date` | 1 | 0–1 |

### 공개 활동과 신고

```mermaid
flowchart LR
    admin_audit["admin_audit"]
    admin_audit -->|"actor"| members
    admin_audit -->|"report_id"| reports
    appeals["appeals"]
    appeals -->|"member_id"| members
    appeals -->|"sanction_id"| sanctions
    blocks["blocks"]
    blocks -->|"blocked"| members
    blocks -->|"blocker"| members
    comments["comments"]
    comments -->|"hidden_by_report"| reports
    comments -->|"member_id"| members
    comments -->|"review_id"| reviews
    follows["follows"]
    follows -->|"followed"| members
    follows -->|"follower"| members
    likes["likes"]
    likes -->|"member_id"| members
    likes -->|"review_id"| reviews
    reports["reports"]
    reports -->|"reporter"| members
    sanctions["sanctions"]
    sanctions -->|"member_id"| members
    sanctions -->|"report_id"| reports
    sanctions -->|"visit_id"| visits
```

| 자식 · 외래키 | 부모 · 참조 열 | 부모 수 | 자식 수 |
|---|---|---|---|
| [admin_audit](TABLE_SPEC.md#admin_audit) · `actor` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [admin_audit](TABLE_SPEC.md#admin_audit) · `report_id` | [reports](TABLE_SPEC.md#reports) · `id` | 1 | 0–N |
| [appeals](TABLE_SPEC.md#appeals) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [appeals](TABLE_SPEC.md#appeals) · `sanction_id` | [sanctions](TABLE_SPEC.md#sanctions) · `id` | 1 | 0–1 |
| [blocks](TABLE_SPEC.md#blocks) · `blocked` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [blocks](TABLE_SPEC.md#blocks) · `blocker` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [comments](TABLE_SPEC.md#comments) · `hidden_by_report` | [reports](TABLE_SPEC.md#reports) · `id` | 0–1 | 0–N |
| [comments](TABLE_SPEC.md#comments) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [comments](TABLE_SPEC.md#comments) · `review_id` | [reviews](TABLE_SPEC.md#reviews) · `id` | 1 | 0–N |
| [follows](TABLE_SPEC.md#follows) · `followed` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [follows](TABLE_SPEC.md#follows) · `follower` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [likes](TABLE_SPEC.md#likes) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [likes](TABLE_SPEC.md#likes) · `review_id` | [reviews](TABLE_SPEC.md#reviews) · `id` | 1 | 0–N |
| [reports](TABLE_SPEC.md#reports) · `reporter` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [sanctions](TABLE_SPEC.md#sanctions) · `member_id` | [members](TABLE_SPEC.md#members) · `id` | 1 | 0–N |
| [sanctions](TABLE_SPEC.md#sanctions) · `report_id` | [reports](TABLE_SPEC.md#reports) · `id` | 0–1 | 0–1 |
| [sanctions](TABLE_SPEC.md#sanctions) · `visit_id` | [visits](TABLE_SPEC.md#visits) · `id` | 0–1 | 0–N |

## 외래키 없이 연결하는 정보

- Supabase Auth의 사용자 ID를 `members.id`에 사용합니다. `withdrawals.member_id`와 `withdrawal_challenges.member_id`는 회원 외래키 없이 인증 사용자를 식별합니다. [접근 차단](../db/supabase-visits.sql)
- `stores.region_id`는 [방문 지역 기록](../db/rankings.sql)에서 `regions.id`와 조인합니다. 프로필의 `members.region_id`도 직접 외래키가 없습니다.
- `reports.entity_type`에 따라 `entity_id`의 대상이 리뷰·댓글·회원·식당·메뉴로 달라집니다. [신고 처리](../db/moderation.sql)
- 메뉴 제안자 `contributor_id`와 투표자 `voter_id`는 [메뉴 제안 함수](../db/menu-candidates.sql)에서 인증 주체와 대조합니다.
- [사진 객체](../db/photo-pilot.sql)는 종류와 경로로 연결합니다. [XP 일별 잠금](../db/core.sql)은 회원·기준일을 사용하며 지급 순번에서 잠금 행으로 향하는 외래키는 없습니다.

조회용 뷰의 목적과 출력은 [테이블 명세](TABLE_SPEC.md#조회용-뷰)에서 확인합니다.
