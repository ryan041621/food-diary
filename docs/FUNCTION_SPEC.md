# 푸드다이어리 기능정의서

[요구사항](requirements.md#mvp-인수-조건) → [기능](FUNCTION_SPEC.md) → [메뉴와 화면 목록](IA.md) → [화면 상세](SCREEN_SPEC.md) → [케이스별 판정](acceptance.md#케이스별-판정)

2026-12-18 · STEP-029 · [정책과 우선순위](requirements.md) · [권한](PERMISSIONS.md) · [인수 근거와 미확인 범위](mvp-audit.md)

F 번호는 사용자가 수행하거나 시스템이 처리하는 업무를 식별합니다. UI·DEV는 변경 작업, QA는 검증 시나리오입니다. 이름이나 진입점이 바뀌어도 기존 기능 번호를 유지합니다. 우선순위는 해당 요구사항과 [현재 작업 순서](../BACKLOG.md)를 따릅니다. 관련 검사 링크는 재현 단서입니다. 실제 통과·배포·사용자 확인은 [검증 기록](acceptance.md)에 따릅니다.

## 한 기능을 따라가는 방법

‘새 식당 등록’에서 상호를 입력했는데 주소가 비었다면 [STORE-01·SEARCH-01](requirements.md#기능과-화면-연결)에서 [F-015 대조와 입력](#f-015)을 찾습니다. [S-013](SCREEN_SPEC.md#s-013)의 적용은 작성 칸만 바꿉니다. [F-016](#f-016)의 등록 버튼을 눌러야 [식당 등록 API](api.md#운영-worker-api-목록)가 [식당 테이블](TABLE_SPEC.md#stores)에 접근합니다. [두 줄 적용 검사](acceptance.md#qa-126-tc03)와 [실기기 취소 확인](acceptance.md#qa-126-tc06)은 별도로 판정합니다.

## 주요 상태 전이

| 대상 | 시작 → 결과 | 조건·담당 | 되돌리기와 이력 |
|---|---|---|---|
| 직접 등록 | 입력 → 식당 선택 → 방문 저장 | 회원이 등록과 저장을 따로 실행 | 입력 취소 시 식당 생성 없음. 저장한 방문 삭제는 F-025 조건 적용 |
| 리뷰 | 비공개 ↔ 공개 → 삭제 표시 | 작성자만 공개 범위 변경·삭제 | 비공개도 삭제 가능. 삭제 후 복구 버튼 없음. 사진 접근 재검사 |
| 식당 | 영업 → 병합·이전·폐업 | 담당자가 대상과 사유 확인 | 기존 방문·리뷰 유지. [변경 근거](data.md#상태와-삭제-기준) 확인 |
| 신청·메뉴 후보 | 대기 → 승인 또는 반려 | 제출자와 다른 담당자 | 결정 후 다른 결과로 덮어쓰지 않음. [권한표](PERMISSIONS.md#운영-기능) |
| 신고·이의 | 신고 → 조치 → 이의 → 수용·기각 | 담당자 처리, 본인 이의, 감사자 조회 | 버전별 근거는 [감사 이력](TABLE_SPEC.md#admin_audit) 확인 |

## 계정과 성장

| 기능 ID | 업무 | 요구사항 | 화면 | 입력·처리·결과 | 예외·제한 | 관련 검사와 케이스 |
|---|---|---|---|---|---|---|
| <a id="f-001"></a>F-001 | 회원 가입 | AUTH-01 | [S-002](SCREEN_SPEC.md#s-002) · [S-053](SCREEN_SPEC.md#s-053) | 만 14세 이상 확인·이용약관·처리방침 동의와 이메일·일치하는 비밀번호 쌍을 Auth에 제출(동의한 문서 시행일 함께 저장) → 로그인 이메일 반환 | 세 항목 중 하나라도 빠지면 전송하지 않음. 요청 결과가 불명확하면 수신함 확인 | [Flutter](../app/test/diary_flow_test.dart)<br>[QA-098-TC01](acceptance.md#qa-098-tc01) |
| <a id="f-002"></a>F-002 | 로그인·세션 종료 | AUTH-01 · PRIV-01 | [S-001](SCREEN_SPEC.md#s-001) · [S-005](SCREEN_SPEC.md#s-005) | 이메일 인증 → 본인 세션. 다시 열면 저장한 갱신 토큰으로 로그인 유지. 로그아웃·탈퇴 시 저장값·서버 세션·다른 탭·초안 정리 | 연결 오류는 저장값을 지우지 않고 재시도, 만료는 로그인 화면. 소셜 제공자 설정 대기. 중복 콜백으로 계정 추가 금지 | [Flutter](../app/test/social_login_test.dart)<br>[QA-098-TC02](acceptance.md#qa-098-tc02)<br>[QA-136](acceptance.md#qa-136) |
| <a id="f-003"></a>F-003 | 프로필 작성·수정 | AUTH-01 | [S-003](SCREEN_SPEC.md#s-003) | 본인 닉네임·선택 항목 → 프로필 저장 후 홈 | 최초 닉네임 누락은 진행 불가. 동의 기록이 없으면 필수 확인 3개를 저장한 뒤 프로필 생성 | [Flutter](../app/test/profile_test.dart)<br>[QA-098-TC03](acceptance.md#qa-098-tc03) |
| <a id="f-004"></a>F-004 | 탈퇴·후속 정리 | PRIV-01 · OPS-01 | [S-004](SCREEN_SPEC.md#s-004) | 재인증·탈퇴 확인 → 계정 차단 후 정리 대상 추적 | 세션 불일치 거절. 외부 인증·파일 파기 별도 확인 | [Flutter](../app/test/withdrawal_test.dart)<br>[QA-108-TC01](acceptance.md#qa-108-tc01) |
| <a id="f-005"></a>F-005 | 홈 이동·뒤로가기 | HOME-01 | [S-005](SCREEN_SPEC.md#s-005) · [S-006](SCREEN_SPEC.md#s-006) · [S-008](SCREEN_SPEC.md#s-008) | 하단 탭·시스템 뒤로가기 → 이전 경로 또는 확인창 | 편집 중단 확인. 앱 전환 복귀만으로 저장 금지 | [Flutter](../app/test/home_review_back_test.dart)<br>[QA-127-TC01](acceptance.md#qa-127-tc01)<br>[QA-127-TC02](acceptance.md#qa-127-tc02)<br>[QA-127-TC03](acceptance.md#qa-127-tc03)<br>[QA-127-TC04](acceptance.md#qa-127-tc04)<br>[QA-127-TC05](acceptance.md#qa-127-tc05) |
| <a id="f-006"></a>F-006 | 성장 카드 조회 | HOME-01 · BADGE-01 · MISSION-01 | [S-005](SCREEN_SPEC.md#s-005) | 내 진행 정보 → 레벨·칭호·배지·미션·오늘 보상 표시 | 새로고침 자체로 보상 중복 금지 | [Flutter](../app/test/growth_card_test.dart)<br>[QA-125-TC06](acceptance.md#qa-125-tc06) |
| <a id="f-007"></a>F-007 | 방문 XP 정산 | XP-01 · GPS-01 | [S-023](SCREEN_SPEC.md#s-023) · [S-005](SCREEN_SPEC.md#s-005) | 방문별 일반 40 또는 인증 총 50 XP. 업그레이드 차액 10 | 하루 5회 초과해도 리뷰 허용. 삭제·재시도 중복 지급 금지 | [Node](../verify/core.test.mjs)<br>[QA-125-TC02](acceptance.md#qa-125-tc02) |
| <a id="f-008"></a>F-008 | 배지·미션 달성 | BADGE-01 · MISSION-01 · XP-01 | [S-005](SCREEN_SPEC.md#s-005) | 검증 활동과 기간별 조건 → 개인 달성·보상 기록 | 같은 조건 중복 지급 금지. 미션 XP는 순위 제외 | [Node](../verify/achievements.test.mjs)<br>[QA-125-TC07](acceptance.md#qa-125-tc07) |
| <a id="f-009"></a>F-009 | 방문 랭킹 | RANK-01 | [S-041](SCREEN_SPEC.md#s-041) · [S-042](SCREEN_SPEC.md#s-042) | 기간·지역 → 검증된 공개 활동만 집계, 동점 공동 순위 | 비공개·개인 성장 전용 XP 제외 | [Flutter](../app/test/rankings_test.dart)<br>[QA-125-TC08](acceptance.md#qa-125-tc08) |

## 식당과 메뉴

| 기능 ID | 업무 | 요구사항 | 화면 | 입력·처리·결과 | 예외·제한 | 관련 검사와 케이스 |
|---|---|---|---|---|---|---|
| <a id="f-010"></a>F-010 | 비회원 탐색 | SEARCH-01 · AUTH-01 | [S-009](SCREEN_SPEC.md#s-009) · [S-001](SCREEN_SPEC.md#s-001) | 검색어 → 자체 식당 검색. GUEST_SEARCH_PENDING일 때만 최신 공개 리뷰 20건에서 중복 제거 | 비공개 리뷰·개인 지출 제외 | [Flutter](../app/test/guest_search_test.dart)<br>[QA-101-TC01](acceptance.md#qa-101-tc01) |
| <a id="f-011"></a>F-011 | 회원 식당 검색·선택 | SEARCH-01 · STORE-01 | [S-006](SCREEN_SPEC.md#s-006) | 상호·주소·메뉴·가격 → 자체 후보, 자동완성·최근 선택 | 늦게 도착한 이전 응답은 선택 불가 | [Flutter](../app/test/visit_improvements_test.dart)<br>[QA-123-TC04](acceptance.md#qa-123-tc04) |
| <a id="f-012"></a>F-012 | 주변 검색 | SEARCH-01 | [S-010](SCREEN_SPEC.md#s-010) | 반경·현재 위치 → 검토된 영업 식당 거리 비교 | 위치 거절 시 일반 검색 허용 | [Flutter](../app/test/nearby_test.dart)<br>[QA-114-TC01](acceptance.md#qa-114-tc01)<br>[QA-107-TC01](acceptance.md#qa-107-tc01) |
| <a id="f-013"></a>F-013 | 네이버 검색·지도 전환 | SEARCH-01 | [S-011](SCREEN_SPEC.md#s-011) | GET /v1/search/naver → 출처·원본 순서 유지. 기기에서 거리 계산 | 한도·장애 시 자체 목록 유지. 검색값 자동 저장 보류 | [Flutter](../app/test/naver_search_test.dart)<br>[QA-113-TC01](acceptance.md#qa-113-tc01)<br>[QA-113-TC02](acceptance.md#qa-113-tc02) |
| <a id="f-014"></a>F-014 | 식당 상세·외부 이동 | SEARCH-01 · STORE-01 | [S-014](SCREEN_SPEC.md#s-014) · [S-011](SCREEN_SPEC.md#s-011) | 상세 조회, 주소 복사. 외부 상호 검색과 검토 좌표 길찾기 구분 | 개인 방문·지출은 본인만. 좌표 없으면 상호 검색 | [Flutter](../app/test/public_store_test.dart)<br>[QA-101-TC02](acceptance.md#qa-101-tc02)<br>[QA-123-TC01](acceptance.md#qa-123-tc01) |
| <a id="f-015"></a>F-015 | 등록 대조·두 줄 입력 | STORE-01 · SEARCH-01 | [S-011](SCREEN_SPEC.md#s-011) · [S-012](SCREEN_SPEC.md#s-012) · [S-013](SCREEN_SPEC.md#s-013) · [S-016](SCREEN_SPEC.md#s-016) | 선택 카드와 독립 입력 대조 → 두 칸 적용. 요청 0건 | 빈 줄 제외 두 줄 필수. 카드 변경 시 작성값 유지 | [Flutter](../app/test/diary_flow_test.dart)<br>[QA-126-TC01](acceptance.md#qa-126-tc01)<br>[QA-126-TC02](acceptance.md#qa-126-tc02)<br>[QA-126-TC03](acceptance.md#qa-126-tc03)<br>[QA-126-TC07](acceptance.md#qa-126-tc07)<br>[QA-126-TC08](acceptance.md#qa-126-tc08)<br>[QA-126-TC09](acceptance.md#qa-126-tc09)<br>[QA-126-TC05](acceptance.md#qa-126-tc05) |
| <a id="f-016"></a>F-016 | 식당 직접 등록 | STORE-01 | [S-012](SCREEN_SPEC.md#s-012) · [S-006](SCREEN_SPEC.md#s-006) | POST /v1/stores → 같은 정규화 이름·주소 재사용 또는 새 식당 선택. 공공데이터로 채우면 그 좌표로 바로 등록(핀 확인 없음, UI-072). 좌표가 없을 때만 지도에서 핀. 좌표는 위치 후보로만 저장(DEV-095). 위치가 다르면 ‘위치가 달라요’ 알림만 남기고 등록은 계속(DEV-102). 위치 권한이 있으면 공공데이터를 약 1km로 뭉갠 위치 근처에서 가까운 순으로 찾음(UI-073) | 공백·폐업 거절. 방문은 별도 저장. 후보 좌표는 국내 범위만, 위치 인증·주변 검색에는 운영자 확정 전까지 미사용 | [Flutter](../app/test/diary_flow_test.dart)<br>[공공데이터·지도](../app/test/public_registration_test.dart)<br>[QA-126-TC04](acceptance.md#qa-126-tc04)<br>[QA-126-TC06](acceptance.md#qa-126-tc06)<br>[QA-131](acceptance.md#qa-131)<br>[QA-139](acceptance.md#qa-139)<br>[QA-140](acceptance.md#qa-140) |
| <a id="f-017"></a>F-017 | 식당 신청·정정 | STORE-01 | [S-016](SCREEN_SPEC.md#s-016) | 직접 확인한 정보·증거 → 신청 이력. 기존 식당 정정은 대상 지정. 새 신청은 공공데이터 일반음식점 검색으로 상호·주소·좌표를 채운 뒤 수정(DEV-094) | 시범 모드 증거 접수 비활성. 공공데이터 좌표를 채우면 지도에서 핀을 놓아야 신청 | [Flutter](../app/test/store_requests_test.dart)<br>[공공데이터](../app/test/public_restaurant_search_test.dart)<br>[QA-125-TC09](acceptance.md#qa-125-tc09)<br>[QA-130](acceptance.md#qa-130) |
| <a id="f-018"></a>F-018 | 지도 핀 선택 | STORE-01 · GPS-01 | [S-017](SCREEN_SPEC.md#s-017) | 주소 대조·직접 핀 → 양식 좌표만 갱신 | 참고점 자동 확정 금지. 후보 재검색은 이전 핀 해제 | [Flutter](../app/test/store_map_picker_test.dart)<br>[QA-120-TC01](acceptance.md#qa-120-tc01) |
| <a id="f-019"></a>F-019 | 메뉴·가격 조회 및 제안 | MENU-01 | [S-015](SCREEN_SPEC.md#s-015) | 식당 메뉴와 승인 가격 이력 조회. 이름·가격·메뉴판 → 후보. 메뉴판 글자 인식(DEV-093, 안드로이드 앱은 DEV-100)은 기기 안에서 메뉴·가격 목록을 만들고 사용자가 고른 줄만 입력칸에 채움 | 인식 결과만으로 제안·확정하지 않음. 승인 전 확정 가격에 미반영 | [Flutter](../app/test/store_menus_test.dart)<br>[글자 인식](../app/test/menu_ocr_test.dart)<br>[QA-125-TC10](acceptance.md#qa-125-tc10)<br>[QA-129](acceptance.md#qa-129) |
| <a id="f-020"></a>F-020 | 메뉴 검증 투표 | MENU-01 | [S-015](SCREEN_SPEC.md#s-015) | 타인 제안 버전과 의견 → 검증 내역 | 본인 및 같은 버전 중복 투표 차단 | [Node](../verify/menu-boards.test.mjs)<br>[QA-125-TC11](acceptance.md#qa-125-tc11) |

## 방문과 사진 리뷰

| 기능 ID | 업무 | 요구사항 | 화면 | 입력·처리·결과 | 예외·제한 | 관련 검사와 케이스 |
|---|---|---|---|---|---|---|
| <a id="f-021"></a>F-021 | 방문 준비·임시 복구 | HOME-01 · DIARY-01 | [S-006](SCREEN_SPEC.md#s-006) · [S-014](SCREEN_SPEC.md#s-014) · [S-029](SCREEN_SPEC.md#s-029) · [S-030](SCREEN_SPEC.md#s-030) | 식당·날짜·결제액 → 홈 초안. 동일 탭·본인·24시간 내 복원 | 교체 전 확인. 로그아웃·저장 완료·만료 후 복원 금지 | [Flutter](../app/test/visit_improvements_test.dart)<br>[QA-123-TC05](acceptance.md#qa-123-tc05)<br>[QA-123-TC02](acceptance.md#qa-123-tc02)<br>[QA-124-TC02](acceptance.md#qa-124-tc02) |
| <a id="f-022"></a>F-022 | 방문 저장·연속 기록 | DIARY-01 | [S-006](SCREEN_SPEC.md#s-006) · [S-007](SCREEN_SPEC.md#s-007) · [S-036](SCREEN_SPEC.md#s-036) | POST /v1/visits → 방문 ID. 같은 방문 복수 메뉴도 지출 한 번 | 같은 요청 재전송 중복 금지. 다음 방문은 금액 초기화 | [Flutter](../app/test/hosted_visits_test.dart)<br>[QA-099-TC01](acceptance.md#qa-099-tc01) |
| <a id="f-023"></a>F-023 | 달력·검색·CSV | DIARY-01 · PRIV-01 | [S-018](SCREEN_SPEC.md#s-018) · [S-019](SCREEN_SPEC.md#s-019) | 본인 월 기록 → 날짜·금액·검색어로 필터 후 일치 행 내보내기 | 금액 조건 적용 시 미입력 제외, 0원 포함 여부는 범위에 따름 | [Flutter](../app/test/visit_calendar_test.dart)<br>[QA-086-TC01](acceptance.md#qa-086-tc01) |
| <a id="f-024"></a>F-024 | 방문 정보 변경 | DIARY-01 | [S-022](SCREEN_SPEC.md#s-022) | 대상 버전·식당·일자·메모 → PUT /v1/visits/{visitId} | 잠금·충돌이면 재조회 | [Flutter](../app/test/phase2_test.dart)<br>[QA-125-TC12](acceptance.md#qa-125-tc12) |
| <a id="f-025"></a>F-025 | 방문 삭제 | DIARY-01 | [S-022](SCREEN_SPEC.md#s-022) | 연결 이력 없는 일반 방문만 확인 후 삭제 | 타인 또는 연결 기록이 있으면 거절 | [Node](../verify/phase2.test.mjs)<br>[QA-125-TC13](acceptance.md#qa-125-tc13) |
| <a id="f-026"></a>F-026 | 지출 변경 | DIARY-01 · PRIV-01 | [S-021](SCREEN_SPEC.md#s-021) | 버전과 금액 → PATCH /v1/visits/{visitId}. 미입력과 0원 분리 | 미저장 변경 시 계속 작성은 입력 유지, 취소는 저장 요청 없이 기존 값 유지. 오래된 버전 덮어쓰기 금지 | [Flutter](../app/test/expense_editor_test.dart)<br>[QA-105-TC02](acceptance.md#qa-105-tc02)<br>[QA-125-TC05](acceptance.md#qa-125-tc05)<br>[QA-125-TC25](acceptance.md#qa-125-tc25)<br>[QA-125-TC26](acceptance.md#qa-125-tc26) |
| <a id="f-027"></a>F-027 | 영수증 관리 | DIARY-01 · PRIV-01 | [S-021](SCREEN_SPEC.md#s-021) | 비공개 업로드 후 내 방문에 연결·교체·제거 | 타인·연결 해제 사진 접근 불가 | [Node](../verify/receipts.test.mjs)<br>[QA-125-TC14](acceptance.md#qa-125-tc14) |
| <a id="f-028"></a>F-028 | 리뷰 작성 | REV-01 · PRIV-01 · ABUSE-01 | [S-023](SCREEN_SPEC.md#s-023) | 내 방문·메뉴·사진 한 장·정수 별점 → 비공개 저장 | 동일 사진 재사용·다른 매장 메뉴 거절. 태그 목록이 없어도 저장 가능 | [Flutter](../app/test/visit_reviews_test.dart)<br>[QA-125-TC01](acceptance.md#qa-125-tc01)<br>[QA-124-TC03](acceptance.md#qa-124-tc03) |
| <a id="f-029"></a>F-029 | 방문 인증 | GPS-01 | [S-023](SCREEN_SPEC.md#s-023) | 촬영 동의·증거 → 거리·오차·시각 검사 후 인증 상태 | 동의 거절은 일반 기록. 응답 유실은 인증만 재시도 | [Node](../verify/verification.test.mjs)<br>[QA-100-TC01](acceptance.md#qa-100-tc01) |
| <a id="f-030"></a>F-030 | 리뷰 편집 | REV-01 | [S-023](SCREEN_SPEC.md#s-023) · [S-024](SCREEN_SPEC.md#s-024) | 기존 별점·본문·선택 태그 변경 → 다시 조회 | 취소 시 기존 값. 운영 태그 편집은 실기기 확인 대기 | [Flutter](../app/test/visit_reviews_test.dart)<br>[QA-125-TC15](acceptance.md#qa-125-tc15)<br>[QA-125-TC04](acceptance.md#qa-125-tc04) |
| <a id="f-031"></a>F-031 | 공개 전환·철회 | REV-01 · SOCIAL-01 · PRIV-01 | [S-023](SCREEN_SPEC.md#s-023) · [S-037](SCREEN_SPEC.md#s-037) | 공개 시 확인. 비공개 전환 시 피드와 직접 사진 접근 차단 | 차단·숨김·작성자 권한 재검사 | [Node](../verify/photo-access.test.mjs)<br>[QA-125-TC03](acceptance.md#qa-125-tc03) |
| <a id="f-032"></a>F-032 | 리뷰 삭제 | REV-01 | [S-023](SCREEN_SPEC.md#s-023) | 본인 확인 → 삭제 표시 후 목록·공개 조회 제외 | 재등록으로 기본 XP 재지급 금지 | [Node](../verify/core.test.mjs)<br>[QA-125-TC16](acceptance.md#qa-125-tc16) |
| <a id="f-033"></a>F-033 | 사진첩 | DIARY-01 | [S-018](SCREEN_SPEC.md#s-018) · [S-020](SCREEN_SPEC.md#s-020) | 월별 내 사진 → 식당·메뉴 필터와 넘겨보기 | 다른 계정 사진 제외 | [Flutter](../app/test/meal_album_test.dart)<br>[QA-095-TC01](acceptance.md#qa-095-tc01) |

## 개인 기록과 분석

| 기능 ID | 업무 | 요구사항 | 화면 | 입력·처리·결과 | 예외·제한 | 관련 검사와 케이스 |
|---|---|---|---|---|---|---|
| <a id="f-034"></a>F-034 | 즐겨찾기 편집·해제 | DIARY-01 | [S-014](SCREEN_SPEC.md#s-014) · [S-025](SCREEN_SPEC.md#s-025) · [S-026](SCREEN_SPEC.md#s-026) | 식당별 별·계획·태그·개인 메모 → 본인 목록 갱신 | 해제해도 기존 방문 보존 | [Flutter](../app/test/diary_hub_test.dart)<br>[QA-125-TC17](acceptance.md#qa-125-tc17) |
| <a id="f-035"></a>F-035 | 개인 지도 | DIARY-01 · SEARCH-01 | [S-025](SCREEN_SPEC.md#s-025) · [S-027](SCREEN_SPEC.md#s-027) · [S-029](SCREEN_SPEC.md#s-029) · [S-030](SCREEN_SPEC.md#s-030) | 즐겨찾기 또는 방문 식당 → 위치 확인 수·핀·식당 정보 | 위치 없는 식당은 목록 유지 | [Flutter](../app/test/personal_map_test.dart)<br>[QA-117-TC02](acceptance.md#qa-117-tc02)<br>[QA-117-TC01](acceptance.md#qa-117-tc01) |
| <a id="f-036"></a>F-036 | 월별 통계·식당별 이력 | DIARY-01 | [S-027](SCREEN_SPEC.md#s-027) · [S-029](SCREEN_SPEC.md#s-029) · [S-014](SCREEN_SPEC.md#s-014) | 본인 방문·리뷰 → 월 지출, 식당 횟수, 메뉴와 사진 | 부분 조회 재시도 때 월 중복 제외 | [Flutter](../app/test/restaurant_history_test.dart)<br>[QA-124-TC04](acceptance.md#qa-124-tc04)<br>[QA-124-TC01](acceptance.md#qa-124-tc01) |
| <a id="f-037"></a>F-037 | 월 예산 설정·해제 | DIARY-01 | [S-027](SCREEN_SPEC.md#s-027) · [S-028](SCREEN_SPEC.md#s-028) | 대상 월·목표액 → 사용률·잔액 | 목표 없음과 저장 실패 구분 | [Flutter](../app/test/monthly_budget_test.dart)<br>[QA-080-TC01](acceptance.md#qa-080-tc01) |
| <a id="f-038"></a>F-038 | 내 활동·기본 분석 | DIARY-01 | [S-031](SCREEN_SPEC.md#s-031) · [S-032](SCREEN_SPEC.md#s-032) · [S-033](SCREEN_SPEC.md#s-033) | 기간과 분석 → 집계와 근거 방문. 분석 종류는 RPT 목록 참조 | 일부 월 실패 시 누락 안내 | [Flutter](../app/test/activity_page_test.dart)<br>[QA-089-TC01](acceptance.md#qa-089-tc01) |
| <a id="f-039"></a>F-039 | 맞춤 비교·계산 | DIARY-01 | [S-034](SCREEN_SPEC.md#s-034) · [S-035](SCREEN_SPEC.md#s-035) · [S-036](SCREEN_SPEC.md#s-036) | 기준·지표 또는 도구별 금액 → 비교표 또는 계산값 | 계산만으로 방문 요금 변경 금지 | [Flutter](../app/test/comparison_test.dart)<br>[QA-096-TC01](acceptance.md#qa-096-tc01) |

## 공개 활동과 운영

| 기능 ID | 업무 | 요구사항 | 화면 | 입력·처리·결과 | 예외·제한 | 관련 검사와 케이스 |
|---|---|---|---|---|---|---|
| <a id="f-040"></a>F-040 | 지역 피드 | SOCIAL-01 · SEARCH-01 | [S-037](SCREEN_SPEC.md#s-037) · [S-042](SCREEN_SPEC.md#s-042) | 지역·검색어 → 공개 리뷰와 작성자 | 삭제·숨김·차단 관계 제외 | [Node](../verify/supabase-visits.test.mjs)<br>[QA-125-TC18](acceptance.md#qa-125-tc18) |
| <a id="f-041"></a>F-041 | 팔로우·좋아요 | SOCIAL-01 | [S-037](SCREEN_SPEC.md#s-037) | 회원·리뷰별 설정 또는 해제 → 내 반응 갱신 | 차단 대상 거절, XP 지급 없음 | [Node](../verify/supabase-visits.test.mjs)<br>[QA-125-TC19](acceptance.md#qa-125-tc19) |
| <a id="f-042"></a>F-042 | 댓글 등록·삭제 | SOCIAL-01 | [S-039](SCREEN_SPEC.md#s-039) | 공개 리뷰 댓글 조회, 본인 글 작성·삭제 | 공백·타인 삭제 거절 | [Node](../verify/supabase-visits.test.mjs)<br>[QA-125-TC20](acceptance.md#qa-125-tc20) |
| <a id="f-043"></a>F-043 | 차단·해제 | SOCIAL-01 · PRIV-01 | [S-037](SCREEN_SPEC.md#s-037) · [S-038](SCREEN_SPEC.md#s-038) | 회원 선택 후 확인 → 차단 목록 및 노출 재계산 | 취소 시 상태 유지 | [Flutter](../app/test/public_feed_test.dart)<br>[QA-125-TC21](acceptance.md#qa-125-tc21) |
| <a id="f-044"></a>F-044 | 신고 접수 | SOCIAL-01 · ABUSE-01 | [S-040](SCREEN_SPEC.md#s-040) | 대상·사유 → 신고 접수 | 대상 권한 확인. 신고 원문 공개 금지 | [Node](../verify/hosted-worker.test.mjs)<br>[QA-125-TC22](acceptance.md#qa-125-tc22) |
| <a id="f-045"></a>F-045 | 신고 처리·감사 | ADMIN-01 · ABUSE-01 | [S-044](SCREEN_SPEC.md#s-044) · [S-045](SCREEN_SPEC.md#s-045) · [S-047](SCREEN_SPEC.md#s-047) | 신고 버전·조치·근거 → 처리 및 감사 기록. 유사도는 참고 | 감사자 쓰기 금지. 권한 회수 시 이전 자료 제거 | [Flutter](../app/test/report_queue_test.dart)<br>[QA-105-TC01](acceptance.md#qa-105-tc01)<br>[QA-105-TC06](acceptance.md#qa-105-tc06)<br>[QA-105-TC07](acceptance.md#qa-105-tc07)<br>[QA-105-TC08](acceptance.md#qa-105-tc08) |
| <a id="f-046"></a>F-046 | 이의 신청·심사 | ADMIN-01 · ABUSE-01 | [S-043](SCREEN_SPEC.md#s-043) · [S-046](SCREEN_SPEC.md#s-046) · [S-047](SCREEN_SPEC.md#s-047) | 본인 사유 → 대기 → 담당자 수용·기각과 결과 조회 | 타인 신청·중복 결정 차단 | [Flutter](../app/test/report_queue_test.dart)<br>[QA-105-TC03](acceptance.md#qa-105-tc03) |
| <a id="f-047"></a>F-047 | 식당 상태 변경 | STORE-01 · ADMIN-01 | [S-048](SCREEN_SPEC.md#s-048) | 대상·근거 → 병합·이전·폐업 이력, 기존 리뷰 보존 | 감사자 조회 전용. 자기 병합 금지 | [Node](../verify/store-history.test.mjs)<br>[QA-125-TC23](acceptance.md#qa-125-tc23) |
| <a id="f-048"></a>F-048 | 위치 검토 확정 | STORE-01 · ADMIN-01 · GPS-01 | [S-049](SCREEN_SPEC.md#s-049) · [S-054](SCREEN_SPEC.md#s-054) · [S-017](SCREEN_SPEC.md#s-017) | 지역·좌표·근거와 버전 확인 → 이후 위치 인증에 사용. 회원의 ‘위치가 달라요’ 알림은 위치 알림 목록과 관리 대기 건수에 표시, 위치를 저장하면 빠짐(DEV-102) | 확인 전 미저장. 버전 충돌 시 재조회 | [Flutter](../app/test/location_review_test.dart)<br>[QA-123-TC06](acceptance.md#qa-123-tc06)<br>[QA-123-TC03](acceptance.md#qa-123-tc03) |
| <a id="f-049"></a>F-049 | 식당 신청 심사 | STORE-01 · ADMIN-01 | [S-050](SCREEN_SPEC.md#s-050) | 미결 건과 사유 → 승인·반려 및 이력 | 자기 심사 금지. 시범 환경 경로 제한 | [Node](../verify/store-submissions.test.mjs)<br>[QA-105-TC04](acceptance.md#qa-105-tc04) |
| <a id="f-050"></a>F-050 | 메뉴 심사 | MENU-01 · ADMIN-01 | [S-051](SCREEN_SPEC.md#s-051) | 타인 후보의 승인·반려 → 승인 시 가격 이력 추가 | 본인 승인·다른 결정으로 재처리 금지 | [Node](../verify/menu-boards.test.mjs)<br>[QA-105-TC05](acceptance.md#qa-105-tc05) |
| <a id="f-051"></a>F-051 | 재방문 심사 | GPS-01 · ADMIN-01 | [S-052](SCREEN_SPEC.md#s-052) | 독립 방문 근거와 사유 → 재방문 인정 또는 일반 유지 | 담당자 외 처리 금지 | [Node](../verify/verification.test.mjs)<br>[QA-125-TC24](acceptance.md#qa-125-tc24) |
| <a id="f-052"></a>F-052 | 백업 복원·재처리 | OPS-01 · PRIV-01 | 서버 | 격리 백업·사진 목록 → 누락·손상·탈퇴 제외 내역 확인 | 운영 DB 논리 백업·격리 복원 실측 완료. 정기 실행·보관 장소 결정 대기, 로그인 계정(auth) 제외 | [Node](../verify/photo-recovery.test.mjs)<br>[DB 백업](../verify/db-backup.test.mjs)<br>[QA-104-TC01](acceptance.md#qa-104-tc01)<br>[QA-104-TC02](acceptance.md#qa-104-tc02)<br>[QA-104-TC03](acceptance.md#qa-104-tc03)<br>[QA-104-TC04](acceptance.md#qa-104-tc04) |
