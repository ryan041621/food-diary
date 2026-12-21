# MVP 구현 및 인수 근거 · 2026-12-17

[확정 요구사항](requirements.md#mvp-인수-조건) 13행을 ID 17개로 나누어 대조했습니다. [개발 순서](development.md#구현-백로그)와 [제품 방향](PRODUCT_VISION.md)에 따라 검증 대상을 정했습니다. [아이디어 관리대장](IDEAS.md)의 검토·보류 항목은 범위에서 제외했습니다.

**17개 모두 관련 코드와 자동 검증이 있습니다.** 아래 검사는 각 행의 일부 동작을 확인합니다. 실기기와 운영 인수가 끝난 항목 수나 출시 진척률로 환산하지 않습니다. 운영에는 [Worker](../worker/supabase.mjs)를 사용하며 로컬 API만 통과한 결과로 운영 인수를 판정하지 않습니다.

- 화면은 [app/lib](../app/lib), DB는 [db](../db) 기준입니다. 검사 열의 Flutter 파일은 [app/test](../app/test)의 `이름_test.dart`, Node 파일은 [verify](../verify)의 `이름.test.mjs`입니다.
- 로컬에서 루트의 `npm test`, app 디렉터리의 `flutter analyze --no-pub`와 `flutter test --no-pub`로 재현합니다. 운영 결과와 버전은 [진행 현황](../PROGRESS.md)을 따릅니다.

[요구사항별 기능과 화면](requirements.md#기능과-화면-연결) · [단계별 검사와 실기기 판정](acceptance.md#케이스별-판정)

## QA-109 출시 판정

**현재 운영 웹은 유지하고 정식 출시와 스토어 제출은 보류합니다.** 2026-12-17에 [운영 코드 7e0f090](https://github.com/ryan041621/food-diary/commit/7e0f09036857153a98d669699819d641c2df7a20)을 기준으로 재점검했습니다. GitHub `890df70`과 운영 코드의 차이는 인수인계 문서 3개입니다. Cloudflare `e8c3d886-04e9-4c62-bd5e-1443f55bf1d8`이 당시 트래픽 100%를 처리했습니다. 이후 [UI-050·051 배포](../PROGRESS.md)에서 같은 출시 검사를 다시 실행해 아래와 동일한 결과를 확인했습니다.

| [운영 출시 검사](rollout.md#출시-검사) | 건수 | 확인한 내용 |
|---|---:|---|
| 통과 | 19 | 웹 파일 5개, 앱·시범 사진·네이버 검색·이메일 설정 4개, 검색·주변 목록·지역 목록·과거 주간 정산 상태 4개, 비회원 접근 차단 6개 |
| 설정 대기 | 4 | Google·카카오·네이버 로그인, 간판 증거 사진 저장소 |
| 표본 대기 | 4 | 공개 피드 및 전국 주간·월간·전체 순위가 빈 목록입니다. 공개 글의 필드와 실제 순위 행을 확인할 수 없었습니다. |
| 실패 | 0 | 이번 읽기 전용 요청에서 예상 밖 응답과 파일 불일치가 없었습니다. |

27개는 이 버전의 운영 검사 수입니다. 예전 [홈페이지 확인](acceptance.md#홈페이지-사용자-점검)과 [사진 리뷰 점검](acceptance.md#사진-리뷰-점검)은 아래에서 ‘이전’으로 구분합니다. 로그인한 운영 회원의 쓰기·탈퇴·제재를 재실행하지 않았습니다. 격리 검증은 가상 계정, 로컬 DB 또는 브라우저를 사용했습니다.

## 요구사항별 검증 범위

| ID | 구현과 검증한 동작 | Flutter | Node | 운영 근거와 한계 | 남은 인수 또는 의존성 |
|---|---|---|---|---|---|
| AUTH-01 | social_login.dart, profile.sql · 로그인 취소·프로필, 비회원 탐색 | social_login, profile, guest_search | hosted-worker, live-check | 이메일 설정·비회원 검색 통과. 소셜 3종 설정 대기 | 구글·카카오·네이버 설정 후 동일 사용자 재로그인과 중복 방지. iOS 출시에 애플 확인 |
| HOME-01 | growth_card.dart, hosted_visits.dart · 레벨·미션·방문 입력 진입 | growth_card, hosted_visits | achievements | 이전 홈 요약·방문 진입 확인. 이번에는 성장 정보 비회원 차단 확인 | 위치 차단 기기에서 작성과 순위 갱신을 함께 확인 |
| REV-01 | visit_reviews.dart, review-tags.sql · 필수 사진 한 장, 별점·메뉴 검증, 선택 태그, 편집·삭제·중복 요청 | visit_reviews | core, photo-pilot | 이전 비공개 등록·수정·삭제 확인. 현재 시범 사진 저장 사용 | REV-P01 [태그 SQL 실행 완료 보고](DB_CHANGELOG.md) · QA-125 실기기 대기 |
| STORE-01 | store_management.dart, store-history.sql · 검토·병합·이전 및 이전 기록 보존 | store_management, store_requests | store-history, store-submissions, live-check | 기존 식당 등록 확인. 현재 시범 저장소에서 간판 심사 접수 비활성 | 운영 간판 증거 제출은 비공개 저장소 경로와 담당자 심사 점검 필요 |
| SEARCH-01 | naver_search.dart, public_store.dart · 자체 검색과 네이버 결과 분리, 지도·목록 전환 | naver_search, naver_map, public_store | hosted-worker, naver-map, live-check | 식당 검색·지도 목록 응답 확인. 이전 Android 네이버 앱 이동 확인 | 공개 피드의 작성자 검색, 지도에서 출발하는 경로 QA-117·123·124 확인 |
| MENU-01 | store_menus.dart, menu-boards.sql · 복수 사진, 수동 입력, 독립 검토와 기여 보상 | menu_boards, store_menus | menu-boards | 이전 제안·검토 계정의 메뉴판 조회·승인 확인. 브라우저 글자 인식으로 입력칸 채우기(DEV-093) | 유료 OCR 보류. 실제 메뉴판 사진 오인식과 휴대폰 속도는 [QA-129](acceptance.md#qa-129) 대기 |
| GPS-01 | visit_reviews.dart, verification.sql · 동의·오차·일반 기록, 인증만 재시도, 재방문 심사 | visit_reviews, location_review | verification, photo-pilot | 지도 거리와 식당 핀은 이전 확인. 현장 방문 인증은 모의 검사만 반영 | 현장 촬영 권한·실내 오차와 독립 재방문 실기기 확인 |
| XP-01 | core.sql · 같은 방문 재시도·삭제 후 중복 차단, 여섯 번째 저장, 인증 차액 | growth_card, visit_reviews | core, verification, photo-pilot | 이전 리뷰 수정 후 중복 지급 없음. 동시 등록과 여섯 번째 기록은 격리 검증 | [로컬 동시성 검사](acceptance.md#모바일-웹-권한-거절과-저장-복구) 통과. 여러 기기 표시 동기화 대기 |
| RANK-01 | rankings.sql · 활동 지역·기간·공동 순위와 공개 조건 | rankings | rankings, live-check | 지역 목록·과거 주간 정산 상태 통과. 현재 3개 기간 모두 공개 순위 표본 대기 | 실제 동점·지역 집계, 5분 갱신 목표와 종료 48시간 후 정산 시각 실측 |
| BADGE-01 | growth.sql · 서로 다른 식당 탐방·전문 칭호와 배지 | growth_card | achievements | 격리 검사에서 달성 조건 확인. 운영 달성 전후는 미확인 | 실제 계정에서 달성 전후 칭호와 배지 대조 |
| MISSION-01 | growth.sql, contributions.sql · 일·주·월 보상, 중복 지급 방지 및 순위 제외 | growth_card | achievements, rankings | 격리 검사에서 한도·재시도 확인. 운영 경계 시각은 미확인 | 운영 기간 경계에서 개인 XP와 순위 분리 확인 |
| DIARY-01 | visit_calendar.dart, receipts.sql · 복수 리뷰의 결제액 1회 집계, 미입력과 0원, 개인 영수증 | visit_calendar, expense_editor | core, receipts | 이전 달력·합계·영수증 추가와 제거 확인. 현재 방문·영수증 비회원 차단 | [QA-125 운영 웹 뒤로가기 이상](acceptance.md#운영-웹-추가-점검) 재검증, Android 지출 수정 취소, 운영 영수증 교체와 폐기 확인 |
| SOCIAL-01 | public_feed.dart, public-feed.sql · 차단·신고, 공개 전환과 직접 사진 URL 차단 | public_feed | photo-access, hosted-worker, live-check | 이전 두 계정 공개 전환 확인. 이번 공개 피드는 표본 대기 | 운영 두 계정에서 공개 철회 후 기존 URL과 캐시 확인 |
| ABUSE-01 | sanctions.sql · 동일 사진 차단, 유사 사진 검토와 XP 보류·해제 | report_queue | similarity, rankings | 격리 검사에서 사진 재사용 거절·심사 확인. 운영 제재 미실행 | 실사진 오탐 및 제재 이의 처리 절차 확인 |
| ADMIN-01 | moderation.sql, menu_queue.dart · 신고·메뉴·식당 검토와 역할 제한 | admin_access, report_queue, store_requests | admin-access, menu-boards, store-submissions, verification | 비회원 신고 관리 차단. 역할 변경과 감사 이력은 격리 검증 | 운영 역할별 권한·감사 기록 및 임시 권한 회수 점검 |
| PRIV-01 | meal_photo.dart, public-feed.sql · 사진 메타데이터 제거, 원본 위치·결제·영수증 비공개 | meal_photo, public_feed | hosted-worker, receipts, photo-pilot, worker-privacy | 이전 계정 분리 확인. Logpush 꺼짐, Tail Worker 0개. 자동 수집 범위 미확인 | [Worker 출력 검사](acceptance.md#worker-로그와-오류-응답) 이후 플랫폼 자동 수집 범위와 보관 기간 확인 |
| OPS-01 | withdrawal.sql, photo-cleanup.mjs(Worker) · 탈퇴와 사진 정리·재처리 | withdrawal | withdrawal, withdrawal-cleanup, photo-cleanup, photo-recovery, worker-privacy, photo-pilot, live-check | 배포 버전·웹 파일 일치. [백업 시점 차이와 누락·손상](photo-recovery.md#서로-다른-시점의-db와-사진-백업) 및 탈퇴는 격리 검증. 운영 정리 예약 없음 | [로컬 복원](photo-recovery.md#사진-시범-db-복원-확인) 이후 운영 백업의 격리 복원 실습, 외부 인증 연결 해제 및 장애 대응 확인 |

## 출시 전 우선순위

1. **개인정보와 데이터 보호** · [QA-105](rollout.md#로그-수집-설정-확인)의 로그 수집 범위·권한과 실제 관리자 권한 회수, [QA-104](photo-recovery.md#탈퇴-이후-백업-선택)의 백업 가용성·격리 복구, [QA-108](acceptance.md#비공개-테스트-전-개인정보-대조)의 외부 인증 해제·사진 정리와 약관·보관 기간을 확인합니다. 타인 정보 노출, 기록 유실, 중복 보상이 발견되면 해당 검증을 중단하고 수정 후 같은 조건으로 재검사합니다.
2. **운영에서 사용할 수 없는 경로** · 로그인 공급자 3종은 설정 후 취소·재시도와 계정 중복 방지를 점검합니다. [시범 저장소](../db/photo-pilot.sql)는 음식·영수증·메뉴판을 지원합니다. 간판 증거는 [화면](../app/lib/hosted_visits.dart)과 [Worker](../worker/supabase.mjs)에서 차단합니다. 비용·보관 방식을 결정하기 전 유료 저장소와 OCR을 활성화하지 않습니다.
3. **검증 데이터와 실기기** · [휴대폰 확인 목록](../BACKLOG.md#2-sql-및-휴대폰-확인-대기)의 QA-126·127·107·125·117·123·124를 대조합니다. 공개 피드에는 공개 리뷰가, 순위에는 공개되고 위치 인증된 유효 활동이 필요합니다. 검증용 기록을 임의 공개하지 않습니다. 실제 데이터가 준비되면 출시 검사를 다시 실행하고 비공개 전환 후 캐시와 기존 사진 URL도 확인합니다.
4. **스토어 제출 전** · [QA-106](acceptance.md#모바일-웹과-비공개-테스트-준비)의 Android 프로젝트와 SDK, 촬영·위치·지도·인증 복귀 경로를 확인합니다. 비공개 테스트 대상·담당자와 장애 대응을 확정한 뒤 수집한 증거로 다시 판정합니다. 모바일 웹 점검은 설치형 앱의 동작을 보증하지 않습니다.

## 이번 보완과 출시 전 확인

1. **DEV-092** · 기존 리뷰 등록과 선택 태그 등록을 함께 지원합니다. SQL 적용 전후, 제3자 수정 거절, 편집 충돌, 공개 응답에 섞인 개인 필드 제외를 검증합니다.
2. **UI-047** · 인증 재시도에 원래 요청 키를 유지합니다. 저장 후 응답이 끊겨도 재조회가 인증 완료라면 재시도를 중지합니다. 작성 중 뒤로가기는 [QA-125](acceptance.md#리뷰와-뒤로가기)로 확인합니다.
3. **QA-105·UI-048** · [권한 변경](acceptance.md#관리-권한-회수와-개인정보-보호) 후 재요청과 관리 화면의 표시 자료 제거를 검증합니다. QA-104는 [탈퇴 이후 백업 선택](photo-recovery.md#탈퇴-이후-백업-선택)을 로컬에서 대조합니다.
4. **QA-107·108** · [모바일 웹 복구 검사](acceptance.md#모바일-웹-권한-거절과-저장-복구)에서 카메라와 위치 거절, 저장 응답 유실, 계정 전환과 저장소 예외를 재현합니다.
5. **UI-049** · [다중 탭 점검](acceptance.md#여러-탭의-로그아웃과-탈퇴)에서 같은 계정의 화면과 초안 정리, 다른 계정의 입력 유지를 확인합니다.
6. **QA-108** · [테스트 종료](acceptance.md#비공개-테스트-계정-정리) 시 가상 계정 접근 차단, 사진 정리 재시도와 다른 회원 보호를 확인합니다.
7. **출시 준비** · [남은 작업](../BACKLOG.md)에서 자동화, 폐쇄 테스트, 개인정보·권한, 복구, 스토어 제출을 별도로 추적합니다. 운영 검사 통과만으로 계정 설정, 실제 GPS, 개인정보 정책 승인, 복원 성공이나 스토어 심사를 완료로 표시하지 않습니다.
