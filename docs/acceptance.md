# MVP 검증 기록

[인수 조건](requirements.md#MVP-인수-조건)의 각 항목에서 로컬 테스트가 다루는 범위와 남은 작업을 분리합니다. 로컬 SQL은 PGlite, Worker는 Miniflare, 화면은 Flutter 위젯 테스트를 사용합니다. 실제 운영 인수는 진행 중입니다.

| 대상 | 로컬 검증 근거 | 남은 구현 또는 확인 |
|---|---|---|
| AUTH-01 | diary_api, profile, public_feed, social_login | 공급자별 실계정 재로그인, 네이버 사용자 식별, iOS 애플 연동 |
| HOME-01 | growth_card, hosted_visits, rankings | 실제 계정으로 권한 거부 후 작성과 순위 갱신 확인 |
| REV-01 | core, supabase-visits, visit_reviews, hosted-worker | 비공개 R2와 서명 키 연결 후 파일 등록과 삭제 |
| STORE-01 / SEARCH-01 | store-history, store_management, location_review, store-submissions, store_requests | 실기기 간판 사진과 심사, 네이버 별도 결과·지도 및 비용 상한 |
| MENU-01 | menu-boards, store_menus, menu_boards | 실제 메뉴판 촬영·투표·승인, OCR 공급사와 비용 검토 |
| GPS-01 | verification, visit_reviews, location_review | 실내·지하 오차와 권한 거부, 독립 재방문 증거 실기기 확인 |
| XP-01 | core, supabase-visits, verification | 여러 DB 연결에서 같은 방문 동시 등록 |
| RANK-01 | rankings | 운영 갱신 시간과 정산 후 변경 처리 점검 |
| BADGE-01 / MISSION-01 | achievements, menu-boards, growth_card | 보상 버전 전환과 과거 보상 유지 확인 |
| DIARY-01 | receipts, expense_editor, visit_calendar | 운영 영수증 교체와 이전 파일 정리 확인 |
| SOCIAL-01 | public_feed, supabase-visits, hosted-worker | 두 계정 및 비회원으로 차단·숨김 뒤 직접 URL 검사 |
| ABUSE-01 / ADMIN-01 | report_queue, verification, store-history, rankings (XP 보류·해제·종결), similarity | 실제 사진 오탐과 처리 시간, 운영자 권한 분리와 실제 계정 검증 |
| PRIV-01 / OPS-01 | hosted-worker, meal_photo, receipts, withdrawal, social_login, photo-cleanup (로컬 DB·R2 복구) | 실제 인증 계정·외부 연결·파일 삭제, 운영 보관 기간·백업 복구 및 로그 점검 |

테스트 파일은 저장소의 `verify/<이름>.test.mjs`와 `app/test/<이름>_test.dart`에 있습니다. `npm test`와 app에서 `flutter test`로 재검증합니다. 운영 전 일괄 SQL, 비공개 저장소, 인증 설정과 역할을 확인하고 새 Worker 버전을 적용합니다. 운영 데이터에 테스트용 좌표나 운영자 권한을 자동으로 넣지 않습니다.
