# 푸드 다이어리 진행 현황

## 진행 보고

사용량은 사용자가 직접 확인합니다. 비용 발생 작업은 보류합니다. 운영 SQL 실행과 사용자 화면 확인은 독립 작업을 진행한 뒤 일괄 안내합니다.

## 다른 PC에서 이어서 작업하기

같은 Codex 계정과 워크스페이스에서 food-diary 환경을 선택하고 GitHub 브랜치 `codex/local-worker`를 사용합니다. 현재 단계는 ⑤ 실제 개발입니다. 운영 앱에서 로그인, 식당 검색·등록·중복 방지, 날짜별 방문 저장과 최근 방문 조회를 확인했습니다. 운영 주소는 https://food-diary-visits.le850828.workers.dev/ 입니다.

새 체크아웃에서는 Python 3, Node.js 22 이상, Flutter 3.50.3 환경에서 아래 명령으로 테스트하고 운영용 패키지를 재생성합니다. Cloudflare 인증은 기존 환경의 CLOUDFLARE_API_TOKEN과 해당 계정 설정을 사용합니다. Supabase URL과 publishable key는 기존 Worker 바인딩을 유지합니다.

```sh
npm ci
npm test
cd app
flutter pub get --enforce-lockfile
flutter test --no-pub
flutter build web --no-pub
cd ..
python3 scripts/package_hosted_web.py
npx --no-install wrangler deploy --dry-run --config .wrangler/hosted-ui/wrangler.json
```

실제 배포 시 마지막 명령에서 `--dry-run`을 빼고 실행합니다. 기존 Supabase 프로젝트에는 방문 및 식당 등록 SQL이 적용되어 있습니다. 로그인 계정과 방문 기록은 이 프로젝트에 보관됩니다.

월별 결제액 집계는 방문 날짜와 한국 시간 기준으로 처리합니다. 이번 달 합계는 운영 화면에서 확인했습니다. 이전 달 집계는 같은 조회 함수의 `previousMonths` 필드로 제공하며, DB 적용 후 앱의 ‘이전 달 지출 보기’에서 확인할 수 있습니다.

방문 상세 조회를 운영에 배포했습니다. 식당 메뉴 조회·제안 코드는 `db/menu-candidates.sql`을 사용합니다. 제안자는 자신의 대기 목록을 볼 수 있으며, 승인 전에는 공개 메뉴 목록에 들어가지 않습니다. 메뉴 조회와 제안은 운영에 배포했습니다. 검토용 SQL은 같은 파일의 최신 버전에 포함되어 있습니다. 운영자는 적용 후 SQL Editor에서 다음 조회로 제안을 식별합니다.

```sql
select c.id, s.name as restaurant, s.address, c.name as proposed_menu, c.price_krw,
  (select count(*) from food_diary.menu_votes v where v.candidate_id = c.id and v.agrees) as agrees,
  (select count(*) from food_diary.menu_votes v where v.candidate_id = c.id and not v.agrees) as disagrees
from food_diary.menu_candidates c
join food_diary.stores s on s.id = c.store_id
left join food_diary.menu_decisions d on d.candidate_id = c.id
where d.candidate_id is null
order by c.created_at, c.id;
```

실제 제안을 검토한 뒤 SQL Editor에서 `select food_diary.review_menu_candidate('검토한 UUID', true);`를 실행하면 승인합니다. 반려는 두 번째 인수를 `false`로 지정합니다. 각 결정은 DB 역할, 시각, 결과를 기록하며 같은 결정을 재실행할 수 있습니다. 승인한 가격은 결정 시점과 함께 메뉴에 표시합니다. 메뉴와 최신 가격 검색, 제안별 1인 1표 검증은 로컬 테스트를 통과했습니다. 운영 SQL 일괄 반영 대기 목록에 `db/menu-candidates.sql`을 포함합니다. 새 환경의 적용 순서는 core.sql → supabase-visits.sql → register-store.sql → menu-candidates.sql입니다. 메뉴 검색과 교차 검증은 승인된 가격 검색, 다른 계정에서 의견 등록, 재조회 시 처리한 제안 제외 순으로 확인합니다. 리뷰와 사진 업로드의 운영 연결은 후속 작업입니다.

