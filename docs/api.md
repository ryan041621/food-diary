# API 및 서버 설계

[OpenAPI 3.1 명세](../api/openapi.json)와 [운영 Worker 코드](../worker/supabase.mjs)를 함께 관리합니다. 아래 [요청 목록](#운영-worker-api-목록)은 운영용 코드가 처리하는 경로입니다. 외부 서비스 설정, 사진 저장소, SQL 적용 여부에 따라 요청이 제한될 수 있습니다.

## 처음 읽는 예시 · 최근 방문 조회

앱에서 **최근 방문 20건 → 목록 새로고침**을 누르면 로그인한 회원의 방문 목록을 요청합니다. 아래는 가상 데이터입니다. 토큰은 문서와 로그에 남기지 않습니다.

```http
GET /v1/visits HTTP/1.1
Host: food-diary-visits.le850828.workers.dev
Authorization: Bearer <사용자 액세스 토큰>
```

```json
{
  "items": [
    {
      "id": "00000000-0000-4000-8000-000000000001",
      "storeName": "김치집",
      "recordedDate": "2026-12-13",
      "paidKrw": 8000
    }
  ],
  "monthSummary": {"month": "2026-12", "visitCount": 1, "paidKrw": 8000, "withAmount": 1},
  "previousMonths": []
}
```

- **200** 최근 방문은 최대 20건이며 이번 달 요약은 전체 월 기록을 집계합니다. 금액 미입력은 `null`, 0원은 숫자 `0`입니다.
- **월별 달력** `GET /v1/visits?month=2026-12`는 해당 월 전체를 반환합니다. 각 방문에는 식당 ID와 본인 리뷰 배열이 있고 예산 기능을 적용하면 응답에 `budget`이 포함됩니다.
- **400** 잘못된 월 형식은 `VALIDATION_ERROR`입니다. **401** 로그인 토큰 없이 주소창에서 조회하면 `UNAUTHORIZED`입니다.
- **상세와 리뷰** 목록의 id를 사용해 `GET /v1/visits/{visitId}`와 `GET /v1/visits/{visitId}/reviews`를 호출합니다. 사용자가 번호를 입력할 필요는 없습니다.

## 문서 관리와 범위

1. API를 추가·수정·삭제할 때 같은 변경에서 Worker, SQL 반환값, 앱 호출부와 OpenAPI의 메서드·경로·권한·헤더·본문·응답·오류를 대조합니다. 예제와 아래 설명도 함께 갱신합니다.
2. `node scripts/api-index.mjs`로 목록을 다시 만듭니다. 자동 생성 구간 밖의 설명과 예제는 직접 관리합니다.
3. `npm test`로 문서와 코드의 차이를 검사합니다. [경로 테스트](../verify/api-contract.test.mjs)는 로컬 모의 환경에서 GET·POST·PUT·PATCH·DELETE와 비회원 접근 여부를 확인합니다. 경로 선언 방식이 바뀌면 테스트도 갱신합니다. 본문과 응답 필드는 해당 기능별 테스트로 확인합니다.
4. 실제 운영 데이터에 쓰기 요청을 보내지 않고 예제를 검증합니다. API 문서 변경과 운영 배포 여부는 [진행 현황](../PROGRESS.md)에 구분해 남깁니다.

서버 주소의 `/v1`은 OpenAPI의 `servers`에 포함되어 있습니다. `/visit-check`와 `/visit-check/config`는 웹 진입·설정용입니다. 로컬 업로드와 다이어리, 메뉴 스캔 등 기존 비운영 설계는 명세의 `x-non-hosted-paths`에 보존했습니다. 회원 탈퇴는 확인 요청 후 `PUT /v1/me/withdrawal`, 메뉴 투표는 `POST /v1/stores/{storeId}/menus/votes`를 사용합니다.

메뉴 제안에 가격을 포함하면 16–128자의 `Idempotency-Key`가 필요합니다. 가격 없는 메뉴 제안, 메뉴 투표 및 식당 직접 등록에는 필수가 아닙니다. 직접 등록 제한 환경에서는 사진 증빙을 포함한 식당 신청 절차를 따릅니다.

<!-- api-index:start -->
## 운영 Worker API 목록

경로 52개 · HTTP 메서드별 요청 71개

| 요청 | 기능 | 접근 | 성공 코드 |
|---|---|---|---|
| `GET /v1/admin/appeals` | 검토 대기 이의 신청 | 관리자 | 200 |
| `POST /v1/admin/appeals/{appealId}/actions` | 이의 신청 승인 또는 기각 | 관리자 | 200 |
| `GET /v1/admin/menus` | 검토 대기 중인 타인의 메뉴 제안 최대 20건 | 관리자 | 200 |
| `POST /v1/admin/menus/{candidateId}` | 메뉴 승인 또는 반려 | 관리자 | 200 |
| `GET /v1/admin/reports` | 관리자 신고 대기열 | 관리자 | 200 |
| `POST /v1/admin/reports/{reportId}/actions` | 권한 있는 관리자 처리와 감사 기록 | 관리자 | 200 |
| `GET /v1/admin/revisits` | 재방문 심사 대기 목록 | 관리자 | 200 |
| `PUT /v1/admin/revisits/{visitId}` | 재방문 심사 결정 | 관리자 | 200 |
| `GET /v1/admin/store-locations/{storeId}` | 식당 위치 조회 | 관리자 | 200 |
| `PUT /v1/admin/store-locations/{storeId}` | 식당 위치 확정 | 관리자 | 200 |
| `GET /v1/admin/store-submissions` | 식당 심사 및 이력 | 관리자 | 200 |
| `PUT /v1/admin/store-submissions/{submissionId}` | 승인 또는 반려 | 관리자 | 200 |
| `GET /v1/admin/stores` | 식당 변경 이력 최근 50건 | 관리자 | 200 |
| `POST /v1/admin/stores/{storeId}` | 식당 중복 병합·주소 이전·폐업 처리 | 관리자 | 200 |
| `POST /v1/appeals` | 제재 이의 제기 | 회원 | 202 |
| `GET /v1/feed` | 공개 지역 피드 | 공개 | 200 |
| `GET /v1/food-photos/{photoId}` | 본인 음식 사진 조회 | 회원 | 200 |
| `PUT /v1/food-photos/{photoId}` | 음식 사진 저장 | 회원 | 200, 201 |
| `GET /v1/me` | 내 프로필 조회 | 회원 | 200 |
| `PUT /v1/me` | 프로필 저장 | 회원 | 200 |
| `GET /v1/me/blocks` | 내가 차단한 회원 목록 | 회원 | 200 |
| `PUT /v1/me/budget` | 월별 식비 목표 설정 또는 해제 | 회원 | 200 |
| `PUT /v1/me/favorite-details` | 방문 계획·태그·메모 수정 또는 해제 | 회원 | 200 |
| `GET /v1/me/favorites` | 내 즐겨찾기와 개인 메모 조회 | 회원 | 200 |
| `PUT /v1/me/favorites` | 즐겨찾기 추가 또는 해제 | 회원 | 200 |
| `GET /v1/me/progress` | XP·레벨·칭호·배지·미션 | 회원 | 200 |
| `GET /v1/me/sanctions` | 본인 조치와 이의 신청 결과 조회 | 회원 | 200 |
| `PUT /v1/me/withdrawal` | 다시 인증한 동일 회원의 탈퇴 처리 | 회원 | 202 |
| `POST /v1/me/withdrawal-challenge` | 재인증 전 현재 세션에서 탈퇴 확인 요청 | 회원 | 200 |
| `PUT /v1/members/{memberId}/block` | 차단 적용 | 회원 | 204 |
| `DELETE /v1/members/{memberId}/block` | 차단 해제 | 회원 | 204 |
| `PUT /v1/members/{memberId}/follow` | 팔로우 적용 | 회원 | 204 |
| `DELETE /v1/members/{memberId}/follow` | 팔로우 해제 | 회원 | 204 |
| `PUT /v1/menu-boards/{photoId}` | 검토용 메뉴판 한 장 업로드 | 회원 | 200, 201 |
| `GET /v1/menu-boards/{photoId}` | 작성자 또는 검토 중인 담당자의 메뉴판 조회 | 회원 | 200 |
| `POST /v1/menu-submissions` | 편집된 메뉴·가격 후보 등록 | 회원 | 202 |
| `GET /v1/ranking-regions` | 하위 행정구역 조회 | 공개 | 200 |
| `GET /v1/rankings` | 종합·지역 랭킹 | 공개 | 200 |
| `PUT /v1/receipts/{photoId}` | 비공개 영수증 업로드 | 회원 | 200, 201 |
| `GET /v1/receipts/{photoId}` | 내 방문에 연결된 영수증 조회 | 회원 | 200 |
| `POST /v1/reports` | 신고 접수 | 회원 | 202 |
| `POST /v1/reviews` | 음식 리뷰와 방문 보상 기록 | 회원 | 201 |
| `GET /v1/reviews/{reviewId}` | 리뷰 상세 | 공개 | 200 |
| `PATCH /v1/reviews/{reviewId}` | 리뷰 별점·한줄평 또는 공개 범위 수정 | 회원 | 200 |
| `DELETE /v1/reviews/{reviewId}` | 리뷰 삭제 표시 | 회원 | 200 |
| `GET /v1/reviews/{reviewId}/comments` | 공개 댓글 | 공개 | 200 |
| `POST /v1/reviews/{reviewId}/comments` | 댓글 작성 | 회원 | 201 |
| `PUT /v1/reviews/{reviewId}/like` | 좋아요 적용 | 회원 | 204 |
| `DELETE /v1/reviews/{reviewId}/like` | 좋아요 해제 | 회원 | 204 |
| `GET /v1/reviews/{reviewId}/photo` | 공개 리뷰 접근 권한 확인 후 음식 사진 조회 | 공개 | 200 |
| `GET /v1/search` | 자체 DB 통합 검색 | 공개 | 200 |
| `GET /v1/search/map-stores` | 위치 검토가 완료된 영업 중 식당 조회 | 공개 | 200 |
| `GET /v1/search/naver` | 네이버 지역 검색 일시 조회 | 공개 | 200 |
| `GET /v1/store-evidence/{photoId}` | 간판 사진 조회 | 회원 | 200 |
| `PUT /v1/store-evidence/{photoId}` | 간판 사진 저장 | 회원 | 200, 201 |
| `GET /v1/store-submissions` | 내 식당 신청 내역 | 회원 | 200 |
| `POST /v1/store-submissions` | 독립 수집 음식점 등록 또는 정보 수정 요청 | 회원 | 202 |
| `POST /v1/stores` | 식당 직접 등록 | 회원 | 200 |
| `GET /v1/stores/{storeId}` | 음식점 상세와 메뉴 | 공개 | 200 |
| `GET /v1/stores/{storeId}/menus` | 식당 메뉴·가격 이력·제안 조회 | 회원 | 200 |
| `POST /v1/stores/{storeId}/menus` | 식당 메뉴 또는 가격 제안 | 회원 | 200 |
| `POST /v1/stores/{storeId}/menus/votes` | 다른 회원의 메뉴 제안에 의견 제출 | 회원 | 200 |
| `POST /v1/visits` | 방문과 개인 지출 기록 생성 | 회원 | 201 |
| `GET /v1/visits` | 내 최근 방문 20건 또는 월별 달력 조회 | 회원 | 200 |
| `GET /v1/visits/{visitId}` | 영수증 ID와 지출 버전을 포함한 내 방문 조회 | 회원 | 200 |
| `PATCH /v1/visits/{visitId}` | 개인 지출·영수증 수정 | 회원 | 200 |
| `PUT /v1/visits/{visitId}` | 내 방문 식당·날짜·메모 변경 | 회원 | 200 |
| `DELETE /v1/visits/{visitId}` | 연결 이력이 없는 내 일반 방문 삭제 | 회원 | 200 |
| `POST /v1/visits/{visitId}/capture-token` | GPS 방문 증거용 촬영 시작 | 회원 | 201 |
| `GET /v1/visits/{visitId}/reviews` | 내 방문의 삭제되지 않은 리뷰 조회 | 회원 | 200 |
| `PUT /v1/visits/{visitId}/verification` | GPS 방문 인증 요청 | 회원 | 200 |
<!-- api-index:end -->

## 공통 규칙과 설계 배경

- 인증은 Supabase 사용자 토큰의 서명·발급자·대상·만료를 검증한 뒤 subject로 식별합니다. 요청 본문의 사용자 ID에 권한을 부여하지 않습니다. 관리자 권한은 별도 역할로 확인합니다. 공개 조회에서도 차단·비공개·삭제 상태를 검사합니다.
- POST 기록·방문·기여·신고의 멱등 키는 회원·경로·키를 기준으로 저장합니다. 같은 키와 같은 정규화된 요청의 재전송은 이전 결과를 반환하며, 다른 요청이면 409를 반환합니다. XP와 지출은 방문 단위로 처리합니다.
- 운영용 사진 전송은 종류별 PNG PUT 경로를 사용합니다. 업로드 예약과 서명 URL 방식은 별도 설계이며 아래 운영용 사진 전송과 구분합니다.
- 음식 사진은 단일 `foodUploadId`를 받으며 `stars`의 소수·범위 초과를 요청 검증에서 거절합니다. 메뉴판 사진과 영수증은 별도 유형입니다. 방문 GPS 인증은 서버 발행의 짧은 수명 촬영 토큰을 사용합니다. 제시된 위치가 검증되지 않아도 일반 기록 전환이 가능합니다.
- 자체 검색과 네이버 지역 검색은 별도 경로입니다. 네이버 검색 응답은 출처·원본 링크와 반환 순서·내용을 유지하여 표기합니다. 외부 결과를 DB, 검색 인덱스, 관리 대기열, 캐시 또는 로그에 저장하지 않는 것을 기본값으로 구현합니다. 직접 등록 양식은 네이버 결과에서 값이나 좌표를 복사하지 않습니다. [네이버 검색 API 약관](https://developers.naver.com/products/terms/) · [저장·재가공 FAQ](https://developers.naver.com/products/intro/faq/faq.md)
- API 오류는 `code`, 사용자용 `message`, 추적용 `requestId` 및 해당 시 `field`를 반환합니다. 대표 오류 코드는 `VALIDATION_ERROR`, `UPLOAD_NOT_READY`, `PHOTO_DUPLICATE`, `VISIT_MISMATCH`, `IDEMPOTENCY_CONFLICT`, `RATE_LIMITED`, `PROVIDER_UNAVAILABLE`입니다. XP 일일 한도는 성공 응답의 `daily_limit`으로 표시합니다. 조회 권한이 없는 비공개 리소스는 404입니다.

### 비공개 음식 사진

운영용 Worker에서는 동일 출처의 Worker를 통해 로그인한 사람만 `PUT /v1/food-photos/{uuid}`와 `GET /v1/food-photos/{uuid}`를 사용합니다. Worker가 Supabase Auth에서 소유자를 확인하고 R2 경로를 결정합니다. 클라이언트가 선택한 UUID는 재시도 시 유지합니다. PNG 전송 크기는 최대 5 MiB이며 서버는 RGB 또는 RGBA 8비트, 비인터레이스, 각 변 1,024픽셀 이내만 받습니다. 압축 해제 크기와 필터, 청크 CRC를 검사하고 부가 정보를 제거한 PNG를 다시 생성합니다. 처음 저장하면 201, 동일 결과 재시도는 200, 같은 경로의 다른 사진은 409입니다. 조회는 소유자 전용이며 응답을 캐시하지 않습니다.

시범 저장소와 `FOOD_PHOTOS` 바인딩을 모두 사용할 수 없으면 503을 반환합니다. 저장 결과의 SHA-256은 재생성한 PNG 바이트 기준이며 유사도는 [별도 검토](#신고된-공개-사진-비교)에만 사용합니다. 리뷰 등록 시 클라이언트가 보낸 해시 또는 경로를 신뢰하지 않습니다.

### 방문 리뷰와 XP

- 앱은 방문 상세 또는 월별 달력에서 `GET /v1/visits/{visitId}/reviews`로 본인의 삭제되지 않은 리뷰를 조회합니다.
- `POST /v1/reviews`는 Idempotency-Key, visitId, menuId, foodUploadId 한 개, 정수 stars, visibility, 선택 body를 받습니다. Worker가 현재 회원의 비공개 객체를 조회하고 회원 UUID·사진 UUID·저장한 SHA-256을 콜론으로 이어 HMAC-SHA256 서명을 생성합니다. 앱에는 서명을 반환하지 않습니다. Supabase도 auth.uid() 기준으로 서명을 검증합니다.
- 방문 잠금 후 사진, 리뷰, XP, 재시도 결과를 하나의 트랜잭션에 저장합니다. 같은 키로 같은 내용을 다시 보내면 최초 응답을 반환합니다. 다른 입력이나 다른 요청에서 이미 사용한 사진은 409입니다.
- `PATCH /v1/reviews/{id}`는 본인 리뷰의 공개 범위만 바꾸는 `{visibility}` 또는 별점·한줄평을 바꾸는 `{stars,body,oldStars,oldBody}`를 받습니다. 내용 수정에는 photo-pilot.sql이 필요합니다. 별점은 정수 1–5, 한줄평은 1,000자 이내입니다. 이전 값이 다르면 409로 새로고침을 요청합니다. 동일 내용 재시도는 성공하며 사진·메뉴·공개 범위·XP는 유지됩니다. `DELETE /v1/reviews/{id}`는 본인 리뷰를 비공개로 전환하고 삭제 시각을 기록합니다. 시범 DB에서는 삭제 시 사진 행도 제거됩니다. R2 실물 파일 정리는 [사진 정리 절차](photo-recovery.md)를 따릅니다.
- DB에 extensions.pgcrypto가 필요합니다. 별도 비밀 관리 경로로 32바이트 난수를 소문자 64자리 16진수 문자열로 만들어 Worker secret PHOTO_SIGNING_KEY와 비공개 food_diary.photo_signing의 단일 행 secret에 같은 문자열을 설정합니다. 값은 소스, 배포 로그, 채팅에 남기지 않습니다. Worker에 FOOD_PHOTOS와 키가 모두 있을 때만 앱에 리뷰 진입점을 표시합니다. DB 키가 없을 때 저장은 차단됩니다.

### 달력과 평점 조회

월별 `GET /v1/visits?month=YYYY-MM`의 각 방문에는 작성자 전용 `reviews` 배열이 있습니다. 항목은 menuName, stars, foodUploadId로 제한합니다. 연결된 활성 리뷰가 없는 사진은 비공개 GET에서도 404를 반환합니다. 사진 업로드 직후 리뷰를 저장하기 전의 미리보기에는 앱 메모리의 이미지를 사용합니다.

`GET /v1/stores/{id}/menus`의 storeAverage와 메뉴별 average는 삭제되지 않은 공개 리뷰의 평균입니다. 평가가 없으면 null이며 앱은 0점으로 표시하지 않습니다.

### 성장 기록

로그인한 본인의 `GET /v1/me/progress`는 누적 xp, level, 다음 레벨의 누적 기준 nextLevelXp(100레벨에서 null), 한국 시간 기준 오늘 사용한 방문 보상 횟수 todaySlotsUsed, 기록 미션 missions를 제공합니다. title과 badges는 미션과 전문 분야별 인증 실적으로 획득한 대표 칭호와 배지입니다. 획득 전에는 각각 null과 빈 배열입니다. 누적 XP는 회수를 반영한 방문 원장과 기록 미션 지급 내역을 합산합니다. 미션은 개인 성장에만 포함합니다.

일반 방문의 activity_date는 한국 시간 기준 서버 접수일이며 recorded_date는 다이어리 표시와 지출 집계에 사용합니다. 과거 앱이 저장한 일반 방문은 아직 지급 슬롯이 없고 생성 시각이 있으면 리뷰 등록 시 기준일을 바로잡습니다. 인증 방문과 이미 발급한 슬롯의 날짜는 유지합니다.

기록 미션 버전 1은 리뷰를 서버에 등록한 서로 다른 한국 날짜로 계산합니다. 일일 1일 10 XP, 월요일 시작 주간 3일 100 XP, 매월 10일 200 XP입니다. 같은 기간에 같은 미션을 다시 지급하지 않습니다. 리뷰 응답의 missionXp는 해당 요청에서 받은 미션 보상이며 기본 방문 보상 xpGranted와 별도로 표시합니다. 이미 받은 보상은 리뷰를 삭제해도 중복 지급되지 않습니다.


### 내 프로필

`GET /v1/me`는 인증된 본인의 닉네임과 선택 항목만 반환합니다. 최초 설정이 필요하면 404와 PROFILE_REQUIRED를 반환합니다. 앱은 이 오류에만 설정 화면을 열며, 통신 실패 시에는 재시도 화면을 표시합니다.

`PUT /v1/me`로 nickname(필수, 공백 제거 후 1–30자), favoriteFood와 activityRegion(각 선택, 최대 80자), regionId(선택 UUID)를 저장합니다. 관심 음식과 활동 지역은 빈 문자열 또는 null로 지울 수 있습니다. 회원 식별자는 인증 세션에서 가져옵니다. 활동 지역은 순위 집계에 사용하지 않습니다.


### 공개 리뷰와 차단

- `GET /v1/feed`의 q는 음식점·주소·메뉴·닉네임 부분 검색, regionId는 식당 지역 UUID, cursor는 앞 페이지의 nextCursor입니다. 최신순 20건을 제공하며 시각이 같으면 리뷰 UUID로 순서를 정합니다.
- `GET /v1/reviews/{id}`와 `GET /v1/reviews/{id}/photo`는 피드와 같은 공개 조건을 매번 확인합니다. 사진은 같은 출처의 Worker가 직접 반환하며 R2 주소를 제공하지 않습니다. 유효하지 않은 인증 정보를 익명 요청으로 바꾸지 않습니다.
- `PUT /v1/members/{id}/block`은 차단, DELETE는 차단 해제입니다. `GET /v1/me/blocks`는 자신이 차단한 회원의 ID와 닉네임만 제공합니다. 차단은 두 계정 사이에 적용되며 비회원의 공개 자료 열람은 가능합니다.

### 리뷰 반응·댓글·신고

- 로그인한 회원은 `PUT /v1/members/{id}/follow`와 `PUT /v1/reviews/{id}/like`로 팔로우와 좋아요를 등록합니다. 같은 주소의 DELETE로 취소합니다. 두 작업 모두 성공 시 204입니다. 회원 차단 시 두 계정 사이의 팔로우와 좋아요는 해제됩니다. 차단 해제 시 자동 복원되지 않습니다.
- `GET /v1/reviews/{id}/comments`는 리뷰의 공개 조건과 차단 관계를 확인하고 최신 댓글부터 20개씩 반환합니다. 다음 페이지에는 nextCursor를 cursor로 전달합니다. POST 요청은 body에 공백 제외 내용이 있는 500자 이내의 댓글을 받습니다.
- `POST /v1/reports`는 entityType, entityId, reason을 받아 접근 가능한 대상의 신고를 접수합니다. 사유는 1–1,000자이며 성공 시 202와 신고 ID 및 상태만 반환합니다. 신고 자체로 대상을 숨기지 않습니다.
- 댓글과 신고 POST에는 Idempotency-Key가 필요합니다. 회원별로 동일 키에 다른 내용이 들어오면 409를 반환합니다. 일반 회원은 신고 테이블에 직접 접근할 수 없습니다.

### 신고 검토와 처리 이력

권한은 비공개 food_diary.staff 테이블에서 조회합니다. 운영 DB 담당자가 계정을 확인한 뒤 별도로 역할을 부여해야 합니다. 초기 설치 시 지정된 관리자는 없으며 본인 프로필 변경 요청으로 역할을 설정할 수 없습니다.

- auditor는 검토 대기와 처리 완료 내역을 조회합니다. moderator는 조회와 처리 모두 가능합니다. API는 요청마다 DB에서 권한을 확인합니다.
- `GET /v1/admin/reports?status=pending` 또는 `status=closed`는 20건씩 반환합니다. 다음 요청의 cursor에 nextCursor를 전달합니다. 신고자의 ID, 결제액, 비공개·삭제 리뷰의 원문은 제공하지 않습니다.
- `POST /v1/admin/reports/{reportId}/actions`는 Idempotency-Key와 action, reason, expectedVersion을 받습니다. 기본 조치는 dismiss, hide, restore이며 제재 조치는 아래에서 설명합니다. 숨김은 리뷰와 댓글에 적용하며, 해당 신고로 숨긴 콘텐츠만 복구할 수 있습니다. 숨김 해제는 작성자의 공개 범위와 삭제 상태를 유지합니다.
- 처리는 신고 행 잠금, 버전 검사, 콘텐츠 상태 변경과 처리 근거 기록까지 한 트랜잭션입니다. 재시도는 최초 응답을 반환하고 오래된 버전이나 키 재사용 충돌은 409로 응답합니다.


### 회원 조치와 이의 신청

운영자가 신고 처리 시 warn(경고), restrict(커뮤니티 쓰기 제한), revoke_xp(방문 XP 회수)를 선택할 수 있습니다. 담당자가 처리 사유를 입력하며 대상 회원도 이 사유를 볼 수 있습니다. 신고자 정보나 내부 메모를 입력하지 않습니다. 제한 기간은 days로 명시하며 임시 입력 범위는 1–365일입니다. 제한 중에도 비공개 기록, 삭제, 비공개 전환, 기존 팔로우·좋아요 취소, 신고와 이의 신청이 가능합니다. 기간이 끝나면 쓰기가 자동으로 허용됩니다.

- `GET /v1/me/sanctions`는 로그인한 회원의 조치와 이의 심사 결과만 반환합니다. `POST /v1/appeals`에 sanctionId와 reason을 전송합니다. 조치당 한 건을 접수하며 동일한 요청 키의 재시도를 지원합니다.
- `GET /v1/admin/appeals`는 심사 대기 목록입니다. 감사 담당자는 조회만 가능하며 검토 담당자는 `POST /v1/admin/appeals/{appealId}/actions`에 action(accept 또는 reject), reason, expectedVersion을 전송합니다. 본인에게 내려진 조치는 직접 심사할 수 없습니다.
- 회수는 신고된 리뷰가 속한 방문의 원장 합계를 개인 누적 XP에서 제외합니다. 기존 방문 슬롯과 미션 지급 내역은 유지합니다. 해당 이의가 수용되면 회수 상태를 해제하며 별도의 중복 보상은 없습니다. 원래 조치와 이의 판단은 감사 이력에 남습니다.

### 웹 방문 인증

- 한국 시간 오늘의 일반 방문에서만 `POST /v1/visits/{visitId}/capture-token`을 요청합니다. 서버에 검토된 식당 좌표가 있어야 합니다. 권한 요청 전에 토큰을 발행합니다.
- 인증은 선택입니다. 동의 시 브라우저 카메라로 촬영하고 한 번만 위치를 요청합니다. 브라우저가 반환한 위치는 위조될 수 있습니다. 서버가 확인할 수 있는 시각은 토큰 발행과 사진 수신 시각입니다.
- [GPS 시범 SQL](../db/gps-pilot.sql)을 적용하면 본인의 방문 리뷰 목록에 `verification`과 `gpsStatus`가 추가됩니다. `ready`일 때만 촬영을 제안합니다. `no_location`은 확인된 위치 없음, `not_today`는 당일 조건 불충족, `closed`는 이미 인증 또는 심사 처리된 방문입니다. 좌표는 반환하지 않습니다. 시범 모드에서 이 필드가 없으면 일반 사진 리뷰만 제공합니다.
- 사진 업로드와 리뷰 저장 성공 후 `PUT /v1/visits/{visitId}/verification`에 Evidence를 보냅니다. 두 경로 모두 본인 인증과 Idempotency-Key가 필요합니다. R2 사용 시 Worker는 본인 객체의 업로드 시각에 별도 HMAC을 붙입니다. 사진 시범 모드에서는 Worker 전용 헤더를 검증하는 `food_diary_pilot_verify`가 본인 사진의 최초 DB 저장 시각을 조회합니다. DB는 사진과 방문 소유권, 토큰 발행 후 5분 이내 업로드, 업로드 후 24시간 이내 제출, 한국 활동일 일치, 정확도 50m 이내와 식당 거리 100m 이내를 확인합니다. 원본 위치는 테이블에 쓰지 않습니다. 운영 로그에서 요청 본문과 SQL 매개변수 수집을 비활성화해야 합니다.
- 120분 이내 같은 식당의 별도 방문은 pending으로 기록합니다. moderator 권한으로만 `public.food_diary_decide_revisit(visit_input,approve_input,reason_input)`을 호출할 수 있습니다. 본인 심사는 금지하며 결정과 사유는 별도 기록합니다. 승인하면 동일 슬롯에서 차액을 지급하고 거절하면 일반 방문으로 유지합니다. 자동 승인이나 민감한 사진의 관리자 공개는 지원하지 않습니다.

### 전국·지역 랭킹

- `GET /v1/ranking-regions`는 시도 목록을 반환합니다. 시도와 시군구의 ID를 차례로 `parentId`에 넣어 하위 지역을 조회합니다. 운영자가 검토한 지역만 표시합니다.
- `GET /v1/rankings?period=week`에서 week, month, all을 지원합니다. `asOf`는 조회할 한국 시간 기준 주·월을 선택합니다. 전체 기간은 현재까지의 누계입니다. `regionId`를 생략하면 전국입니다. 로그인 시 차단 관계를 순위 계산 후 제외하여 다른 사람의 순위는 그대로 유지합니다.
- 방문 저장 당시 식당의 읍면동·시군구·시도를 보존합니다. 매 조회 때 방문 원장을 집계합니다. 지역 미지정 방문도 전국에는 집계됩니다. 공개 리뷰가 하나 이상 있고 인증 보상이 있는 방문만 인정합니다. 성장 미션, 댓글, 좋아요, 프로필 지역은 반영하지 않습니다.
- 기간 종료 후 48시간은 잠정 순위입니다. 확정 기간에는 마감 전에 인증 보상이 지급되고 그 전에 공개한 리뷰가 있는 방문만 포함합니다. 삭제, 비공개 전환, 숨김, XP 회수와 이의 수용에 따른 정정은 마감 후에도 반영합니다.
- `GET /v1/me/progress`의 weeklyRank는 가장 최근 인증한 지역이 있는 방문의 읍면동 순위입니다. 해당 방문이 없으면 전국 순위를 반환합니다. 점수가 없으면 rank는 null입니다.

### 식당 탐방과 전문 칭호

- 기록 미션의 기준일은 한국 시간입니다. 식당 탐방은 방문별 첫 리뷰를 등록한 날을 사용합니다. 한 방문에 다음 주에 추가한 리뷰는 새 방문으로 세지 않습니다. 기간 내 같은 식당은 한 번만 집계합니다. 삭제·숨김 처리된 리뷰만 남은 방문은 진행 중인 탐방에서 제외합니다.
- 기여 미션은 승인일 기준으로 서로 다른 메뉴 ID를 집계합니다. 같은 메뉴의 가격 제안을 여러 번 승인해도 한 달에 한 건만 인정합니다. 회원의 승인 내역을 메뉴 검토 시점에 확인하고 보상을 지급합니다. 각 미션의 지급 키는 회원·미션·기간 시작일입니다.
- `GET /v1/me/progress`의 specialties는 분야명 name, 서로 다른 인증 식당 수 current, 기준 target과 규칙 버전 version을 제공합니다. 버전 1은 식당 3곳을 임시 기준으로 적용합니다. 운영자가 지정한 분야가 없으면 승인된 메뉴 이름 양끝의 공백을 제거하고 소문자로 통일합니다. 개인 성장에는 비공개 리뷰도 포함합니다. 숨김·삭제, XP 회수로 근거가 사라지면 해당 분야의 칭호와 배지를 다시 계산합니다. 조건을 만족하는 분야 중 식당 수가 가장 많은 분야가 대표 칭호가 됩니다. 동률이면 분야명순으로 선택합니다.

### 메뉴판 첨부와 담당자 검토

- 식당 메뉴 화면에서 이름과 선택 가격을 직접 입력합니다. 사진이 없는 기존 제안도 유지합니다. 사진 저장이 활성화되면 한 제안에 메뉴판을 6장까지 순서대로 첨부할 수 있습니다. 사진은 개인 정보가 없도록 준비합니다.
- `PUT /v1/menu-boards/{photoId}`는 로그인한 사용자의 전용 경로에 정규화한 PNG를 저장합니다. `POST /v1/menu-submissions`에 storeId, candidate(name, priceKrw), menuBoardUploadIds와 Idempotency-Key를 보냅니다. 가격이 없으면 null을 사용합니다. Worker가 업로드 소유자와 해시를 확인하고 메뉴판 전용 서명을 생성합니다. DB에서 제안과 사진을 함께 저장하며, 기존 사진 해시 중복이나 같은 키의 내용 변경은 409입니다. 동일 키 재시도는 기존 결정 상태를 반환합니다. OCR 연동과 scanJobId 처리는 대기 중입니다.
- `GET /v1/menu-boards/{photoId}`는 제출 후 작성자와 검토 대기 중인 건의 moderator에게만 허용합니다. 식당 메뉴 목록과 투표 목록에는 사진 ID를 제공하지 않습니다. 음식 사진과 메뉴판의 저장 경로 및 서명을 분리합니다.
- `GET /v1/admin/menus`는 본인 제안을 제외한 오래된 대기 건부터 20개를 반환합니다. `POST /v1/admin/menus/{candidateId}`에 approve, reason과 Idempotency-Key를 전달합니다. moderator 권한과 본인 여부를 확인한 뒤 결정자, 사유, 시간, 키를 저장합니다. 재시도 시 같은 담당자의 동일 결정만 인정합니다. 승인 시 메뉴와 가격 이력을 갱신합니다.
- 메뉴판 사진이 붙은 제안이 처음 승인되면 해당 승인일이 속하는 한국 시간 월요일 시작 주간에 50 XP를 한 번 지급합니다. 사진 없는 제안과 반려 건은 주간 메뉴판 보상에서 제외합니다.

### 지출 수정과 비공개 영수증

- 방문 저장 후 `GET /v1/visits/{visitId}`로 결제액, receiptUploadId, expenseVersion을 불러옵니다. 사진 저장소 없이도 결제액을 편집할 수 있습니다.
- `PUT /v1/receipts/{photoId}`는 로그인한 작성자의 비공개 receipt 경로에 한 장을 저장합니다. 다른 파일로 교체하려면 새 UUID가 필요합니다. 사진은 웹에서 긴 변 1024픽셀 이하의 PNG로 변환합니다. Worker에서 재검증하고 메타데이터를 제거합니다.
- `PATCH /v1/visits/{visitId}`에 현재 버전을 큰따옴표로 감싼 If-Match 헤더와 변경할 필드만 보냅니다. paidKrw는 정수 원 단위이며 0은 무료, null은 미입력입니다. receiptUploadId는 새 사진 UUID이며 null은 첨부 삭제입니다. 두 필드 모두 생략하면 400입니다. DB는 방문 소유자, 버전, 사진 유형별 서명을 확인해 한 번에 변경합니다. 같은 결과를 재요청하면 현재 값을 반환하고, 다른 수정과 충돌하면 409를 반환합니다.
- `GET /v1/receipts/{photoId}`는 작성자 본인의 해당 방문에 현재 연결된 파일만 반환합니다. 공개 리뷰·피드와 관리자 기능에 영수증과 결제액을 전달하지 않습니다. 교체·삭제 시 접근을 차단하고 커밋 후 R2에서 폐기합니다. 삭제 확인이 누락된 파일은 같은 계정의 다음 지출 수정 때 20건씩 재시도합니다. 업로드 후 연결을 완료하지 않은 파일 및 장기 미접속 계정의 별도 정리 작업이 필요합니다.

### 식당 변경 이력과 검색

- `POST /v1/admin/stores/{storeId}`는 moderator에게만 허용합니다. Idempotency-Key와 사유 reason을 필수로 받습니다. action이 merge이면 남길 식당의 targetId, move이면 새 address를 전달합니다. close는 추가 인자가 없습니다. 동일한 변경 재시도는 저장된 결과를 반환합니다. 대상이 비활성 상태이거나 새 주소에 같은 이름의 식당이 있으면 409를 반환합니다.
- `GET /v1/admin/stores?q=검색어`는 moderator와 auditor가 이전·이후의 식당 이름이나 주소로 최신 50개 변경 내역을 조회합니다. 결정자, 시각, 사유를 보존합니다. 일반 회원에게는 이 내역을 제공하지 않습니다.
- 이전은 새 식당 ID를 생성합니다. 주소, 음식점 ID, 메뉴 ID 및 방문 시점의 지역을 기존 방문에 유지합니다. 옛 주소의 GPS 좌표는 더 이상 인증에 쓰지 않으며 변경된 곳의 좌표와 행정구역은 별도 확인 후 지정합니다. 병합은 다른 영업 중인 식당을 대표로 연결합니다. 새 주소로 이전한 후 옛 주소와 동일한 이름으로 재입점하는 경우에는 별도의 운영 검토가 필요합니다.
- 검색과 공개 `GET /v1/stores/{storeId}`는 옛 이름·주소 또는 ID를 현재 대표 식당으로 연결합니다. 동명 메뉴는 공백과 대소문자를 정규화해 기존 승인 가격 이력과 공개 평점을 합산합니다. 비공개 방문, 숨김·삭제 리뷰 및 제안자 정보는 공개 상세에 포함하지 않습니다. 폐업한 식당은 공개 검색에서 제외합니다.
- 이전·병합·폐업 처리된 원본에는 새 방문과 새 메뉴 제안, 대기 메뉴 승인을 허용하지 않습니다. 이미 저장된 방문의 재시도와 과거 기록 조회는 유지합니다. 진행 중인 식당 수 미션, 분야별 전문 칭호, 재방문 판정에는 대표 식당 ID를 사용합니다. 이미 지급된 미션 보상은 소급 변경하지 않습니다.

## 식당 위치와 재방문 심사

- `GET /v1/admin/store-locations/{storeId}`는 moderator와 auditor가 영업 중인 식당의 좌표, 시도·시군구·읍면동, 검토 근거와 현재 version을 조회합니다. 최초 버전은 0입니다.
- `PUT /v1/admin/store-locations/{storeId}`는 moderator가 독립 확인한 province, district, town, latitude, longitude, reason, version을 받습니다. 같은 담당자의 동일한 직전 요청은 재시도할 수 있습니다. 다른 변경이 먼저 반영되면 409를 반환합니다. 이전 방문 지역은 유지합니다.
- `GET /v1/admin/revisits`는 moderator 본인 방문을 제외하고 오래된 대기 건부터 최대 20개를 제공합니다. minutesApart는 같은 식당의 가장 가까운 인증과의 분 단위 간격입니다. 원본 위치와 회원 식별 정보는 제공하지 않습니다.
- `PUT /v1/admin/revisits/{visitId}`는 moderator가 approve와 reason으로 결정합니다. 근거가 유효하지 않은 건은 일반 기록으로만 유지할 수 있습니다. 심사 사유에는 회원 개인정보를 입력하지 않습니다.

## 웹 소셜 로그인

`GET /visit-check/config`의 providers는 Worker 환경 변수 `OAUTH_PROVIDERS`에서 읽습니다. 기본값은 빈 목록입니다. 허용하는 식별자는 `kakao`, `google`, `custom:naver`, `apple`이고 쉼표로 구분합니다. 공급자 비밀 키는 Supabase 인증 설정에서만 관리합니다.

1. 공급자 콘솔에는 해당 Supabase 프로젝트의 Auth 콜백을 등록합니다. Supabase의 허용 복귀 주소에는 Worker의 정확한 HTTPS 루트 주소를 등록합니다. 와일드카드를 피하고 운영 로그에 쿼리 문자열이 수집되지 않는지 확인합니다.
2. 검증 환경에서 한 공급자씩 활성화합니다. 새 사용자에게 필수 닉네임 화면이 뜨는지, 기존 사용자에게 같은 회원 ID가 돌아오는지, 취소와 새로고침에서 로그인 상태가 생기지 않는지 확인합니다. 네이버는 Custom OAuth의 중첩 response.id 매핑, 이메일 미제공, 반복 로그인 검증 전에는 노출하지 않습니다.
3. 앱은 PKCE S256으로 Supabase 인증을 시작합니다. 같은 탭의 sessionStorage에 확인값을 보관하고 복귀 시 주소와 저장값을 정리합니다. 앱이 허용하는 복귀 대기 시간은 10분입니다. 복귀 후 설정 조회에 실패하면 같은 탭에서 다시 시도할 수 있습니다. 확인값은 메모리에만 남기고 교환 요청 직전 폐기합니다. 다른 계정 로그인 성공, 로그아웃, 새 인증 시작 시 이전 요청은 폐기합니다. 로그인 교환 실패 시 새 요청으로 다시 시작합니다. 세션 토큰은 메모리에만 유지합니다.

웹 클라이언트만 적용했습니다. 네이티브 앱의 딥 링크 복귀와 Apple 기기 테스트는 별도입니다.

## 식당 등록 신청

같은 장소의 상호·주소 오기를 정정할 때는 신청에 `correctionOf` 객체로 원래 식당의 id, name, address를 포함합니다. 기존 정보와 제안 내용은 검토 화면에서 비교합니다. 승인 시 최신 버전과 원래 값, 영업 상태, 다른 식당과의 중복을 다시 확인합니다. 먼저 승인된 수정이 있으면 409를 반환하며 담당자가 기존 신청을 반려할 수 있습니다. 기존 식당 ID와 방문·리뷰·결제 내역, 인증 좌표는 유지됩니다. 실제 이전·폐업은 식당 관리 화면에서 처리합니다.

사진 기능 연결 후 `PUT /v1/store-evidence/{photoId}`로 직접 찍은 간판 PNG 한 장을 비공개 저장합니다. `POST /v1/store-submissions`는 Idempotency-Key, name, address, lat, lng, evidenceUploadId를 받습니다. 좌표는 신청자가 직접 확인한 식당 위치입니다. 회원의 기기 위치를 자동 수집하지 않습니다. Worker가 사진 소유자와 저장된 파일 해시를 확인하고 용도를 구분한 HMAC을 DB에 전달합니다.

- `GET /v1/store-submissions`에서 본인의 신청 상태와 처리 사유를 조회합니다. 신청 시점에는 식당이 생성되지 않습니다.
- `GET /v1/admin/store-submissions`에서 moderator는 다른 회원의 대기 신청을 오래된 순서로 보고 결정 이력을 확인합니다. auditor는 처리 이력만 볼 수 있습니다. 목록은 최대 50개입니다. 심사 대기 건의 좌표와 사진 ID는 moderator에게만 전달합니다.
- `GET /v1/store-evidence/{photoId}`는 작성자 또는 심사 중인 건의 moderator만 허용합니다. 처리 직후 담당자의 사진 조회 권한은 종료됩니다.
- `PUT /v1/admin/store-submissions/{submissionId}`는 approve와 reason을 받습니다. 검토 사유는 신청자에게도 표시합니다. 같은 결정 재시도는 허용하며 결정 변경은 거절합니다. 신규 신청을 승인할 때만 식당을 만들며 인증용 위치와 지역은 별도로 검토합니다.

기존 `POST /v1/stores`는 DB에 사진 서명 키가 없는 이전 환경에서만 직접 등록합니다. 운영 전 R2, Worker와 DB의 동일 서명 키, 독립된 검토 계정 및 앱 버전을 함께 준비해야 합니다. DB 서명 키만 먼저 등록하면 기존 앱의 직접 등록이 차단됩니다.

## 검토 중 방문 XP 보류

`POST /v1/admin/reports/{id}/actions`의 `hold_xp`와 `release_xp`는 신고를 pending으로 유지하고 처리 버전을 하나 올립니다. moderator가 타인의 공개 리뷰에 대해 사유, expectedVersion, Idempotency-Key를 제출합니다. 같은 방문에 여러 리뷰가 있어도 보류는 한 번만 가능합니다. 해제는 해당 보류를 시작한 신고에서 처리합니다.

보류 중에는 기본 XP와 GPS 보너스를 누적 경험치, 전문 칭호 조건, 지역·전체 랭킹에서 제외합니다. 방문 슬롯과 원장, 별도 미션 보상은 유지합니다. 회원은 `GET /v1/me/progress`의 heldXp로 보류된 XP을 확인합니다. 신고 종결 시 보류가 자동으로 끝납니다. 회수 결정은 별도 제재로 이어지며 기존 이의 신청 절차를 따릅니다.

## 회원 탈퇴와 재인증

프로필 수정 화면에서 회원 탈퇴를 선택합니다. 최초 닉네임 입력 화면에서도 접근할 수 있습니다. 비밀번호는 Supabase Auth에만 보냅니다.

1. `POST /v1/me/withdrawal-challenge`에 빈 JSON 객체와 Idempotency-Key를 보냅니다. 동일 회원의 같은 세션에서는 유효한 5분 동안 동일한 확인값을 반환합니다.
2. 같은 계정의 비밀번호 또는 소셜 로그인으로 다시 인증합니다. DB가 Supabase JWT의 회원 ID, session_id 변경, amr의 password 또는 oauth 인증 시각을 검사합니다. 갱신된 토큰만으로는 승인되지 않습니다. 소셜 로그인에서는 확인값을 현재 탭의 PKCE 상태에만 넣고 복귀 후 최종 확인 화면을 엽니다.
3. 사용자가 ‘탈퇴’를 입력하고 확정하면 새 세션에서 `PUT /v1/me/withdrawal`에 challenge와 confirm=true를 보냅니다. 사용자가 대상 회원 ID를 지정할 수 없습니다. 처리 중 같은 요청을 다시 보내도 결과는 202 processing입니다.
4. 탈퇴 표식과 앱 데이터 정리는 같은 DB 트랜잭션에서 처리합니다. 이후 DB의 회원별 접근 함수와 사진 업로드가 이전 세션의 접근을 차단합니다. 공개 콘텐츠는 비회원에게도 허용한 범위에서 계속 조회할 수 있습니다.

프로필, 방문과 지출, 리뷰, 댓글, 사진 연결, 친구 관계와 보상 내역을 정리합니다. 삭제한 리뷰의 댓글과 좋아요도 함께 제거합니다. 이미 승인한 메뉴와 식당 정보는 유지합니다. 탈퇴 표식, 심사 이력, 제재나 재방문 심사에 연결된 방문 식별 정보는 남을 수 있습니다. 남은 기록의 보관 근거와 기간을 출시 전 결정해야 합니다.

인증 서비스 계정, 외부 제공자 연결, R2 파일은 별도 정리 대상입니다. 운영자 권한이 필요한 후속 처리는 [운영 확인 목록](rollout.md#탈퇴-처리-점검)을 참고합니다.

## 신고된 공개 사진 비교

음식 사진을 업로드할 때 PNG의 다섯 가지 행 필터를 해제하고 RGB를 불투명 RGBA로 변환한 후 저장합니다. 같은 픽셀의 PNG를 다른 필터나 불투명 알파 채널로 다시 저장해도 동일한 SHA-256 값으로 중복을 검사합니다. 기존 파일의 해시를 소급 변경하지 않습니다.

Worker는 음식 사진에만 보조 비교값을 계산합니다. 화면을 가로 9칸, 세로 8칸으로 나누고 인접 칸의 평균 밝기를 비교한 64비트 값입니다. 가로 36픽셀·세로 32픽셀 미만, 투명 픽셀 포함, 충분한 명암 변화가 없는 사진은 비교에서 제외합니다. 밝기가 8 이상 증가하는 곳과 감소하는 곳이 각각 12곳 이상이어야 합니다. 비교값은 비공개 객체 메타데이터에서 가져오고 리뷰 저장 시 SHA-256 뒤에 추가해 함께 서명합니다. 비교값이 없는 기존 사진도 등록할 수 있습니다.

검토 대기 신고에만 `photoComparison`을 제공합니다. moderator에게 차단되지 않은 같은 작성자의 다른 방문 중 공개·미삭제·미숨김 사진으로 범위를 한정합니다. 본인 리뷰, 처리 완료 건, 감사 전용 계정은 비교에서 제외합니다. 다른 비트가 4개 이하인 가장 가까운 후보 1건을 반환합니다. 이 수치는 초기 시험 기준이며 유사 확률을 의미하지 않습니다. 사진 두 장은 비교 창을 열 때 각각 기존 공개 사진 경로로 다시 권한을 확인합니다. 목록에는 원본 파일 주소와 비교 지문을 넣지 않습니다.

유사 사진은 자동으로 차단하거나 XP를 조정하지 않습니다. 밝기 변화만으로는 비슷한 구도의 다른 음식과 원본의 편집본을 구별할 수 없으며 자르기·회전은 놓칠 수 있습니다. 실제 샘플과 운영 Worker 실행 시간을 검증한 뒤 기준을 조정합니다.

## 정보 기여 XP

`GET /v1/me/progress`의 `contributionXp`는 총 `xp`에 포함된 기여 보상입니다. 지역 순위와 방문 기본 XP 한도에 영향을 주지 않습니다. 미션의 `version`과 `rewardXp`는 완료 시점에 저장된 값이 우선합니다.

| 규칙 v1 | 지급 XP | 한국 시간 하루 한도 |
| --- | ---: | ---: |
| 증거를 제출해 승인된 신규 식당 | 50 | 2 |
| 승인된 식당 정보 수정 | 20 | 2 |
| 승인된 메뉴판 제안 한 건 | 20 | 3 |
| 신규 메뉴 | 10 | 5 |
| 기존 메뉴의 최초 가격 또는 직전 값과 다른 가격 | 10 | 3 |
| 심사 결과와 일치한 다른 회원의 투표 | 5 | 5 |

지급일은 심사일입니다. 작성자는 메뉴판, 신규 메뉴, 가격 순으로 한 항목만 인정하며 상한에 도달해도 다른 항목으로 지급하지 않습니다. 승인·반려와 일치한 표 중 심사자 본인의 표는 제외합니다. 심사 시 회원 기록이 있는 참여자만 대상입니다. 과거 심사 건에 소급 지급하지 않습니다. 운영자 직접 수정에는 기여 XP가 없습니다.

## 네이버 지역 검색

`GET /v1/search/naver?q=검색어`는 사용자가 직접 별도 화면을 열 때만 호출합니다. 검색어 1–120자, 응답은 최대 5건이며 네이버가 반환한 순서를 유지합니다. 앱은 출처와 HTTPS 원본 링크를 표시하고 네이버 지도 웹 검색을 새 창으로 엽니다. 웹의 내장 지도는 별도 공개 키를 적용한 빌드에서만 표시합니다. 등록 양식에 결과를 넘기지 않습니다.

- 기본값은 비활성입니다. 요금·이용 약관·로그 보관 설정을 확인한 뒤에만 Worker의 `NAVER_SEARCH_ENABLED=true`, `NAVER_CLIENT_ID`, `NAVER_CLIENT_SECRET`, 별도 무작위 64자 소문자 16진수 `NAVER_BUDGET_KEY`를 설정합니다. 키는 비밀 변수로 관리합니다.
- 운영자가 `food_diary.naver_budget`에 예산 키 문자열의 UTF-8 SHA-256 바이트와 검토한 일일 한도를 한 행으로 설정해야 합니다. 초기 SQL은 이 테이블을 비워 둡니다. 한도를 변경할 때 현재 사용량은 보존합니다. 한도 0이면 정지합니다.
- DB 행 잠금으로 한국 시간 하루 총 호출을 제한합니다. 실패한 외부 호출도 횟수에 포함합니다. DB 확인 실패 시 외부 요청을 보내지 않습니다. 이 한도는 해당 Worker를 통과하는 요청에만 적용됩니다. 공급자 계정의 다른 호출과 과금 차단 설정은 별도 확인이 필요합니다.
- 한도 초과는 429, 비활성·외부 장애는 503입니다. 검색어·외부 결과·사용자 식별자는 예산 테이블에 남기지 않습니다. 실제 운영 전에 URL 쿼리와 헤더, 요청 본문을 인프라 로그에 남기지 않는지 점검합니다.

### 지도 표시와 운영 설정

1. 키 없이도 회원·비회원의 자체 검색 후 **네이버 지도에서 검색**을 누르면 새 탭에서 해당 검색어를 조회합니다. 네이버 지역 검색 결과 카드, 식당 상세, 방문 상세, 영업 중인 즐겨찾기에서는 상호명만 보냅니다. 주소는 화면에 그대로 표시합니다. 검색 결과가 동일한 식당인지 주소를 대조합니다. 개인 메모와 결제액은 포함하지 않습니다.
2. **네이버 지역 검색에서 따로 보기**는 위 Worker 설정과 일일 한도를 적용한 뒤 사용합니다. [NAVER API Hub](https://console.ncloud.com/naver-api-hub/application)에서 NAVER 검색의 지역 API를 등록합니다. Worker는 [지역 검색](https://api.ncloud-docs.com/docs/naver-api-hub-search-local) `GET https://naverapihub.apigw.ntruss.com/search/v1/local`에만 두 Secret을 각각 `X-NCP-APIGW-API-KEY-ID`와 `X-NCP-APIGW-API-KEY` 헤더로 보냅니다. 기존 개발자센터 키와 혼용하지 않습니다. 예산 키 원문은 Worker 비밀 변수로만 보관합니다. 예산 해시는 원문의 줄바꿈 없이 계산한 SHA-256 64자리 16진수이며 아래 예시에서 일일 한도 0은 중지입니다. 검토 전에는 실행하지 않습니다.

```sql
insert into food_diary.naver_budget(singleton,secret_hash,daily_limit)
values (true, decode('<SHA256_HEX>', 'hex'), 0)
on conflict(singleton) do update
set secret_hash=excluded.secret_hash, daily_limit=excluded.daily_limit;
```

3. [네이버 클라우드 Maps](https://www.ncloud.com/product/applicationService/maps) Web Dynamic Map은 별도 서비스입니다. 요금과 초과 차단, 도메인 등록을 확인한 뒤에만 앱 빌드에 `--dart-define=NAVER_MAP_KEY_ID=<공개 Key ID>`를 사용합니다. 검색 API의 ID·비밀 키나 예산 키를 빌드에 넣지 않습니다. 키가 없으면 지도 SDK를 부르지 않습니다.
4. **결과 지도 보기**에서만 격리된 프레임으로 SDK를 로드합니다. 지역 검색의 mapx(경도)와 mapy(위도)를 각각 10⁷로 나누고, 유효 좌표만 원래 목록 번호로 표시합니다. 실제 서비스의 도메인 인증과 타일 표시, 중복 좌표, 모바일 화면을 별도 점검합니다. 지도 로드 실패 시 목록과 외부 링크를 유지합니다.
5. **내 위치에서 거리 보기**는 허용 시 현재 검색 결과까지의 직선거리를 브라우저에서만 계산합니다. 사용자 좌표는 지도 프레임·Worker로 전달하지 않습니다. 검색 반경이나 결과 순서를 바꾸지 않습니다.

## 비회원 식당 검색

`GET /v1/search?q=검색어`는 인증 헤더가 없으면 [비회원 검색 함수](../db/guest-search.sql)를 사용합니다. 공백뿐인 입력은 거절합니다. 최대 120자, 최대 20건이며 활성 식당의 id, name, address 및 일치한 승인 메뉴 menu와 최근 승인 가격 price만 반환합니다. 로그인하면 기존 회원 함수를 사용합니다. 잘못된 인증 헤더는 401로 거절합니다.

비회원 함수가 설치되지 않아 PostgREST에서 404를 받으면 Worker는 503과 `GUEST_SEARCH_PENDING`을 반환합니다. 이때만 앱이 같은 검색어의 공개 피드 첫 페이지에서 식당 ID 중복을 제거해 보여 줍니다. 닉네임 검색도 포함될 수 있고 전체 식당·가격 검색이 아님을 표시합니다. 기존 통합 SQL 식별자는 별도 함수의 설치 여부를 나타내지 않습니다.

## 2차 방문 관리와 즐겨찾기

모두 회원 전용입니다. [phase2.sql](../db/phase2.sql)을 적용하면 단건 방문 응답에 privateNote와 canMove가 포함됩니다. 지출과 방문 변경은 expenseVersion을 공유합니다. 공개 목록에는 개인 메모를 포함하지 않습니다.

| 요청 | 본문 및 결과 |
| --- | --- |
| PUT /v1/visits/{id} | version, storeId, recordedDate, privateNote(최대 500자). 변경된 내 방문을 반환합니다. |
| DELETE /v1/visits/{id} | version. 연결 이력이 없는 본인 일반 방문 삭제 후 deleted가 true입니다. |
| GET /v1/me/favorites | 현재 회원의 식당 ID 배열 ids. 추가 SQL 적용 전에는 503 SYNC_PENDING입니다. |
| PUT /v1/me/favorites | storeId와 saved 불리언으로 최종 상태를 지정합니다. 반복 요청 가능하며 갱신된 ids를 반환합니다. |

다른 회원의 방문과 없는 방문은 404, 버전 충돌은 409, 변경할 수 없는 식당은 410, 연결된 방문 이동·삭제는 423으로 응답합니다.

### 월별 식비 예산

[예산 SQL](../db/monthly-budget.sql) 적용 후 본인의 `GET /v1/visits?month=YYYY-MM` 응답에 `budget`이 추가됩니다. 초기값은 `{"amount":null,"version":0}`입니다. 필드 자체가 없는 이전 서버에서는 나의 식생활 화면을 닫을 때 사라지는 계산기만 제공합니다.

`PUT /v1/me/budget`은 `{"month":"2026-12","amount":300000,"version":0}`을 받아 갱신된 예산과 버전을 반환합니다. 1900년 1월부터 한국 시간 이번 달까지 허용합니다. 양의 정수 999,999,999원 이하를 받으며 null은 목표 해제입니다. 동일 값 재전송은 성공하고 버전이 다른 변경 요청은 409입니다. 목표를 해제해도 버전을 남겨 오래된 요청의 복원을 방지합니다. 탈퇴 시 모든 달의 행을 제거합니다. 예산은 공개 응답과 클라이언트 영구 저장소에 포함하지 않습니다.

### 개인 즐겨찾기 분류

[맛집 관리 SQL](../db/favorite-details.sql)은 기존 saved_stores를 확장합니다. GET·PUT `/v1/me/favorites`는 기존 ids와 함께 본인 식당 ID별 details를 반환합니다. name, address, active는 식당 정보이며 plan, tags, note, revision은 본인의 저장 정보입니다. 분류·태그·메모가 있는 항목을 기존 별표로 해제하면 409입니다.

`PUT /v1/me/favorite-details`는 storeId, revision, plan(saved·want·again), tags(쉼표 구분 100자), note(500자), remove(불리언)를 받습니다. 삭제 후 재등록하면 새 revision이 부여됩니다. 동일 값 재전송은 성공하고 충돌은 409입니다. 탈퇴 시 기존 saved_stores 삭제 절차가 개인 메모도 제거합니다. 응답을 캐시하거나 메모를 로그에 기록하지 않습니다.

CSV는 브라우저에서 현재 검색된 본인 방문 데이터로 생성합니다. 새 다운로드 API나 외부 전송은 없습니다. UTF-8 BOM, CRLF와 따옴표 이스케이프를 적용하고 수식으로 해석될 수 있는 텍스트 앞에는 작은따옴표를 붙입니다.

## 주변 식당 공개 목록

DEV-073 · 운영 Worker 전용 `GET /v1/search/map-stores`. 비회원은 헤더 없이, 회원은 기존 Bearer 헤더로 요청합니다. 본문·쿼리·사용자 좌표는 받지 않습니다. 예를 들어 `curl https://food-diary-visits.le850828.workers.dev/v1/search/map-stores`로 확인합니다.

```json
{"stores":[{"id":"00000000-0000-4000-8000-000000000001","name":"예시 식당","address":"예시로 1","lat":37.1234,"lon":127.1234}],"truncated":false}
```

200 응답은 [공개 RPC](../db/nearby.sql)가 반환하는 식당 ID 오름차순 최대 1,000곳입니다. 초과 시 `truncated`가 참이며 앱에서 부분 결과임을 표시합니다. 쿼리는 400, 잘못된 인증 헤더는 401, RPC 미설치는 503 `MAP_STORES_PENDING`입니다. 키워드 검색과 별개이며 반경과 거리순은 기기에서 계산합니다.

DEV-074·075는 동일한 공개 목록을 한 번 조회하고 앱에서 방문·즐겨찾기 ID와 대조합니다. 개인 지도 버튼을 누른 경우에만 지도 프레임에 공개 좌표를 페이지당 최대 5개 전달합니다. 식당 ID, 방문 횟수, 검색어, 메모와 기기 좌표는 프레임에 전달하지 않습니다. 선택 메시지는 현재 화면의 해당 격리 프레임에서 온 유효한 번호만 받아 카드를 강조합니다. 식당 상세 조회는 카드 선택 시 기존 API를 사용합니다.
