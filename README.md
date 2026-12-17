# 푸드 다이어리

음식점 방문을 사진과 리뷰로 기록하는 푸드다이어리 프로젝트입니다. 다른 PC에서 이어갈 때는 [작업 규칙](AGENTS.md)과 [작업 재개 안내](HANDOFF.md)을 먼저 확인하세요.

| 문서 | 들어 있는 내용 |
|---|---|
| [작업 규칙](AGENTS.md) · [작업 재개](HANDOFF.md) | 검증과 배포 기준, 다른 PC에서 시작할 순서 |
| [주요 결정](DECISIONS.md) · [남은 작업](BACKLOG.md) | 선택한 이유와 영향, 우선순위와 완료 조건 |
| [작업 번호 안내](docs/numbering.md) · [기존 번호 대조표](docs/numbering.csv) | 기획·개발·화면·분석·검증 구분 |
| [진행 현황](PROGRESS.md) | 이전 보고와 비교, 완료 근거, 남은 검증 |
| [상세 요구사항](docs/requirements.md) | 확정 정책, MVP 요구사항과 인수 조건 |
| [기능정의서](docs/FUNCTION_SPEC.md) · [메뉴구조도와 목록](docs/IA.md) · [화면 상세설계](docs/SCREEN_SPEC.md) | 요구사항별 기능, 사용자별 진입 경로, 입력·예외·데이터 출처 |
| [케이스별 판정](docs/acceptance.md#케이스별-판정) · [관리 기준](AGENTS.md#기획부터-인수까지-문서-관리) | 시나리오별 근거, 실기기 확인 대기, 변경 시 갱신 방법 |
| [화면·사용자 흐름](docs/ui-ux.md) | 모바일 및 관리자 화면, 입력과 예외 상태 |
| [핵심 화면 시안](prototype.html) | 브라우저에서 체험하는 홈 → 기록 → 다이어리 |
| [시스템 구성도](docs/ARCHITECTURE.md) · [권한표](docs/PERMISSIONS.md) | 로그인·방문 저장·지도 연동 경로와 사용자별 접근 범위 |
| [보안](docs/SECURITY.md) · [오류 코드](docs/ERROR_CODES.md) | 개인정보 보호, 인증과 장애 처리 방법 |
| [운영 웹 변경 이력](docs/CHANGELOG.md) · [비용과 한도](docs/COST.md) | 배포 버전별 변경, 서비스별 사용 한도와 확인 대상 |
| [데이터 설계](docs/data.md) · [핵심 SQL](db/core.sql) | [관계도](docs/ERD.md) · [테이블 명세](docs/TABLE_SPEC.md) · [데이터 사전](docs/DATA_DICTIONARY.md) · [DB 변경 이력](docs/DB_CHANGELOG.md) |
| [API 계약](api/openapi.json) · [연동 규칙](docs/api.md) | 요청·응답, 권한, 주요 오류와 모듈 경계 |
| [기술 검증 및 개발 순서](docs/development.md) | 공급사 검증, 착수 기준, QA와 비용 승인 지점 |

`prototype.html`은 브라우저에서 바로 열 수 있습니다. 테스트용 음식 사진을 선택하면 현재 탭에서 기록 흐름을 체험할 수 있습니다.

## 로컬 Worker

Node.js 24와 npm으로 설치하고 실행합니다.

```sh
npm ci
npm run dev
```

터미널에 표시된 `/prototype.html`을 열고, 음식 사진과 별점을 입력해 기록을 저장합니다. 다이어리에서 저장한 리뷰를 확인할 수 있습니다. 같은 방문에 리뷰를 추가하려면 기록 화면에서 이전 방문을 선택합니다. 방문 XP와 결제액은 방문당 한 번 집계됩니다.

Miniflare로 Worker를 실행하며, 방문·리뷰·사진은 `.food-diary-local/`의 PGlite 데이터베이스에 보관됩니다. 이 데이터는 개발용입니다. 기본 포트는 8787이며, 다른 포트가 필요하면 `FOOD_DIARY_PORT=8788 npm run dev`로 실행할 수 있습니다.

이 단계는 음식 사진 업로드, 일반 방문, 리뷰 생성, 개인 월간 다이어리를 다룹니다. 로컬 테스트 계정으로 실행하며 Supabase 로그인, R2, 공개 리뷰 조회는 후속 연동 범위입니다.

## 로컬 검증

`npm test`로 SQL·OpenAPI와 Worker의 저장·조회 흐름을 검증합니다. Worker 테스트는 임시 데이터베이스를 사용하고, 검증 후 삭제합니다. npm이 없는 경우 `FOOD_DIARY_PGLITE`에 PGlite 0.6.3의 `dist/index.js` 경로를 지정한 뒤 `node --test verify/core.test.mjs`로 SQL과 OpenAPI를 검증할 수 있습니다.

## Supabase 테스트 프로젝트에서 방문 API 실행

빈 테스트 DB의 SQL Editor에서 `db/core.sql`을 한 번 실행하고 `db/supabase-visits.sql`을 실행합니다. 기존에 핵심 스키마를 설치한 DB는 두 번째 파일부터 적용합니다. 테스트 식당은 다음 쿼리로 등록하고 반환된 ID를 사용합니다.

```sql
insert into food_diary.stores(name, address, origin)
values ('방문 테스트 식당', '테스트 주소', 'admin_observed') returning id;
```

Node.js 24에서 `npm ci` 후 프로젝트의 `SUPABASE_URL`과 `SUPABASE_PUBLISHABLE_KEY`를 Wrangler의 개발 환경 변수로 설정합니다. 예를 들어 저장소에서 무시되는 `.env`에 두 값을 지정합니다. `npx wrangler dev -c wrangler.supabase.jsonc`로 방문 API를 시작합니다. 로그인한 테스트 사용자의 Supabase 액세스 토큰을 Authorization Bearer 헤더로 전달합니다.

- `POST /v1/visits`에 16–128자 Idempotency-Key 헤더와 storeId, recordedDate(YYYY-MM-DD), 선택 필드 paidKrw를 JSON으로 전달합니다.
- `GET /v1/visits/{id}`는 본인의 방문을 조회합니다. 다른 사용자의 방문은 404를 반환합니다.

이 Worker는 Supabase 방문 API를 제공합니다. 사진·리뷰 흐름을 포함한 로컬 시안은 `npm run dev`로 실행합니다.

## Flutter 웹에서 Supabase 방문 기록

Flutter 앱은 `codex/first-visit-flow`의 앱을 기반으로 합니다. 기본 빌드는 이메일 로그인, 테스트 식당의 방문 저장, 방문 ID로 다시 조회하기를 제공합니다. Supabase 공개 설정과 방문 API는 웹 앱과 같은 Worker 주소를 사용합니다. 사용자의 세션은 메모리에 보관합니다.

Flutter 3.50 및 Node.js 24 환경에서 다음 순서로 검증하고 웹 빌드를 생성합니다.

```sh
cd app
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build web --no-web-resources-cdn
cd ..
npx wrangler deploy --dry-run -c wrangler.flutter.jsonc
```

배포할 때는 `wrangler.flutter.jsonc`로 웹 빌드와 Worker를 함께 업로드합니다. 루트 경로가 Flutter 앱을 제공하고 `/visit-check`는 기존 웹 검증 화면을 제공합니다. 서버에 설정된 SUPABASE_URL과 SUPABASE_PUBLISHABLE_KEY를 사용합니다.
