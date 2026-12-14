# 푸드다이어리 작업 기준

- 작업을 시작할 때 현재 브랜치와 [진행 현황](PROGRESS.md)을 확인한다.
- API 동작을 변경할 때 같은 작업에서 [OpenAPI](api/openapi.json)와 [API 설계 문서](docs/api.md)를 갱신한다. 경로, 메서드, 권한, 요청 헤더와 본문, SQL 반환 필드, 성공 및 오류 응답을 확인하고 해당 동작을 테스트한다.
- `node scripts/api-index.mjs`로 한국어 목록을 갱신하고 `npm test`를 실행한다. 라우팅 구현 방식이 바뀌면 [경로 검사](verify/api-contract.test.mjs)도 갱신한다. 예제에는 실제 회원 정보나 인증 키를 넣지 않는다.