## 음식 사진 개발 기록

Flutter에서 JPEG·PNG·WebP 입력을 최대 10 MiB로 제한하고, 첫 디코딩 후 긴 변 1,024픽셀 이내의 정지 PNG로 변환합니다. 원본 파일명과 촬영 메타데이터는 전송하지 않습니다. Worker의 비공개 사진 API는 로컬 Miniflare R2에서만 검증했습니다. Flutter 테스트 9개, Node 테스트 10개, 웹 빌드와 Wrangler dry-run을 통과했습니다.

운영에는 아직 사진 저장소를 연결하지 않았습니다. 과금 가능성이 있는 R2 활성화와 버킷 생성은 보류합니다. 방문 상세와 달력의 리뷰 연결은 아래 기록을 참고합니다. 운영 전 임시 사진 만료와 정리, 서명 업로드, 권한 변경 및 삭제 시 접근 회수, 실제 기기 사진 크기와 Worker 실행 한도를 검증합니다.

## 방문 리뷰와 XP 개발 기록

방문 상세와 달력에서 승인된 메뉴, 사진 한 장, 별점, 선택 한줄평을 입력하고 본인 리뷰를 조회합니다. 비공개가 기본값이며 공개 전환과 삭제에는 확인 창을 둡니다. DB는 Worker가 서명한 본인 사진을 확인하고 리뷰와 XP를 함께 저장합니다. 같은 방문에 추가 리뷰를 남겨도 XP를 중복 지급하지 않습니다. 삭제는 논리 삭제이고 공개 피드와 사진 영구 정리는 아직 구현 전입니다.

Flutter 10개와 Node 10개를 통과했습니다. 앱은 모의 HTTP, Worker는 Miniflare R2와 모의 Supabase, SQL은 PGlite와 pgcrypto로 검증했습니다. 실제 운영 연결 검증은 남아 있습니다. 운영 SQL 묶음에는 visit-reviews.sql이 포함됩니다. SQL만으로는 리뷰를 활성화할 수 없습니다. 별도 서명 키와 저장소 준비 절차는 docs/api.md의 방문 리뷰와 XP 절을 참고합니다. 현재 Worker 설정에는 해당 바인딩이 없으므로 운영 버튼은 숨겨집니다.

## 날짜별 음식 기록과 식당 별점

Flutter 12개와 Node 10개, 웹 빌드를 통과했습니다. 사진 조회 실패와 재시도, 날짜 유지, 서로 다른 메뉴의 별점 4점과 1점이 식당 평균 2.5점으로 집계되는 경우를 포함합니다.

달력은 한 방문의 결제액을 한 번만 표시하고 그 아래에 선택 날짜의 메뉴·별점·사진을 표시합니다. 리뷰에서 돌아오면 선택 날짜를 유지한 채 다시 조회합니다. 사진을 불러오지 못해도 메뉴와 별점은 남으며 사진만 재시도할 수 있습니다. 비공개 사진 주소는 매 요청마다 본인의 삭제되지 않은 리뷰에 연결되었는지 확인합니다. 삭제 직후 기존 주소도 접근이 차단됩니다. 원본 객체 영구 삭제는 별도 과제입니다.

식당 평균은 공개 리뷰 각각에 동일한 가중치를 두며 메뉴 평균은 해당 메뉴의 공개 리뷰만 집계합니다. 두 수치는 소수 첫째 자리로 표시하며 평가가 없는 경우 별점을 생략합니다. 삭제 또는 비공개 전환 즉시 다음 조회에 반영합니다. SQL은 menu-candidates.sql, visit-calendar.sql, visit-reviews.sql의 최신 버전을 묶어 적용합니다.

## 운영 반영 대기

방문 달력은 월별로 로그인한 회원의 모든 방문을 조회합니다. 월 이동, 윤년, 같은 날 복수 방문, 결제액 미입력과 0원 구분을 테스트했습니다. 메뉴 교차 검증과 달력은 운영 DB 일괄 적용 후 함께 배포합니다.

