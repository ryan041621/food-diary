# 상세 요구사항

[작업 번호 안내](numbering.md) · 과거 STEP 001–019는 STEP-001–019로 표기합니다. 아래 정책 및 요구사항 ID는 기존 표기를 유지합니다.

기준일 2026-12-11. 기존 STEP 001–019의 마지막 결정을 적용합니다. MVP 범위는 유지하며, 구현 의존성에 따라 작업 순서를 나눕니다.

**앱 표시명: 푸드다이어리(Food Diary)** — 2026-12-17 사용자 최신 결정으로 기존 이름과 서비스 원안을 유지한다. 별도 게임 앱 먹깨비는 현재 MVP 요구사항 범위 밖이다. [결정 이력](../DECISIONS.md) 및 [서비스 기획 방향](PRODUCT_VISION.md) 참조. 앱 코드·배포 변경 없음.

## 정책

| ID | 정책 | 근거 |
|---|---|---|
| REV-P01 / DEC-015 | 1–5 정수 별점. 음식점과 메뉴 평균은 각각 소수 첫째 자리. 평가 태그·본문 선택. 별점에 따른 XP 차등 없음. | 사용자 최종 결정 |
| REV-P02–06 | 리뷰에 대표 메뉴 1개와 음식 사진 정확히 1장. 메뉴판 사진 선택·복수, 영수증 선택·비공개. 방문 인증은 음식 사진과 GPS. | 기존 확정 |
| REV-P07 / P10 | 기존 메뉴 선택 또는 메뉴판 AI 인식 후 직접 편집. AI 결과를 사용자 확인과 교차 검증에 사용. | 기존 확정 |
| STORE-007 / 008 / 021 | 네이버 지도, 자체 DB 우선, 외부 검색으로 보완. 음식점 자체 데이터는 GPS·사진·집단 검증. | 기존 확정 |
| GAME-001 / 002 / 008 | 게임·랭킹형 홈. XP, 고난도 레벨, 전문 칭호·배지 중심. 포인트와 금전 보상은 보류. | 기존 확정 |
| ABUSE-003 / 004 / 014 / 020 | 정상 리뷰 수에 일일 상한 없음. 실제 방문당 기본 XP 한 번, 한국 시간 하루 최대 5회. 단계별 누적 제재. | 기존 확정 |
| DEC-010 / 019–024 | 좋아요·댓글 XP 없음. 자체 DB 우선, 메뉴·가격 검색, 음식점·메뉴 평점 분리, 관리자 감사 이력. 핵심 지표는 주간 유효 음식 기록 사용자 수. | 기존 PM 결정 |

기존 PM 기준을 초기 구현값으로 적용합니다. 일반 방문 40 XP, GPS 검증 방문 총 50 XP, 인증 업그레이드는 차액 10 XP입니다. 임시 GPS 기준은 거리 100m 이내, 수평 정확도 50m 이내, 앱 내 촬영 위치와 서버가 확인할 수 있는 시각, 인증 제출 24시간 이내입니다. 같은 가게 재방문은 120분을 검토 신호로 삼고 새로운 사진과 방문 증거를 확인합니다. 정확한 수준과 보존 기간은 기기 테스트와 출시 전 검토로 확정합니다. 방문일이 검증되면 해당일의 XP 상한을 사용합니다. 일반 기록의 보상 기준일은 서버 접수일로 고정하고, 사용자가 선택한 다이어리 날짜를 별도로 표시합니다.

## MVP 인수 조건

