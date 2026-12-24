# 푸드다이어리 DB 변경 이력

[설계 안내](data.md) · [관계도](ERD.md) · [테이블 명세](TABLE_SPEC.md) · [데이터 사전](DATA_DICTIONARY.md) · [운영 절차](rollout.md)

## 현재 상태

**2026-12-24 한국 시간 기준** · 운영 반영 대기 SQL은 0건입니다. [DEV-102 위치 알림](../db/location-reports.sql)은 12월 24일 적용했습니다. [UI-055–067](../db/ui-improvements.sql)은 12월 22일 적용했습니다. [DEV-097 정기 삭제](../db/retention.sql)는 12월 22일 적용했습니다. [DEV-095 위치 후보](../db/store-location-candidates.sql)는 12월 22일 적용을 확인했고, DEV-092는 [사용자의 실행 완료 보고](../PROGRESS.md)를 근거로 기록했습니다. 운영 DB 직접 조회와 [휴대폰 검증](../BACKLOG.md#2-sql-및-휴대폰-확인-대기)은 별개입니다.

| 작업 | 저장소 변경 | 운영 상태와 확인 근거 |
|---|---|---|
| UI-055–067 · 12월 22일 | [화면 개선](../db/ui-improvements.sql) · `reviews.menu_id` NULL 허용과 `reviews.custom_menu` 추가(둘 중 하나 필수, 직접 적은 이름은 비공개만), 메뉴 승인 시 같은 이름의 리뷰를 연결하는 트리거, `food_diary_save_custom_review`·`food_diary_admin_pending` 추가. 달력·방문 리뷰·방문 상세·공개 리뷰·이용 내역·신고 목록 함수에 메뉴 이름, 리뷰 수, 댓글 수, 조치 대상, 공개 사진 ID 추가 | **12월 22일 운영 적용 완료**(Ryan 승인, Claude가 관리 API로 실행. 기존 리뷰 내용 동일, 함수 권한, 백업·격리 복원 확인) · 기존 행 변경 없음. 적용 전에는 앱이 새 입력칸과 숫자를 숨기고 기존 동작 유지. 복구: 이전 앱·Worker로 돌리고 추가한 열·함수는 유지. 직접 적은 리뷰가 남아 있으면 `menu_id` 필수로 되돌릴 수 없음. 검증: [격리 DB·Worker 테스트](../verify/ui-improvements.test.mjs) · [QA-133](acceptance.md#qa-133) |
| DEV-097 · 12월 22일 | [1년 보관 기록 정기 삭제](../db/retention.sql) · 삭제 함수 `purge_expired`와 건수 조회 `retention_due`, 매일 한국 시간 04:30 pg_cron 예약. `sanctions.report_id` NULL 허용, `food_diary_sanctions`는 신고가 지워진 제재도 표시, `food_diary_appeal`은 신고가 지워졌으면 결정 기록용 신고를 새로 생성 | **12월 22일 운영 적용 완료**(Ryan 승인, Claude가 관리 API로 실행. 예약 활성·대상 0건·회원 권한 거절 확인) · 적용 직전 조회에서 신고·감사·제재·이의·재방문 판정·탈퇴 모두 0건. 적용 때 대상이 1건이라도 있으면 전체 취소. 삭제한 기록은 되돌릴 수 없고, 중지는 [예약 해제](rollout.md#dev-097-정기-삭제-적용). 검증: [격리 DB 테스트](../verify/retention.test.mjs) · [QA-134](acceptance.md#qa-134) |
| DEV-102 · 12월 24일 | [위치 알림](../db/location-reports.sql) · `store_location_candidates.wrong_reported` 추가, `food_diary_register_store_at`에 선택 인자 `wrong_input` 추가(공공데이터 위치일 때만), 담당자용 `food_diary_location_reports`, 위치 검토 후보에 `wrongReports`, 관리 대기 건수에 `locations`. 마지막 위치 검토 뒤 알림만 셈 | **12월 24일 운영 적용 완료**(Ryan 승인 후 Claude가 관리 API로 실행, 직전 일일 백업 성공 확인. 적용 후 함수 인자·권한 확인, 되돌리는 트랜잭션에서 알림 1건이 위치 알림 목록·대기 건수·위치 검토에 잡히는 것 확인) · 기존 후보는 알림 없음으로 채워짐. 적용 전에도 Worker가 알림 없이 후보로 등록. 복구: [store-location-candidates.sql](../db/store-location-candidates.sql)과 [ui-improvements.sql](../db/ui-improvements.sql)의 해당 함수 재실행 후 열 삭제. 검증: [격리 DB 테스트](../verify/location-reports.test.mjs) · [QA-139](acceptance.md#qa-139) |
| DEV-095 · 12월 22일 | [위치 후보](../db/store-location-candidates.sql) · `store_location_candidates` 추가, 바로 등록 때 지도에서 확인한 좌표를 후보로 저장하는 `food_diary_register_store_at`, 위치 검토 `food_diary_location`에 최신 후보·개수 추가. 확정 좌표 `store_locations`·위치 인증은 그대로 | **12월 22일 운영 SQL 실행 완료**(Ryan 실행, 관리 API 읽기 조회로 표·함수·검토 함수 후보 표시 확인) · 기존 데이터 영향 없음(새 테이블·함수, 기존 함수 반환에 키 추가). 적용 전에도 Worker가 좌표 없이 등록으로 되돌아감. 복구: 새 함수·테이블 삭제 후 [location-review.sql](../db/location-review.sql)의 `food_diary_location` 재실행. 검증: [격리 DB 테스트](../verify/store-location-candidates.test.mjs) · [QA-131](acceptance.md#qa-131) |
| STEP-027 · 12월 17일 | SQL에서 관계도·명세·사전을 생성하고 변경 이력을 정리 | 문서와 검증 도구만 변경. 배포·SQL 실행 불필요 |
| DEV-092 · 12월 17일 | [평가 태그](../db/review-tags.sql) · 기존 `reviews.tags` 활용, `review_requests.initial_tags` 추가, 태그 검증·저장·편집·조회 함수 변경 | **12월 18일 운영 SQL 실행 완료 보고** · 실기기 저장·수정·재조회 확인 대기. [적용·복귀 절차](rollout.md#dev-092-평가-태그-적용) 및 [QA-125](acceptance.md#리뷰와-뒤로가기) |
| DEV-073 · 12월 16일 | [주변 식당](../db/nearby.sql) · 확인된 식당 위치를 반올림해 읽는 RPC 추가 | 적용 완료 기록 · 비회원 요청 HTTP 200. 새 테이블 없음 |
| DEV-071 · 12월 16일 | [네이버 검색 설정](../db/enable-naver-search.sql) · 공용 한도 일 1,000회 | 사용자 실행 완료 기록 · 설정 행 변경. 문서 생성 시 실행하지 않음 |
| 12월 13일 · 사진·예산·즐겨찾기 | [2단계](../db/phase2.sql) → [사진 시범](../db/photo-pilot.sql) → [일괄 변경](../db/diary-update.sql) | 사진 시범 활성화와 일괄 SQL 실행 완료 기록. [이전 경로](rollout.md#gps예산맛집-관리-일괄-적용)와 중복 실행하지 않음 |
| 12월 13일 · 초기 전환 | [통합 SQL](../db/rollout.sql)과 [비회원 검색](../db/guest-search.sql) | [운영 전환 완료 기록](rollout.md#운영-웹-지도-유지). 기존 운영 환경에 재실행하지 않음 |

### DEV-092 적용 전후

- 기존 리뷰와 XP는 유지합니다. 추가 열은 NULL을 허용합니다. 이전 생성 요청에 태그 정보가 없으면 빈 선택으로 해석합니다.
- 태그 선택을 바꾼 뒤 최초 등록을 재시도해도 현재 태그가 되돌아가면 안 됩니다. 타인 수정 거부, 동시 수정 충돌, 비공개 리뷰 노출 차단도 확인합니다.
- 장애 시 이전 앱·Worker로 복귀하고 추가 열과 함수는 유지합니다. 운영 적용 결과와 확인일은 실제 확인 후 이 표와 진행 기록에 반영합니다.

## 변경 흐름과 SQL 원본

아래는 Git에 들어온 날짜(한국 시간)를 기준으로 묶은 주요 변경입니다. 운영 실행 순서는 위의 운영 절차를 따릅니다. 같은 SQL을 묶음과 개별 파일로 반복 집계하지 않습니다.

| 날짜 | 영역 | 변경과 근거 |
|---|---|---|
| 12월 11일 | 방문과 보상 | [핵심 구조](../db/core.sql)에서 회원·식당·메뉴·방문·음식 사진·리뷰·방문 XP와 월별 뷰 정의. [회원별 방문](../db/supabase-visits.sql)과 [식당 등록](../db/register-store.sql) 추가 |
| 12월 11–12일 | 메뉴와 지출 조회 | [메뉴 후보·결정·가격·투표](../db/menu-candidates.sql), [방문 달력](../db/visit-calendar.sql). 가격은 승인된 제안과 결정 시각으로 조회 |
| 12월 12일 | 프로필과 공개 활동 | [프로필·역할](../db/profile.sql), [사진 검증과 리뷰 재시도](../db/visit-reviews.sql), [피드·차단](../db/public-feed.sql), [팔로우·좋아요·댓글·신고](../db/social.sql) |
| 12월 12–13일 | 신고 처리 | [버전별 감사 기록](../db/moderation.sql), [제재·이의·XP 보류와 회수](../db/sanctions.sql) |
| 12월 12일 | 인증과 성장 | [촬영 인증·재방문](../db/verification.sql), [지역 계층과 랭킹](../db/rankings.sql), [미션 지급](../db/growth.sql), [메뉴판 사진](../db/menu-boards.sql), [영수증 교체](../db/receipts.sql) |
| 12월 12–13일 | 식당 정보 관리 | [병합·이전·폐업](../db/store-history.sql), [위치 검토](../db/location-review.sql), [신규 등록·정정 제안](../db/store-submissions.sql) |
| 12월 13일 | 복구·탈퇴·외부 검색 | [사진 정리와 복구](../db/photo-cleanup.sql), [탈퇴 확인과 정리](../db/withdrawal.sql), [기여 XP](../db/contributions.sql), [네이버 사용량 제어](../db/naver.sql) |
| 12월 13일 | 통합과 후속 기능 | [통합 생성기](../scripts/pending_sql.mjs)로 만든 `rollout.sql`, 비회원 검색, 방문 수정·삭제 키·즐겨찾기, 사진 시범 저장소. [GPS](../db/gps-pilot.sql)와 [월 예산](../db/monthly-budget.sql)을 [두 기능 묶음](../db/gps-and-budget.sql)으로 통합한 뒤 [즐겨찾기 상세](../db/favorite-details.sql)까지 `diary-update.sql`에 포함 |

## 이후 기록 방법

같은 작업에서 변경일·작업 번호·SQL 링크·변경 목적·기존 행과 권한에 미치는 영향·로컬 검증·운영 적용 여부와 근거·복구 방법을 기록합니다. 적용 대기는 확인일과 결과가 생기면 갱신합니다. 운영자가 직접 수행하는 데이터 변경도 기록하되 실제 값과 인증 정보는 남기지 않습니다. [공통 규칙](../AGENTS.md#09-데이터베이스와-sql)