저장소 루트에서 `node scripts/pending_sql.mjs`를 실행하면 현재 운영 환경에 필요한 SQL이 하나의 트랜잭션으로 출력됩니다. 신규 DB는 앞서 안내한 초기 설치 순서를 거친 뒤 이 묶음을 적용합니다. 운영 확인 시 다른 계정의 메뉴 제안에 투표하고, 이전 달 지출 목록에서 월을 선택해 일별 방문 기록과 금액을 확인합니다.

## 초기 개발 준비 기록

아래 표는 제품 개발 착수 전 시점의 기록입니다.

| 항목 | 직전 | 현재 |
|---|---|---|
| 서비스 기획 방향 | 15개 중 15개 확정, 100% | 15개 중 15개 확정, 100% |
| 개발 준비 | STEP 015~019 대화 초안 | 아래 산출물 기준 7개 중 6개 충족, 약 86% |
| 실제 앱 구현 | 0% | 0%. 화면 시안과 로컬 DB 검증 완료, 제품 코드 착수 전. |

개발 준비 수치는 아래 일곱 항목을 동일한 비중으로 계산합니다. 이 기준을 이번에 처음 적용했으므로 과거 개발 준비 수치나 변화폭은 산정하지 않습니다.

| 개발 준비 완료 기준 | 상태 | 근거 |
|---|---|---|
| 확정 정책과 MVP 기능별 인수 조건 정리 | 충족 | [요구사항](docs/requirements.md) |
| 전체 화면 흐름과 핵심 시안 브라우저 검증 | 충족 | [화면 설계](docs/ui-ux.md) · [화면 시안](prototype.html) |
| 데이터 설계와 핵심 SQL 실행 | 충족 | [데이터 설계](docs/data.md) · [SQL](db/core.sql) |
| 핵심·확장 경로의 API 계약 작성과 내부 참조 검증 | 충족 | [OpenAPI](api/openapi.json) · [연동 규칙](docs/api.md) |
| 핵심 정책 로컬 검증 및 공급사 공개 자료 확인 | 충족 | [실행 검증](verify/core.test.mjs) · [기술 검증](docs/development.md) |
| 구현 순서·인수 기준·비용 승인 지점 정의 | 충족 | [구현 백로그](docs/development.md#구현-백로그) |
| 외부 연동과 실제 기기 검증 | 대기 | 네이버 Maps와 지역 검색, OAuth, R2, GPS, OCR. 실제 가입·인증·검색·업로드 호출과 운영 비용 확인이 남음. |

## 실행 결과

- PostgreSQL 호환 로컬 엔진에서 식당과 메뉴 연결, 필수 사진·소유권·중복 방지, 별점 범위, XP 중복 방지와 인증 차액, 원래 활동일 유지, 방문 단위 지출을 확인했습니다. OpenAPI 구조 검사와 함께 Node 테스트 러너에서 6개 통과했습니다.
- Chrome 모바일 크기 390×844에서 음식 사진 누락, 별점 누락, 5점과 1점 저장, 같은 방문 두 건의 리뷰, 지급 XP와 결제액 중복 방지, 가로 넘침 및 실행 오류를 검사했습니다.
- 로컬에서는 메모리 DB를 생성해 검증했습니다. 실제 서비스 DB와 외부 계정 연동은 대기 상태이며, 비용 집행이나 외부 배포는 없었습니다.

## 진행률 갱신 기준

각 항목은 완료 파일이나 재현 가능한 검증 결과를 연결한 뒤 충족으로 변경합니다. 실제 앱 구현은 Flutter 앱과 Workers API로 첫 사용 흐름이 연결된 시점부터 구현 백로그의 인수 조건으로 집계합니다. 다음 구현 단위는 로컬에서 방문 → 사진 → 리뷰 → XP → 다이어리를 연결하는 것입니다. 비용이나 확정 정책 변경이 필요한 단계는 사용자 확인 후 진행합니다.
