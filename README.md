# 푸드 다이어리

기존 초기 프로젝트 기획의 결정 사항을 이어받은 개발 준비 자료입니다.

| 문서 | 들어 있는 내용 |
|---|---|
| [진행 현황](PROGRESS.md) | 이전 보고와 비교, 완료 근거, 남은 검증 |
| [상세 요구사항](docs/requirements.md) | 확정 정책, MVP 요구사항과 인수 조건 |
| [화면·사용자 흐름](docs/ui-ux.md) | 모바일 및 관리자 화면, 입력과 예외 상태 |
| [핵심 화면 시안](prototype.html) | 브라우저에서 체험하는 홈 → 기록 → 다이어리 |
| [데이터 설계](docs/data.md) · [핵심 SQL](db/core.sql) | 데이터 모델, 제약, 트랜잭션과 후속 마이그레이션 |
| [API 계약](api/openapi.json) · [연동 규칙](docs/api.md) | 요청·응답, 권한, 주요 오류와 모듈 경계 |
| [기술 검증 및 개발 순서](docs/development.md) | 공급사 검증, 착수 기준, QA와 비용 승인 지점 |

`prototype.html`은 브라우저에서 바로 열 수 있습니다. 테스트용 음식 사진을 선택하면 현재 탭에서 기록 흐름을 체험할 수 있습니다.

## 로컬 검증

Node.js 24와 npm이 설치된 환경에서 `npm install`을 한 번 실행하고 `npm test`를 실행합니다. SQL 검증은 메모리에서 실행하며, 실제 서비스 계정이나 비밀키를 사용하지 않습니다. npm이 없는 경우 `FOOD_DIARY_PGLITE`에 PGlite 0.6.3의 `dist/index.js` 경로를 지정한 뒤 `node --test verify/core.test.mjs`를 실행할 수 있습니다.

## 첫 방문 흐름 실행

Linux 또는 macOS의 일반 사용자 환경에서 Node.js 24, npm, Flutter 3.50을 사용합니다. 내장 PostgreSQL은 로컬 임시 클러스터를 시작합니다.

```sh
npm ci
npm test
cd app
flutter pub get
flutter analyze
flutter test
flutter build web --no-web-resources-cdn --dart-define=FOOD_DIARY_FIXTURE_TOKEN=local-food-diary-owner
cd ..
npm run start:local
```

브라우저에서 `http://127.0.0.1:3000`을 열고 **테스트 계정으로 시작 → 한 끼 기록**을 선택합니다. 가상 식당·메뉴를 고른 뒤 JPEG, PNG 또는 WebP 테스트 사진 한 장과 별점을 선택하고 저장합니다. 결제 금액은 선택 항목입니다. 다이어리에서 **같은 방문에 기록 추가**를 선택하면 다른 사진으로 두 번째 리뷰를 작성할 수 있습니다.

로컬 서버는 Flutter 빌드와 Workers API(`/v1`)를 같은 주소에서 제공합니다. 실행할 때마다 고정 테스트 회원과 식당·메뉴를 넣은 새 PostgreSQL 데이터베이스를 생성합니다. OAuth와 R2는 로컬 대역을 사용하며 테스트 데이터는 서버 종료 시 제거됩니다. 위치 권한과 외부 서비스 키 없이 쓸 수 있습니다.

## Cloudflare Workers와 Supabase 연동 상태

기본 Flutter 웹 빌드에는 테스트 계정 버튼과 고정 인증 값이 포함되지 않습니다. 위의 테스트 빌드 옵션과 `local/` 런타임은 개발 미리보기에서만 사용합니다.

Workers에서 실제 세션을 확인하려면 프로젝트의 HTTPS 주소를 `SUPABASE_URL`로, 공개용 프로젝트 키를 `SUPABASE_PUBLISHABLE_KEY`로 설정합니다. Worker는 Supabase Auth에서 확인한 사용자 ID만 사용합니다. 회원 정보는 현재 같은 UUID로 PostgreSQL에 미리 준비되어 있어야 합니다.

실제 배포에는 Flutter의 Supabase 로그인·회원 등록 흐름, Workers에서 사용할 PostgreSQL 연결과 전용 DB 권한, 사진 검증·저장 바인딩이 남아 있습니다. DB 초기화 SQL은 `db/core.sql`과 `db/first_visit.sql`을 순서대로 검토합니다. `local/fixtures.sql`은 로컬 테스트 전용입니다.
