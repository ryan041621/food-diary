# MVP 검증 기록

[인수 조건](requirements.md#MVP-인수-조건)의 각 항목에서 로컬 테스트가 다루는 범위와 남은 작업을 분리합니다. 로컬 SQL은 PGlite, Worker는 Miniflare, 화면은 Flutter 위젯 테스트를 사용합니다. 실제 운영 인수는 진행 중입니다.

2026-12-12 UTC 기준 앱 소스 `874b679`에서 Flutter 51개, Node 24개가 통과했고 웹 빌드에 성공했습니다. 별도 파일 동등성 테스트로 [전달 SQL](../db/rollout.sql)이 로컬 재실행에 사용된 트랜잭션과 동일함을 확인했습니다. 식당 수정은 중복·경합·거절, 결제액과 방문 ID 보존, 보상 상한을 검증했습니다. 이후 운영 전환 결과는 아래 12월 13일 기록을 참고합니다.

| 대상 | 로컬 검증 근거 | 남은 구현 또는 확인 |
|---|---|---|
| AUTH-01 | diary_api, profile, public_feed, social_login | 공급자별 실계정 재로그인, 네이버 사용자 식별, iOS 애플 연동 |
| HOME-01 | growth_card, hosted_visits, rankings | 실제 계정으로 권한 거부 후 작성과 순위 갱신 확인 |
| REV-01 | core, supabase-visits, visit_reviews, hosted-worker | 비공개 R2와 서명 키 연결 후 파일 등록과 삭제 |
| STORE-01 / SEARCH-01 | store-history, store_management, location_review, store-submissions, store_requests, naver_search, hosted-worker, check_concurrency | 실기기 간판 사진과 심사, 네이버 실계정 검색·내장 지도 및 비용 상한 |
| MENU-01 | menu-boards, store_menus, menu_boards | 실제 메뉴판 촬영·투표·승인, OCR 공급사와 비용 검토 |
| GPS-01 | verification, visit_reviews, location_review | 실내·지하 오차와 권한 거부, 독립 재방문 증거 실기기 확인 |
| XP-01 | core, supabase-visits, verification, check_concurrency (PostgreSQL 17.12 독립 연결 8개) | 운영에서 여러 기기 간 동기화 확인 |
| RANK-01 | rankings | 운영 갱신 시간과 정산 후 변경 처리 점검 |
| BADGE-01 / MISSION-01 | achievements, menu-boards, growth_card | 버전 전환·원복 시 기존 XP와 배지 유지 검증 완료, 운영 화면 확인 |
| DIARY-01 | receipts, expense_editor, visit_calendar | 운영 영수증 교체와 이전 파일 정리 확인 |
| SOCIAL-01 | public_feed, supabase-visits, hosted-worker, photo-access | 운영 R2에서 직접 URL 접근과 캐시 확인 |
| ABUSE-01 / ADMIN-01 | report_queue, verification, store-history, rankings (XP 보류·해제·종결), similarity | 실제 사진 오탐과 처리 시간, 운영자 권한 분리와 실제 계정 검증 |
| PRIV-01 / OPS-01 | hosted-worker, meal_photo, receipts, withdrawal, social_login, photo-cleanup (로컬 DB·R2 복구) | 실제 인증 계정·외부 연결·파일 삭제, 운영 보관 기간·백업 복구 및 로그 점검 |

테스트 파일은 저장소의 `verify/<이름>.test.mjs`와 `app/test/<이름>_test.dart`에 있습니다. `npm test`와 app에서 `flutter test`로 재검증합니다. 운영 전 일괄 SQL, 비공개 저장소, 인증 설정과 역할을 확인하고 새 Worker 버전을 적용합니다. 운영 데이터에 테스트용 좌표나 운영자 권한을 자동으로 넣지 않습니다.

## 동시 저장 재검증

PostgreSQL 17과 pgcrypto가 설치된 환경에서 일반 사용자로 실행합니다. 임시 클러스터는 로컬 전용 소켓을 사용하고 종료할 때 삭제됩니다.

```sh
deps=$(mktemp -d)
npm install --prefix "$deps" --ignore-scripts --no-audit --no-fund pg@8.16.3
NODE_PATH="$deps/node_modules" PG_BIN="$(pg_config --bindir)" node scripts/check_concurrency.mjs
```

독립 세션 8개에서 동일 방문과 동일 리뷰를 재시도한 뒤 서로 다른 리뷰와 방문을 동시에 추가했습니다. 방문 9건, 리뷰 17건, 기본 지급 5회와 일일 미션 1회로 총 210 XP를 확인했습니다. 같은 요청 키로 결제액을 변경하면 거절되고 탈퇴와 경합한 프로필 수정은 탈퇴 완료 후 거절됩니다.

기여 XP는 메뉴 승인 8건이 경합할 때 5건만 지급되는 것을 별도 PostgreSQL 연결로 검증했습니다. achievements 테스트에서 한국 시간 자정 경계, 활동별 한도, 같은 변경 건의 중복 지급 거절과 직접 지급 권한 거절을 확인했습니다. menu-boards와 store-submissions에서 투표·메뉴판·식당 승인 보상을 검증합니다.

## 배포 후보 점검

`python3 scripts/package_hosted_web.py`로 웹 빌드를 묶은 뒤 `node scripts/check_hosted_web.mjs`로 실제 패키지를 Miniflare에서 실행합니다. 앱 소스 `874b679` 기준 웹 파일 16개가 압축 해제 후 빌드 원본과 일치했습니다. 로그인 복귀 경로, HEAD 응답, 미인증 방문 접근 거절, 미설정 공급자 비활성화와 외부 요청 0건을 확인했습니다. 브라우저에서 외부 CanvasKit 다운로드 및 실계정 인증은 별도 검증 대상입니다.

2026-12-12 UTC 기준 기존 운영 사이트에서 루트와 앱 설정은 200, 미인증 방문 목록은 401, 신규 순위 경로는 404입니다. 통합 SQL 식별자가 아직 없어 후보 버전으로 전환하지 않았습니다.

## 로그인 재시도와 공개 사진 권한 · 2026-12-13

- Flutter 54개, Node 25개와 추가 통합 테스트 photo-access 1개가 통과했습니다. 소셜 로그인 복귀 후 설정 조회 장애를 복구해도 인증 코드 교환은 한 번만 발생합니다. 중단된 요청 폐기와 비정상 저장값 거절을 확인했습니다.
- Miniflare의 Worker와 R2, PGlite에서 실제 피드 SQL을 사용해 작성자·다른 회원·비회원의 접근을 검사했습니다. PostgREST 전송과 사용자 식별은 테스트용으로 대체했습니다. 차단한 회원은 로그인 상태에서 피드와 상세, 기존 공개 사진 URL에 접근하지 못합니다. 공개 상태가 유지되면 비회원은 계속 조회할 수 있습니다.
- 비공개 전환, 관리자 숨김, 삭제 상태에서 파일을 그대로 둔 채 세 사용자 유형 모두 공개 피드에서 제외되고 상세와 사진 주소가 404를 반환하는지 확인했습니다. 공개 사진 응답은 저장 금지이며 기존에 내려받은 사본은 회수할 수 없습니다.

## 이전 버전에서 통합 SQL 적용 · 2026-12-13

`node scripts/check_upgrade.mjs`는 Git 이력의 `401634d`에 포함된 SQL 4개를 로컬 PGlite에 설치합니다. 실제 운영 DB의 수동 변경 사항과 공급자 설정은 포함하지 않습니다. 운영 데이터를 복제하거나 외부 서비스에 요청하지 않습니다.

- 시험 계정 두 개에 같은 방문 요청 키로 각각 1,000원과 2,000원을 기록했습니다. 한 계정은 3,000원 승인 메뉴와 4,000원 검토 대기 메뉴도 보유합니다.
- 통합 트랜잭션 마지막에 의도적으로 오류를 일으켜 적용 식별자가 남지 않고 이전 방문 조회가 원래 결과를 반환하는지 확인했습니다.
- 배포용 SQL 원본을 두 번 적용했습니다. 각 단계에서 식별자 일치, 기존 계정의 닉네임 등록과 재적용 후 보존, 방문 ID와 가격 유지, 동일 요청 재전송과 금액 변경 거절, 승인·대기 메뉴 유지, 소급 XP 미지급, 타인·비회원 조회 제한이 통과했습니다.

## 운영 전환 결과 · 2026-12-13 한국 시간

- 통합 SQL 식별자 일치 확인 후 Worker `f3ce0743-c2b5-4735-8e56-43b37016df3b`를 배포하고 Cloudflare의 트래픽 100%를 확인했습니다.
- 실제 운영 루트, capture.js, flutter_bootstrap.js, main.dart.js가 HTTP 200으로 응답하고 로컬 검증 빌드와 바이트 단위로 일치했습니다. Supabase 프로젝트와 공개 키도 일치합니다.
- 공개 피드·주간 랭킹·지역 목록은 200, 비회원 프로필·방문 내역·관리자 신고 목록은 401입니다. 운영 회원 데이터를 생성하거나 변경하지 않았습니다.
- 로그인 후 기존 계정 보존은 실계정 확인 대기입니다. 사진, 소셜 로그인, 네이버 지역 검색은 운영 설정에서 비활성입니다. 외부 서비스와 실기기 검증은 미완료입니다.

## 월별 방문 검색과 지출 합계 · 2026-12-13

DIARY-01의 방문 달력에 월별 목록을 추가했습니다. 선택한 달의 기존 응답을 기기 안에서 필터링합니다. 검색어를 서버에 전달하지 않습니다. 방문마다 메뉴가 여러 개 일치해도 금액을 한 번만 더합니다. 금액이 없는 기록만 남은 경우 미입력으로 표시합니다. 목록에서 방문을 선택하면 해당 날짜로 이동하고, 지출 수정 후에는 월 데이터를 갱신합니다. visit_calendar 위젯 테스트에서 0원·미입력 구분, 메뉴와 식당 검색, 금액 저장 후 필터와 합계 갱신을 확인했습니다.

## 홈 바로가기·즐겨찾기·나의 식생활 · 2026-12-13

- 로그인 후 홈 하단에서 방문 달력, 즐겨찾기와 나의 식생활을 엽니다. 방문 ID 조회는 필요할 때 펼칩니다.
- 식당 검색 결과와 선택한 식당의 별표를 누르면 해당 브라우저의 계정별 저장 공간에 식당 ID만 저장합니다. 목록에서 식당을 누르면 서버의 최신 이름과 주소를 사용해 방문을 작성합니다. 사이트 데이터 삭제 시 즐겨찾기도 사라지며 다른 기기와 자동 동기화되지 않습니다.
- 통계는 선택한 달의 전체 방문으로 계산합니다. 상위 식당 5곳은 식당 ID별 방문 횟수, 요일은 방문 날짜 기준입니다. 메뉴는 이름의 앞뒤 공백과 영문 대소문자를 정리한 후 여러 식당의 별점을 모아 평균과 평가 수를 표시합니다. 동점이면 평가가 많은 메뉴가 우선입니다. 메뉴별 평가가 없으면 해당 안내만 표시합니다.
- 검증 파일은 app/test/diary_hub_test.dart와 app/test/hosted_visits_test.dart입니다. 기기 간 동기화와 실제 로그인 계정의 화면 확인은 별도입니다.

## 비회원 식당 상세 · 2026-12-13

앱 소스 `aaa2dc3`의 Flutter 60개와 Node 26개가 통과했습니다. public_store_test에서 인증 헤더 없는 조회, 실패 후 재시도, 0원과 미등록 구분, 통합된 식당 ID 사용과 인증 매개변수 제외를 검증했습니다. 메뉴와 평점은 공개 상세 RPC를 이용합니다. 전체 식당 검색은 기존 회원 권한을 유지합니다.

Worker `bb72f7bb-566e-4c29-8632-35b0328f37c3` 100% 적용 후 공유 경로의 HTML과 main.dart.js가 빌드와 일치했습니다. 비회원 공개 피드 200, 방문 목록 401, 존재하지 않는 식당 404를 확인했습니다. 실제 식당 공유는 운영 계정 확인 목록에 포함합니다.

## 비회원 식당 검색 · 2026-12-13

`3ae6124`에서 Flutter 61개와 Node 26개 통과. store-history에서 추가 SQL을 두 번 적용하고 회원과 비회원 함수의 권한 분리, 공백·길이 검사, 승인 메뉴 가격, 리뷰 없는 식당 검색과 폐업 제외를 확인했습니다. guest_search에서 제한 안내, 중복 제거, 일반 장애 시 결과 제거와 상세 진입을 확인했습니다.

운영 Worker `458653db-fa62-4fcf-85c1-f879493e3f79` 100% 전환 후 HTML과 JS가 로컬 빌드와 일치했습니다. 비회원 검색은 503 GUEST_SEARCH_PENDING, 빈 입력 400, 공개 피드 검색 200, 개인 방문 조회 401입니다. 추가 SQL 적용 후 비회원 검색 200 및 실제 식당 확인이 남았습니다.
