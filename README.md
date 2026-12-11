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
