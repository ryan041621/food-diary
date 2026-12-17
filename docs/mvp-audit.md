# MVP 구현 및 인수 근거 · 2026-12-17

[확정 요구사항](requirements.md#mvp-인수-조건) 13행을 ID 17개로 나누어 대조했습니다. [개발 순서](development.md#구현-백로그)와 [제품 방향](PRODUCT_VISION.md)에 따라 검증 대상을 정했습니다. [아이디어 관리대장](IDEAS.md)의 검토·보류 항목은 범위에서 제외했습니다.

**17개 모두 관련 코드와 자동 검증이 있습니다.** 아래 검사는 각 행의 일부 동작을 확인합니다. 실기기와 운영 인수가 끝난 항목 수나 출시 진척률로 환산하지 않습니다. 운영에는 [Worker](../worker/supabase.mjs)를 사용하며 로컬 API만 통과한 결과로 운영 인수를 판정하지 않습니다.

- 화면은 [app/lib](../app/lib), DB는 [db](../db) 기준입니다. 검사 열의 Flutter 파일은 [app/test](../app/test)의 `이름_test.dart`, Node 파일은 [verify](../verify)의 `이름.test.mjs`입니다.
- 로컬에서 루트의 `npm test`, app 디렉터리의 `flutter analyze --no-pub`와 `flutter test --no-pub`로 재현합니다. 운영 결과와 버전은 [진행 현황](../PROGRESS.md)을 따릅니다.

| ID | 구현과 검증한 동작 | Flutter | Node | 남은 인수 또는 의존성 |
|---|---|---|---|---|
| AUTH-01 | social_login.dart, profile.sql · 로그인 취소·프로필, 비회원 탐색 | social_login, profile, guest_search | hosted-worker | 구글·카카오·네이버 설정 후 동일 사용자 재로그인과 중복 방지. iOS 출시에 애플 확인 |
| HOME-01 | growth_card.dart, hosted_visits.dart · 레벨·미션·방문 입력 진입 | growth_card, hosted_visits | achievements | 위치 차단 기기에서 작성과 순위 갱신을 함께 확인 |
| REV-01 | visit_reviews.dart, review-tags.sql · 필수 사진 한 장, 별점·메뉴 검증, 선택 태그, 편집·삭제·중복 요청 | visit_reviews | core, photo-pilot | REV-P01 태그는 [별도 SQL](rollout.md#dev-092-평가-태그-적용) 적용 후 QA-125 |
| STORE-01 | store_management.dart, store-history.sql · 검토·병합·이전 및 이전 기록 보존 | store_management, store_requests | store-history, store-submissions | 운영 간판 증거 제출은 비공개 저장소 경로와 담당자 심사 점검 필요 |
| SEARCH-01 | naver_search.dart, public_store.dart · 자체 검색과 네이버 결과 분리, 지도·목록 전환 | naver_search, naver_map, public_store | hosted-worker, naver-map | 안드로이드 검색·지도 표시 확인. 지도에서 출발하는 경로 QA-117·123·124 대기 |
| MENU-01 | store_menus.dart, menu-boards.sql · 복수 사진, 수동 입력, 독립 검토와 기여 보상 | menu_boards, store_menus | menu-boards | OCR 운영 호출 보류. 오인식 샘플과 가격 수정 검증 필요 |
| GPS-01 | visit_reviews.dart, verification.sql · 동의·오차·일반 기록, 인증만 재시도, 재방문 심사 | visit_reviews, location_review | verification, photo-pilot | 현장 촬영 권한·실내 오차와 독립 재방문 실기기 확인 |
| XP-01 | core.sql · 같은 방문 재시도·삭제 후 중복 차단, 여섯 번째 저장, 인증 차액 | growth_card, visit_reviews | core, verification, photo-pilot | [로컬 동시성 검사](acceptance.md#모바일-웹-권한-거절과-저장-복구) 통과. 여러 기기 표시 동기화 대기 |
| RANK-01 | rankings.sql · 활동 지역·기간·공동 순위와 공개 조건 | rankings | rankings | 운영 5분 갱신 목표와 종료 48시간 후 정산 시각 실측 |
| BADGE-01 | growth.sql · 서로 다른 식당 탐방·전문 칭호와 배지 | growth_card | achievements | 실제 계정에서 달성 전후 칭호와 배지 대조 |
| MISSION-01 | growth.sql, contributions.sql · 일·주·월 보상, 중복 지급 방지 및 순위 제외 | growth_card | achievements, rankings | 운영 기간 경계에서 개인 XP와 순위 분리 확인 |
| DIARY-01 | visit_calendar.dart, receipts.sql · 복수 리뷰의 결제액 1회 집계, 미입력과 0원, 개인 영수증 | visit_calendar, expense_editor | core, receipts | QA-125 지출 수정 취소, 운영 영수증 교체와 폐기 확인 |
| SOCIAL-01 | public_feed.dart, public-feed.sql · 차단·신고, 공개 전환과 직접 사진 URL 차단 | public_feed | photo-access, hosted-worker | 운영 두 계정에서 공개 철회 후 기존 URL과 캐시 확인 |
| ABUSE-01 | sanctions.sql · 동일 사진 차단, 유사 사진 검토와 XP 보류·해제 | report_queue | similarity, rankings | 실사진 오탐 및 제재 이의 처리 절차 확인 |
| ADMIN-01 | moderation.sql, menu_queue.dart · 신고·메뉴·식당 검토와 역할 제한 | admin_access, report_queue, store_requests | admin-access, menu-boards, store-submissions, verification | 운영 역할별 권한·감사 기록 및 임시 권한 회수 점검 |
| PRIV-01 | meal_photo.dart, public-feed.sql · 사진 메타데이터 제거, 원본 위치·결제·영수증 비공개 | meal_photo, public_feed | hosted-worker, receipts, photo-pilot, worker-privacy | [Worker 출력 검사](acceptance.md#worker-로그와-오류-응답) 이후 플랫폼 자동 수집 범위와 보관 기간 확인 |
| OPS-01 | withdrawal.sql, photo-cleanup.mjs(Worker) · 탈퇴와 사진 정리·재처리 | withdrawal | withdrawal, withdrawal-cleanup, photo-cleanup, worker-privacy, photo-pilot, live-check | [로컬 복원](photo-recovery.md#사진-시범-db-복원-확인) 이후 운영 백업의 격리 복원 실습, 외부 인증 연결 해제 및 장애 대응 확인 |

## 이번 보완과 출시 전 확인

1. **DEV-092** · 기존 리뷰 등록과 선택 태그 등록을 함께 지원합니다. SQL 적용 전후, 제3자 수정 거절, 편집 충돌, 공개 응답에 섞인 개인 필드 제외를 검증합니다.
2. **UI-047** · 인증 재시도에 원래 요청 키를 유지합니다. 저장 후 응답이 끊겨도 재조회가 인증 완료라면 재시도를 중지합니다. 작성 중 뒤로가기는 [QA-125](acceptance.md#리뷰와-뒤로가기)로 확인합니다.
3. **QA-105·UI-048** · [권한 변경](acceptance.md#관리-권한-회수와-개인정보-보호) 후 재요청과 관리 화면의 표시 자료 제거를 검증합니다. QA-104는 [탈퇴 이후 백업 선택](photo-recovery.md#탈퇴-이후-백업-선택)을 로컬에서 대조합니다.
4. **QA-107·108** · [모바일 웹 복구 검사](acceptance.md#모바일-웹-권한-거절과-저장-복구)에서 카메라와 위치 거절, 저장 응답 유실, 계정 전환과 저장소 예외를 재현합니다.
5. **UI-049** · [다중 탭 점검](acceptance.md#여러-탭의-로그아웃과-탈퇴)에서 같은 계정의 화면과 초안 정리, 다른 계정의 입력 유지를 확인합니다.
6. **QA-108** · [테스트 종료](acceptance.md#비공개-테스트-계정-정리) 시 가상 계정 접근 차단, 사진 정리 재시도와 다른 회원 보호를 확인합니다.
7. **출시 준비** · [남은 작업](../BACKLOG.md)에서 자동화, 폐쇄 테스트, 개인정보·권한, 복구, 스토어 제출을 별도로 추적합니다. 운영 검사 통과만으로 계정 설정, 실제 GPS, 개인정보 정책 승인, 복원 성공이나 스토어 심사를 완료로 표시하지 않습니다.
