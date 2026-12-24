# 사용자와 운영자 권한표

[API 요청별 접근](api.md#운영-worker-api-목록) · [보안 기준](SECURITY.md) · [관리 권한 회수 검증](acceptance.md#관리-권한-회수와-개인정보-보호)

**관리자도 다른 회원의 영수증을 열 수 없습니다.** 공개 범위, 소유권, 역할, 대상 상태를 함께 검사합니다. 표는 [운영 Worker](../worker/supabase.mjs)와 저장소 SQL의 권한을 설명합니다. 운영 계정의 실제 권한 배정은 별도 확인 대상입니다.

## 회원 기능

[운영자 역할](../db/profile.sql)은 회원에게 추가됩니다. 아래의 본인 조건은 감사자와 관리자에게도 적용됩니다. 비회원은 인증 헤더 없이 공개 경로를 사용합니다.

| 기능 | 비회원 | 로그인 회원 | 데이터 범위와 근거 |
|---|---|---|---|
| 자체 검색·식당 상세·주변 검색 | 허용 | 허용 | [비회원 검색](../db/guest-search.sql)은 검색어 필수. [주변 검색](../db/nearby.sql)은 검토한 영업 중 식당의 공개 좌표만 사용 |
| 네이버 지역 검색 | 조건부 | 조건부 | [기능 설정과 공용 한도](COST.md) 충족 시 일시 조회 |
| 공개 피드·상세·음식 사진·댓글 조회 | 허용 | 허용 | [공개 조건](../db/public-feed.sql)과 [댓글](../db/social.sql) 확인. 삭제·숨김·비공개 제외, 로그인 시 차단 관계 적용 |
| 순위·지역 목록 | 허용 | 허용 | [공개 순위](../db/rankings.sql)만 조회. 다른 회원의 결제액·개인 XP 원장 제외 |
| 프로필·방문·지출·달력·예산·즐겨찾기 | 불가 | 본인 | [방문](../db/supabase-visits.sql), [개인 기록](../db/phase2.sql), [예산](../db/monthly-budget.sql), [즐겨찾기](../db/favorite-details.sql) |
| 리뷰 작성·수정·삭제·공개 변경·방문 인증 | 불가 | 본인 | [방문과 사진 소유권](../db/visit-reviews.sql), [촬영과 인증](../db/verification.sql) 확인 |
| 개인 사진·영수증 읽기 | 불가 | 본인 | 삭제되지 않은 내 리뷰의 [사진](../db/visit-reviews.sql)과 내 방문에 현재 연결된 [영수증](../db/receipts.sql)만 허용 |
| 식당 직접 등록·메뉴 제안·투표 | 불가 | 조건부 | [식당 등록](../db/register-store.sql), [메뉴 후보](../db/menu-candidates.sql). 본인 제안 투표 금지 |
| 팔로우·좋아요·댓글 쓰기·차단·신고 | 불가 | 조건부 | [대상과 차단 관계](../db/social.sql), [이용 제한](../db/sanctions.sql) 등을 동작별로 확인 |
| 제재 내역·이의 신청·탈퇴 | 불가 | 본인 | [본인 제재](../db/sanctions.sql)만 이의 신청. [탈퇴](../db/withdrawal.sql)는 같은 계정으로 재인증 필요 |

## 운영 기능

`/v1/admin` 아래 15개 요청의 권한입니다. **비회원과 운영 역할 없는 회원은 전부 접근할 수 없습니다.** 감사자(`auditor`)와 관리 담당자(`moderator`)는 [staff](TABLE_SPEC.md#staff)의 서로 다른 역할입니다. 주소에서 공통 접두사 `/v1/admin`을 생략했습니다.

| 요청 | 감사자 | 관리 담당자 | 제약과 근거 |
|---|---|---|---|
| `GET /pending` | 신고·이의 건수 | 전체 건수 | [대기 건수](../db/ui-improvements.sql)만 제공, 내용 없음 |
| `GET /reports` | 조회 | 조회 | [신고 목록](../db/moderation.sql). 적격 공개 사진의 유사도 비교 정보는 담당자에게만 조건부 제공. [공개 중인 리뷰의 사진 ID](../db/ui-improvements.sql)만 제공 |
| `POST /reports/{reportId}/actions` | 불가 | 처리 | [조치와 감사 기록](../db/moderation.sql), [제재·XP 처리](../db/sanctions.sql). 신고 버전과 처리 사유 확인 |
| `GET /appeals` | 조회 | 조회 | [처리 대기 중인 이의 신청](../db/sanctions.sql) |
| `POST /appeals/{appealId}/actions` | 불가 | 처리 | [수용·기각 결정](../db/sanctions.sql)과 신고 버전 확인 |
| `GET /menus` | 불가 | 조회 | [타인의 미결 메뉴 제안](../db/menu-boards.sql) |
| `POST /menus/{candidateId}` | 불가 | 처리 | [자기 승인 금지](../db/menu-boards.sql). 결정 완료 후 다른 내용으로 재처리 불가 |
| `GET /revisits` | 불가 | 조회 | [재방문 검토 목록](../db/location-review.sql) |
| `PUT /revisits/{visitId}` | 불가 | 처리 | [재방문 결정](../db/verification.sql)과 사유 기록 |
| `GET /location-reports` | 불가 | 조회 | [‘위치가 달라요’ 알림이 있는 식당](../db/location-reports.sql)의 이름·주소·알림 수만, 알린 회원은 제외 |
| `GET /store-locations/{storeId}` | 조회 | 조회 | [영업 중 식당의 좌표와 검토 근거](../db/location-review.sql), 회원 위치 후보의 최근 좌표·개수([작성자 제외](../db/store-location-candidates.sql)) |
| `PUT /store-locations/{storeId}` | 불가 | 처리 | [지역·좌표·버전과 사유 확인](../db/location-review.sql) |
| `GET /store-submissions` | 처리 이력만 | 이력과 타인 미결 건 | [식당 신청](../db/store-submissions.sql). 제안 좌표와 증거 사진 ID는 담당자 미결 건만 제공 |
| `PUT /store-submissions/{submissionId}` | 불가 | 처리 | [등록·정정 심사](../db/store-submissions.sql). 자기 심사 금지 |
| `GET /stores` | 조회 | 조회 | [식당 변경 이력](../db/store-history.sql) |
| `POST /stores/{storeId}` | 불가 | 처리 | [병합·이전·폐업](../db/store-history.sql) 사유와 대상 확인 |

[메뉴판 사진](../db/menu-boards.sql)은 작성자 또는 미결 건 담당자가 조회합니다. [간판 사진](../db/store-submissions.sql)도 작성자 또는 미결 건 담당자 검사를 거칩니다. 현재 사진 시범 모드에서는 간판 업로드·조회와 증거를 첨부한 식당 신청이 비활성입니다. 현재 시범 모드에서는 [식당 직접 등록](../db/register-store.sql)을 사용합니다. 별도 사진 서명 설정 행이 생기면 이 등록 함수는 접근을 거부하므로 저장소 전환 때 등록 경로도 확인합니다.

## 권한 변경 검증

1. [역할 검사](../verify/admin-access.test.mjs)에서 일반 회원, 감사자, 담당자를 구분하고 허용과 거부를 모두 검사합니다. 일반 기능은 소유자와 타인의 요청을 비교합니다.
2. 화면을 연 상태에서 권한을 회수하면 이후 서버 요청이 거부되고 이전 관리 자료가 화면에서 제거되는지 [QA-105](acceptance.md#관리-권한-회수와-개인정보-보호)로 확인합니다.
3. [탈퇴 처리](../db/withdrawal.sql) 후 기존 세션의 접근 차단과 역할 삭제를 확인합니다. 탈퇴 회원의 잔여 역할과 신고 버전별 감사 이력 누락은 [읽기 전용 집계](../scripts/check_admin_audit.sql)로 구분합니다. [QA-105-TC06–TC08](acceptance.md#탈퇴-잔여-역할과-감사-이력-집계)에서 격리 DB와 운영 DB(2026-12-21, 이상 0건)를 확인했습니다. Supabase 대시보드 구성원은 소유자 1명입니다.