| ID | 기능 | 인수 조건 |
|---|---|---|
| AUTH-01 | 로그인·프로필 | 카카오·네이버·구글 로그인, iOS 출시 시 애플. 취소·콜백 재시도 시 계정 중복 생성 방지. 첫 로그인에 닉네임 필수. 관심 음식·주요 활동 지역 선택. 비회원은 음식점과 공개 리뷰 조회 가능. 가입 전에 만 14세 이상 확인과 이용약관·개인정보 처리방침 동의 필수(미리 체크하지 않음), 두 문서는 비회원도 열람 가능(DEV-096). 동의 기록이 없는 소셜 첫 로그인은 프로필 작성 화면에서 같은 확인을 받음(DEV-098). 로그인은 새로고침하거나 앱을 다시 켜도 로그아웃할 때까지 유지하고, 로그인 화면에서 끌 수 있음(DEV-101). |
| HOME-01 | 게임형 홈 | 레벨·다음 레벨까지 XP, 대표 칭호/배지, 오늘 방문 XP 인정 횟수, 지역 순위 및 미션 표시. 권한과 위치 없이도 작성 버튼 접근. |
| REV-01 | 음식 기록 | 사진 0장·2장, 별점 0·6·소수, 타인 업로드, 다른 음식점 메뉴를 거절. 음식점·대표 메뉴·별점·사진 충족 시 일반 리뷰 등록. 공개 범위 편집과 삭제 지원. |
| STORE-01 / SEARCH-01 | 탐색·음식점 | 자체 음식점·메뉴·가격·공개 리뷰어 검색, 분리 표시된 네이버 지역 검색, 네이버 지도. 목록으로 전환 가능. 음식점 상세는 별도 메뉴 평균과 가격, 최신 유효 정보 표시. 신규 기록은 독립 입력과 증거, 검토 이력으로 등록. 신청 양식은 저장이 허용된 공공데이터(행정안전부 일반음식점)로 상호·주소·좌표를 미리 채울 수 있고, 채운 좌표는 지도에서 확인 후 신청(DEV-094). 바로 등록(사진 시범)도 같은 찾기로 이름·주소를 채우고 지도에서 확인한 좌표를 위치 후보로 저장하며, 운영자가 위치 검토에서 확정해야 위치 인증에 쓰임(DEV-095). 공공데이터 좌표가 있으면 핀 확인 없이 등록하고, 틀리면 회원은 ‘위치가 달라요’만 눌러 알리며 운영자가 검토해 고침(UI-072·DEV-102). 앱에 없는 식당을 검색하면 위치 권한이 있을 때 공공데이터에서 가까운 순으로 먼저 보여 줌(UI-073, 네이버 지역 검색은 위치를 받지 않음). 네이버·카카오·Google 결과는 채우지 않음. 중복 병합·이전·폐업 처리 시 기존 리뷰 유지. |
| MENU-01 | 메뉴·가격 기여 | 메뉴판 여러 장 입력 가능. AI 실패 시 수동 입력 가능. 편집 결과는 후보이며 승인 시 가격 이력 추가. 같은 버전의 검증에 본인 투표·중복 투표 제한. 승인 전 메뉴는 이름을 직접 적은 **비공개 리뷰**로만 남길 수 있고, 같은 이름의 메뉴가 승인되면 연결([UI-060](../DECISIONS.md)). |
| GPS-01 | 방문 인증 | 촬영 시 선택 동의, 위치 권한 거부·기한 초과·오차 초과 시 일반 기록 가능. 방문 일치 시 메뉴 리뷰 추가. 동일 장소의 독립된 재방문은 증거 확인 후 인정. |
| XP-01 | 기본 XP | 동일 방문 여러 리뷰·재시도·동시 등록에도 기본 XP 한 번. 여섯 번째 방문 리뷰 등록과 다이어리 반영, 기본 XP 0. 정상 인증 전환은 같은 슬롯에서 차액 10. 삭제·재등록으로 XP 재지급 방지. |
| RANK-01 | 지역·종합 랭킹 | 실제 방문 지역 기준 동→시군구→시도→전국으로 집계. 주간·월간·전체. 공개되고 검증된 활동 XP만, 공동 순위, 5분 갱신 목표와 종료 48시간 후 정산. 동일 활동의 성장 XP는 1회만. |
| BADGE-01 / MISSION-01 | 배지·칭호·미션 | 조건 충족 시 1회 지급, 전문 칭호는 해당 분야의 서로 다른 인증 방문 음식점 수 사용. 미션 XP는 개인 성장에 반영하고 순위 산정에서 제외. 기준과 보상을 버전 관리. |
| DIARY-01 | 개인 기록·지출 | 달력 날짜별 음식 사진, 음식점·메뉴·별점, 월별 방문과 지출. 같은 방문의 복수 리뷰에 결제 총액은 1회. 결제 금액과 영수증 원본은 작성자 전용. |
| SOCIAL-01 | 지역 피드 | 공개 리뷰만 표시. 팔로우, 좋아요, 댓글, 차단, 신고. 숨김·삭제·차단 후 피드 및 상세·직접 URL에서도 접근 제한. |
| ABUSE-01 / ADMIN-01 | 운영 | 동일 음식 사진 재사용 차단. 유사도는 검토 근거. 경고·이용 제한, XP 보류·회수, 이의 제기, 음식점·메뉴 검수, 역할별 관리자 권한과 감사 이력. |
| PRIV-01 / OPS-01 | 공통 | 영수증·원본 위치·금액·개인 기록 접근 제어. 공개 사진에서 EXIF 제거. 탈퇴·삭제·백업 복구 절차 및 재처리 확인. 입력 오류를 복구할 수 있고 로그에는 위치·결제액·토큰·사진 URL을 남기지 않음. |

