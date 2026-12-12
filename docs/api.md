# API 및 서버 설계

[OpenAPI 계약](../api/openapi.json)은 Flutter 앱·관리자 웹과 Workers API가 공유하는 초안입니다. 운영 URL은 환경별로 지정합니다.

- 인증은 Supabase 사용자 토큰의 서명·발급자·대상·만료를 검증한 뒤 subject로 식별합니다. 요청 본문의 사용자 ID에 권한을 부여하지 않습니다. 관리자 권한은 별도 역할로 확인합니다. 공개 조회에서도 차단·비공개·삭제 상태를 검사합니다.
- POST 기록·방문·기여·신고의 멱등 키는 회원·경로·키를 기준으로 저장합니다. 같은 키와 같은 정규화된 요청의 재전송은 이전 결과를 반환하며, 다른 요청이면 409를 반환합니다. XP와 지출은 방문 단위로 처리합니다.
- 업로드 예약의 최대 크기 10 MiB와 JPEG/PNG/WebP 허용은 PM 기본값입니다. 모바일은 HEIC 등 다른 유형을 허용 형식으로 변환합니다. 비공개 임시 경로에만 쓰고, 서버에서 크기·파일 형식·소유자·종류·지문을 확인합니다. 완료 후 서버 전용 고정 키로 옮겨 서명 URL 재사용으로 파일이 바뀌는 것을 방지합니다. 만료된 임시 파일은 주기적으로 정리합니다. 공개 사진 URL도 현재 리뷰 접근 권한을 충족해야 합니다.
- 음식 사진은 단일 `foodUploadId`를 받으며 `stars`의 소수·범위 초과를 요청 검증에서 거절합니다. 메뉴판 사진과 영수증은 별도 유형입니다. 방문 GPS 인증은 서버 발행의 짧은 수명 촬영 토큰을 사용합니다. 제시된 위치가 검증되지 않아도 일반 기록 전환이 가능합니다.
- 자체 검색과 네이버 지역 검색은 별도 경로입니다. 네이버 검색 응답은 출처·원본 링크와 반환 순서·내용을 유지하여 표기합니다. 외부 결과를 DB, 검색 인덱스, 관리 대기열, 캐시 또는 로그에 저장하지 않는 것을 기본값으로 구현합니다. 직접 등록 양식은 네이버 결과에서 값이나 좌표를 복사하지 않습니다. [네이버 검색 API 약관](https://developers.naver.com/products/terms/) · [저장·재가공 FAQ](https://developers.naver.com/products/intro/faq/faq.md)
- API 오류는 `code`, 사용자용 `message`, 추적용 `requestId` 및 해당 시 `field`를 반환합니다. 대표 오류 코드는 `VALIDATION_ERROR`, `UPLOAD_NOT_READY`, `PHOTO_DUPLICATE`, `VISIT_MISMATCH`, `IDEMPOTENCY_CONFLICT`, `RATE_LIMITED`, `PROVIDER_UNAVAILABLE`입니다. XP 일일 한도는 성공 응답의 `daily_limit`으로 표시합니다. 조회 권한이 없는 비공개 리소스는 404입니다.

첫 구현은 업로드·방문·리뷰·XP·다이어리를 한 경로로 연결합니다. 이의 제기 결과, 음식점 병합, 관리자 대시보드의 상세 관리 API는 독립적인 운영 티켓에서 계약을 확장합니다.

### 비공개 음식 사진 개발 경로

로컬 R2 검증에서는 동일 출처의 Worker를 통해 로그인한 사람만 `PUT /v1/food-photos/{uuid}`와 `GET /v1/food-photos/{uuid}`를 사용합니다. Worker가 Supabase Auth에서 소유자를 확인하고 R2 경로를 결정합니다. 클라이언트가 선택한 UUID는 재시도 시 유지합니다. PNG 전송 크기는 최대 5 MiB이며 서버는 RGB 또는 RGBA 8비트, 비인터레이스, 각 변 1,024픽셀 이내만 받습니다. 압축 해제 크기와 필터, 청크 CRC를 검사하고 부가 정보를 제거한 PNG를 다시 생성합니다. 처음 저장하면 201, 동일 결과 재시도는 200, 같은 경로의 다른 사진은 409입니다. 조회는 소유자 전용이며 응답을 캐시하지 않습니다.

이 경로는 서명 URL 발급 전 개발용입니다. `FOOD_PHOTOS` 바인딩이 없으면 503을 반환합니다. 저장 결과의 SHA-256은 재생성한 PNG 바이트 기준이며 재인코딩된 유사 이미지까지 식별하지는 않습니다. 리뷰 등록 시 클라이언트가 보낸 해시 또는 경로를 신뢰하지 않습니다.

### 방문 리뷰와 XP

- 앱은 방문 상세 또는 월별 달력에서 `GET /v1/visits/{visitId}/reviews`로 본인의 삭제되지 않은 리뷰를 조회합니다.
- `POST /v1/reviews`는 Idempotency-Key, visitId, menuId, foodUploadId 한 개, 정수 stars, visibility, 선택 body를 받습니다. Worker가 현재 회원의 비공개 객체를 조회하고 회원 UUID·사진 UUID·저장한 SHA-256을 콜론으로 이어 HMAC-SHA256 서명을 생성합니다. 앱에는 서명을 반환하지 않습니다. Supabase도 auth.uid() 기준으로 서명을 검증합니다.
- 방문 잠금 후 사진, 리뷰, XP, 재시도 결과를 하나의 트랜잭션에 저장합니다. 같은 키로 같은 내용을 다시 보내면 최초 응답을 반환합니다. 다른 입력이나 다른 요청에서 이미 사용한 사진은 409입니다.
- `PATCH /v1/reviews/{id}`는 본인 리뷰의 visibility만 변경합니다. `DELETE /v1/reviews/{id}`는 본인 리뷰를 비공개로 전환하고 삭제 시각을 기록합니다. 사진 객체 영구 삭제와 공개 피드 제공은 후속 작업입니다.
- DB에 extensions.pgcrypto가 필요합니다. 별도 비밀 관리 경로로 32바이트 난수를 소문자 64자리 16진수 문자열로 만들어 Worker secret PHOTO_SIGNING_KEY와 비공개 food_diary.photo_signing의 단일 행 secret에 같은 문자열을 설정합니다. 값은 소스, 배포 로그, 채팅에 남기지 않습니다. Worker에 FOOD_PHOTOS와 키가 모두 있을 때만 앱에 리뷰 진입점을 표시합니다. DB 키가 없을 때 저장은 차단됩니다.

### 달력과 평점 조회

월별 `GET /v1/visits?month=YYYY-MM`의 각 방문에는 작성자 전용 `reviews` 배열이 있습니다. 항목은 menuName, stars, foodUploadId로 제한합니다. 연결된 활성 리뷰가 없는 사진은 비공개 GET에서도 404를 반환합니다. 사진 업로드 직후 리뷰를 저장하기 전의 미리보기에는 앱 메모리의 이미지를 사용합니다.

`GET /v1/stores/{id}/menus`의 storeAverage와 메뉴별 average는 삭제되지 않은 공개 리뷰의 평균입니다. 평가가 없으면 null이며 앱은 0점으로 표시하지 않습니다.
