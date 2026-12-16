# 기술 검증과 개발 착수

[작업 번호](numbering.md) · [현재 우선순위](../BACKLOG.md) · [MVP 구현 대조표](mvp-audit.md) · [주요 결정](../DECISIONS.md) · 아래 구현 백로그의 1–4는 실행 순서입니다. 작업을 지정할 때는 분류별 ID를 씁니다.

기존 Flutter, Next.js, Cloudflare Workers, PostgreSQL/Supabase, R2, 네이버 지도, 메뉴판 인식, FCM, GitHub, Sentry 구성을 기준으로 합니다.

| 의존성 | 현재 확인 결과 | 통과 기준 |
|---|---|---|
| NAVER Cloud Maps | 지도 표시용 Maps와 NAVER Developers 지역 검색 API는 별도 등록·키. Android SDK의 NCP Key ID 설정과 Flutter 플러그인 후보 확인. 계정 조건과 초과 사용량에 따라 과금될 수 있음. [Android SDK](https://navermaps.github.io/android-map-sdk/reference/com/naver/maps/map/NaverMapSdk.html) · [Flutter 플러그인](https://pub.dev/packages/flutter_naver_map) · [Maps 요금](https://www.ncloud.com/charge/price/ko) | 기기에서 지도 로딩, 인증 설정과 표시 조건 확인, 사용량 상한·알림과 초과 차단 확인. |
| 네이버 지역 검색 | 공식 명세는 한 호출에 최대 5개. 검색 결과 독립 노출과 출처·원본 링크 표기 요구. 자체 DB에는 독립 수집 정보만 적재. [지역 검색 명세](https://developers.naver.com/docs/serviceapi/search/local/local.md) · [이용약관](https://developers.naver.com/products/terms/) · [FAQ](https://developers.naver.com/products/intro/faq/faq.md) | 독산동 등 실제 검색 품질, 원본 링크 유효성, 출처 UI와 순서, 호출 상한·실패 시 자체 목록 검증. |
| Supabase OAuth | 카카오·구글·애플 기본 지원을 확인. 네이버는 Custom OAuth 후보이며, 네이버 프로필의 중첩 `response.id`가 가입 식별에 정상 매핑되는지 실제 검증 필요. [Supabase Auth](https://supabase.com/docs/guides/auth) · [Custom OAuth](https://supabase.com/docs/guides/auth/custom-oauth-providers) · [네이버 프로필 API](https://developers.naver.com/docs/login/profile/profile.md) | Flutter 복귀, 콜백 재시도, 탈퇴 후 연동 해제, 네이버 재로그인의 같은 사용자 확인 및 이메일 미제공 검증. |
| Workers·PostgreSQL | 로컬 PostgreSQL 엔진으로 핵심 SQL을 확인. 실제 Workers·Supabase 연결은 별도. | 트랜잭션 경계, 사용자 역할, 타인 데이터 거절, 여러 실제 연결의 동시 쓰기, DB 연결 풀 검증. |
| Cloudflare R2 | 공식 문서에서 짧은 만료의 서명 업로드 지원 확인. 형식·크기·소유권 확인은 서버에서 수행. [R2 서명 URL](https://developers.cloudflare.com/r2/api/s3/presigned-urls/) | 파일 교체·재시도·만료·정리, 서명에 사용한 경로 변경 차단, 비공개 영수증과 EXIF 제거 검증. |
| GPS·메뉴판 AI | 실내 GPS 오차와 OCR 품질을 계정 없이 재현할 수 있도록 수동 입력·검토 흐름을 설계. OCR 공급사는 선정 전. | 실내·지하·경계·권한 거부와 여러 장 메뉴판·가격 오류를 실제 기기와 샘플로 검증. OCR 공급사는 정확도, 개인정보·보존 조건, 건당 비용을 비교. |
| FCM·Sentry·운영 | 기존 후보 유지. 적용은 기능 경로 확보 뒤 진행. | 알림 동의·토큰 만료, 로그의 개인정보 제거, 백업 복구와 사용자 탈퇴 데이터 삭제 검증. |

## 구현 백로그

| 순서 | 구현 단위 | 완료 조건 |
|---|---|---|
| 1 | Flutter/Workers 로컬 프로젝트, 가입 모의 어댑터, PostgreSQL 마이그레이션, 업로드·방문·리뷰·XP·다이어리 | 홈에서 다이어리까지 실제 코드로 연결. 계약·데이터·개인정보 인수 조건 통과. |
| 2 | 네이버 지도·지역 검색, 소셜 로그인, R2, GPS 승인, 음식점·메뉴 등록, OCR | 계정 연결 후 실제 기기로 성공과 실패 경로 검증. |
| 3 | 지역 랭킹, 미션·배지·칭호, 지출, 피드, 관리자 | 공개 범위 변경·회수·신고·재집계와 작성자/타인/관리자 검증. |
| 4 | 출시 준비 | 폐쇄 테스트, 권한·정책 확인, 장애·복구 실습, 비용 및 스토어 승인. |

기존 PM 일정 4–6개월 이상은 1–2명 기준 초안입니다. 첫 실제 기능 연결에 걸린 시간을 확인한 뒤 일정과 인력을 다시 산정합니다. 기존 비용 시뮬레이션은 가정으로만 유지합니다.

유료 플랜·초과 과금 가능 서비스 활성화, 계정에 청구 수단 등록, 유료 AI 테스트, 신규 외부 서비스 공개, 확정 정책 변경 전에 사용자에게 비용과 영향을 제시해 확인합니다. 기존 푸드다이어리 운영 사이트에 대한 일반 개발 변경은 [배포 규칙](../AGENTS.md#12-cloudflare-배포와-롤백)에 따라 검증 후 반영합니다. 위 표는 초기 기술 검토 기록이며 최신 운영 상태는 [진행 현황](../PROGRESS.md)을 따릅니다.