공개 순위에는 기존 정책에 따라 비공개 리뷰, 좋아요·댓글, 배지·미션 XP를 반영하지 않습니다. 비공개 리뷰의 정상 방문은 개인 성장에 포함합니다. 포인트, 금전 보상, 외식 금액 랭킹, 영수증 AI, 맞춤 추천, 리포트 공유, 채팅, 광고·제휴는 STEP 014의 이후 범위입니다. 수익화는 사용자·데이터 확보 후 검토하고 광고비로 별점과 일반 리뷰 순위를 변경하지 않습니다.

## 성장 초기 설정

- 기존 레벨 산식 초안 `50 × (L−1)² + 0.5 × (L−1)³`의 결과를 정수 XP로 올림합니다. 상한 Lv.100은 검증 전 기본값입니다. XP를 회수하면 누적 XP와 레벨을 다시 계산합니다.
- 기존 기여 보상 초안은 별도 일일 한도를 사용합니다. 신규 메뉴판 20 XP × 3회, 신규 음식점 50 XP × 2회, 신규 메뉴 10 XP × 5회, 가격 변경 10 XP × 3회, 교차 검증 5 XP × 5회, 음식점 정보 수정 20 XP × 2회입니다. 동일 변경 건에 중복 경로로 지급하지 않습니다.
- 초기 미션은 기존 안에 따라 일일 음식 기록·인증 각 10 XP, 주간 서로 다른 음식점 3곳과 새 메뉴판 기여 각 50 XP 및 3일 기록 100 XP, 월간 10일 기록 200 XP와 음식점 10곳 탐방 및 유효 기여 10건 각 300 XP입니다.
- 주간은 한국 시간 월요일 00시부터, 월간은 1일 00시부터 계산합니다. 동점자는 순위를 공유합니다. 활동 지역은 사용자가 설정한 프로필 지역 대신 인증한 가게의 지역을 사용합니다.

## 기능과 화면 연결

2026-12-17 · STEP-029 · [기능별 처리와 예외](FUNCTION_SPEC.md) · [화면 목록](IA.md) · [검증 근거와 남은 조건](mvp-audit.md)

아래 ‘필수’는 위 MVP 인수 조건의 범위를 뜻합니다. 연계 기능의 모든 편의 동작이 출시 조건이라는 뜻은 아닙니다. 조건부 플랫폼과 운영 확인 대기는 원래 기준을 유지합니다. 별도 권장·선택 등급은 합의한 항목에만 붙입니다. 실행 순서는 [백로그](../BACKLOG.md), 제외·검토 항목은 [아이디어 관리대장](IDEAS.md)에서 확인합니다.

| 요구사항 | 우선순위 | 연결 기능 | 관련 화면·상태 |
|---|---|---|---|
| AUTH-01 | 필수 | [F-001](FUNCTION_SPEC.md#f-001) · [F-002](FUNCTION_SPEC.md#f-002) · [F-003](FUNCTION_SPEC.md#f-003) · [F-010](FUNCTION_SPEC.md#f-010) | [S-001](SCREEN_SPEC.md#s-001) · [S-002](SCREEN_SPEC.md#s-002) · [S-003](SCREEN_SPEC.md#s-003) · [S-005](SCREEN_SPEC.md#s-005) · [S-009](SCREEN_SPEC.md#s-009) · [S-053](SCREEN_SPEC.md#s-053) |
| HOME-01 | 필수 | [F-005](FUNCTION_SPEC.md#f-005) · [F-006](FUNCTION_SPEC.md#f-006) · [F-021](FUNCTION_SPEC.md#f-021) | [S-005](SCREEN_SPEC.md#s-005) · [S-006](SCREEN_SPEC.md#s-006) · [S-008](SCREEN_SPEC.md#s-008) · [S-014](SCREEN_SPEC.md#s-014) · [S-029](SCREEN_SPEC.md#s-029) · [S-030](SCREEN_SPEC.md#s-030) |
| REV-01 | 필수 | [F-028](FUNCTION_SPEC.md#f-028) · [F-030](FUNCTION_SPEC.md#f-030) · [F-031](FUNCTION_SPEC.md#f-031) · [F-032](FUNCTION_SPEC.md#f-032) | [S-023](SCREEN_SPEC.md#s-023) · [S-024](SCREEN_SPEC.md#s-024) · [S-037](SCREEN_SPEC.md#s-037) |
| STORE-01 | 필수 | [F-011](FUNCTION_SPEC.md#f-011) · [F-014](FUNCTION_SPEC.md#f-014) · [F-015](FUNCTION_SPEC.md#f-015) · [F-016](FUNCTION_SPEC.md#f-016) · [F-017](FUNCTION_SPEC.md#f-017) · [F-018](FUNCTION_SPEC.md#f-018) · [F-047](FUNCTION_SPEC.md#f-047) · [F-048](FUNCTION_SPEC.md#f-048) · [F-049](FUNCTION_SPEC.md#f-049) | [S-006](SCREEN_SPEC.md#s-006) · [S-011](SCREEN_SPEC.md#s-011) · [S-012](SCREEN_SPEC.md#s-012) · [S-013](SCREEN_SPEC.md#s-013) · [S-014](SCREEN_SPEC.md#s-014) · [S-016](SCREEN_SPEC.md#s-016) · [S-017](SCREEN_SPEC.md#s-017) · [S-048](SCREEN_SPEC.md#s-048) · [S-049](SCREEN_SPEC.md#s-049) · [S-054](SCREEN_SPEC.md#s-054) · [S-050](SCREEN_SPEC.md#s-050) |
| SEARCH-01 | 필수 | [F-010](FUNCTION_SPEC.md#f-010) · [F-011](FUNCTION_SPEC.md#f-011) · [F-012](FUNCTION_SPEC.md#f-012) · [F-013](FUNCTION_SPEC.md#f-013) · [F-014](FUNCTION_SPEC.md#f-014) · [F-015](FUNCTION_SPEC.md#f-015) · [F-035](FUNCTION_SPEC.md#f-035) · [F-040](FUNCTION_SPEC.md#f-040) | [S-001](SCREEN_SPEC.md#s-001) · [S-006](SCREEN_SPEC.md#s-006) · [S-009](SCREEN_SPEC.md#s-009) · [S-010](SCREEN_SPEC.md#s-010) · [S-011](SCREEN_SPEC.md#s-011) · [S-012](SCREEN_SPEC.md#s-012) · [S-013](SCREEN_SPEC.md#s-013) · [S-014](SCREEN_SPEC.md#s-014) · [S-016](SCREEN_SPEC.md#s-016) · [S-025](SCREEN_SPEC.md#s-025) · [S-027](SCREEN_SPEC.md#s-027) · [S-029](SCREEN_SPEC.md#s-029) · [S-030](SCREEN_SPEC.md#s-030) · [S-037](SCREEN_SPEC.md#s-037) · [S-042](SCREEN_SPEC.md#s-042) |
| MENU-01 | 필수 | [F-019](FUNCTION_SPEC.md#f-019) · [F-020](FUNCTION_SPEC.md#f-020) · [F-050](FUNCTION_SPEC.md#f-050) | [S-015](SCREEN_SPEC.md#s-015) · [S-051](SCREEN_SPEC.md#s-051) |
| GPS-01 | 필수 | [F-007](FUNCTION_SPEC.md#f-007) · [F-018](FUNCTION_SPEC.md#f-018) · [F-029](FUNCTION_SPEC.md#f-029) · [F-048](FUNCTION_SPEC.md#f-048) · [F-051](FUNCTION_SPEC.md#f-051) | [S-005](SCREEN_SPEC.md#s-005) · [S-017](SCREEN_SPEC.md#s-017) · [S-023](SCREEN_SPEC.md#s-023) · [S-049](SCREEN_SPEC.md#s-049) · [S-054](SCREEN_SPEC.md#s-054) · [S-052](SCREEN_SPEC.md#s-052) |
| XP-01 | 필수 | [F-007](FUNCTION_SPEC.md#f-007) · [F-008](FUNCTION_SPEC.md#f-008) | [S-005](SCREEN_SPEC.md#s-005) · [S-023](SCREEN_SPEC.md#s-023) |
| RANK-01 | 필수 | [F-009](FUNCTION_SPEC.md#f-009) | [S-041](SCREEN_SPEC.md#s-041) · [S-042](SCREEN_SPEC.md#s-042) |
| BADGE-01 | 필수 | [F-006](FUNCTION_SPEC.md#f-006) · [F-008](FUNCTION_SPEC.md#f-008) | [S-005](SCREEN_SPEC.md#s-005) |
| MISSION-01 | 필수 | [F-006](FUNCTION_SPEC.md#f-006) · [F-008](FUNCTION_SPEC.md#f-008) | [S-005](SCREEN_SPEC.md#s-005) |
| DIARY-01 | 필수 | [F-021](FUNCTION_SPEC.md#f-021) · [F-022](FUNCTION_SPEC.md#f-022) · [F-023](FUNCTION_SPEC.md#f-023) · [F-024](FUNCTION_SPEC.md#f-024) · [F-025](FUNCTION_SPEC.md#f-025) · [F-026](FUNCTION_SPEC.md#f-026) · [F-027](FUNCTION_SPEC.md#f-027) · [F-033](FUNCTION_SPEC.md#f-033) · [F-034](FUNCTION_SPEC.md#f-034) · [F-035](FUNCTION_SPEC.md#f-035) · [F-036](FUNCTION_SPEC.md#f-036) · [F-037](FUNCTION_SPEC.md#f-037) · [F-038](FUNCTION_SPEC.md#f-038) · [F-039](FUNCTION_SPEC.md#f-039) | [S-006](SCREEN_SPEC.md#s-006) · [S-007](SCREEN_SPEC.md#s-007) · [S-014](SCREEN_SPEC.md#s-014) · [S-018](SCREEN_SPEC.md#s-018) · [S-019](SCREEN_SPEC.md#s-019) · [S-020](SCREEN_SPEC.md#s-020) · [S-021](SCREEN_SPEC.md#s-021) · [S-022](SCREEN_SPEC.md#s-022) · [S-025](SCREEN_SPEC.md#s-025) · [S-026](SCREEN_SPEC.md#s-026) · [S-027](SCREEN_SPEC.md#s-027) · [S-028](SCREEN_SPEC.md#s-028) · [S-029](SCREEN_SPEC.md#s-029) · [S-030](SCREEN_SPEC.md#s-030) · [S-031](SCREEN_SPEC.md#s-031) · [S-032](SCREEN_SPEC.md#s-032) · [S-033](SCREEN_SPEC.md#s-033) · [S-034](SCREEN_SPEC.md#s-034) · [S-035](SCREEN_SPEC.md#s-035) · [S-036](SCREEN_SPEC.md#s-036) |
| SOCIAL-01 | 필수 | [F-031](FUNCTION_SPEC.md#f-031) · [F-040](FUNCTION_SPEC.md#f-040) · [F-041](FUNCTION_SPEC.md#f-041) · [F-042](FUNCTION_SPEC.md#f-042) · [F-043](FUNCTION_SPEC.md#f-043) · [F-044](FUNCTION_SPEC.md#f-044) | [S-023](SCREEN_SPEC.md#s-023) · [S-037](SCREEN_SPEC.md#s-037) · [S-038](SCREEN_SPEC.md#s-038) · [S-039](SCREEN_SPEC.md#s-039) · [S-040](SCREEN_SPEC.md#s-040) · [S-042](SCREEN_SPEC.md#s-042) |
| ABUSE-01 | 필수 | [F-028](FUNCTION_SPEC.md#f-028) · [F-044](FUNCTION_SPEC.md#f-044) · [F-045](FUNCTION_SPEC.md#f-045) · [F-046](FUNCTION_SPEC.md#f-046) | [S-023](SCREEN_SPEC.md#s-023) · [S-040](SCREEN_SPEC.md#s-040) · [S-043](SCREEN_SPEC.md#s-043) · [S-044](SCREEN_SPEC.md#s-044) · [S-045](SCREEN_SPEC.md#s-045) · [S-046](SCREEN_SPEC.md#s-046) · [S-047](SCREEN_SPEC.md#s-047) |
| ADMIN-01 | 필수 | [F-045](FUNCTION_SPEC.md#f-045) · [F-046](FUNCTION_SPEC.md#f-046) · [F-047](FUNCTION_SPEC.md#f-047) · [F-048](FUNCTION_SPEC.md#f-048) · [F-049](FUNCTION_SPEC.md#f-049) · [F-050](FUNCTION_SPEC.md#f-050) · [F-051](FUNCTION_SPEC.md#f-051) | [S-017](SCREEN_SPEC.md#s-017) · [S-043](SCREEN_SPEC.md#s-043) · [S-044](SCREEN_SPEC.md#s-044) · [S-045](SCREEN_SPEC.md#s-045) · [S-046](SCREEN_SPEC.md#s-046) · [S-047](SCREEN_SPEC.md#s-047) · [S-048](SCREEN_SPEC.md#s-048) · [S-049](SCREEN_SPEC.md#s-049) · [S-054](SCREEN_SPEC.md#s-054) · [S-050](SCREEN_SPEC.md#s-050) · [S-051](SCREEN_SPEC.md#s-051) · [S-052](SCREEN_SPEC.md#s-052) |
| PRIV-01 | 필수 | [F-002](FUNCTION_SPEC.md#f-002) · [F-004](FUNCTION_SPEC.md#f-004) · [F-023](FUNCTION_SPEC.md#f-023) · [F-026](FUNCTION_SPEC.md#f-026) · [F-027](FUNCTION_SPEC.md#f-027) · [F-028](FUNCTION_SPEC.md#f-028) · [F-031](FUNCTION_SPEC.md#f-031) · [F-043](FUNCTION_SPEC.md#f-043) · [F-052](FUNCTION_SPEC.md#f-052) | [S-001](SCREEN_SPEC.md#s-001) · [S-004](SCREEN_SPEC.md#s-004) · [S-005](SCREEN_SPEC.md#s-005) · [S-018](SCREEN_SPEC.md#s-018) · [S-019](SCREEN_SPEC.md#s-019) · [S-021](SCREEN_SPEC.md#s-021) · [S-023](SCREEN_SPEC.md#s-023) · [S-037](SCREEN_SPEC.md#s-037) · [S-038](SCREEN_SPEC.md#s-038) |
| OPS-01 | 필수 | [F-004](FUNCTION_SPEC.md#f-004) · [F-052](FUNCTION_SPEC.md#f-052) | [S-004](SCREEN_SPEC.md#s-004) |

## 비기능 요구와 검증 범위

| 관련 ID | 확인 조건과 판정 | 근거·제한 |
|---|---|---|
| HOME-01 · DIARY-01 | 320px 위젯에서 등록란·버튼 조작 가능. 360·390px Chromium에서 하위 화면 복귀 후 입력 유지 | [QA-126·127](acceptance.md#모바일-등록과-홈-뒤로가기)의 회귀 검사 범위. [지출 편집 중 운영 웹 단축키 이상](acceptance.md#운영-웹-추가-점검)은 재검증 대기. 전체 지원 기기·최소 OS는 미확정 |
| PRIV-01 · SOCIAL-01 | 계정 전환 후 이전 기록 접근 불가. 공개 철회 후 기존 URL로 사진을 받을 수 없어야 함 | [권한표](PERMISSIONS.md) 및 [보안](SECURITY.md). 플랫폼 로그 보관 기간 미확정 |
| DIARY-01 · XP-01 | 같은 요청 재전송 시 방문·기본 보상 중복 0건 | [동시 저장 검사](acceptance.md#동시-저장-재검증). 운영 부하 목표 별도 |
| RANK-01 | 갱신 목표 5분, 기간 종료 후 48시간 정산 | [인수 근거](mvp-audit.md). 운영 공개 표본 확인 대기 |
| SEARCH-01 | 외부 호출 제한·시간 초과 시 자체 검색 가능, 외부 순서 유지 | [연동 경계](ARCHITECTURE.md#외부-연동과-실패-처리). 전체 화면 응답 시간 목표 미확정 |
| OPS-01 | 복구 중 누락·손상 검출, 삭제·탈퇴 사진 복원 제외 | [격리 실습](photo-recovery.md). 운영 복구 시간·허용 손실 범위·백업 주기 미확인 |
