# 푸드다이어리 메뉴구조도와 화면 목록

[요구사항](requirements.md#mvp-인수-조건) → [기능](FUNCTION_SPEC.md) → [메뉴와 화면 목록](IA.md) → [화면 상세](SCREEN_SPEC.md) → [케이스별 판정](acceptance.md#케이스별-판정)

2026-12-17 · STEP-029 · [운영 웹 코드](https://github.com/ryan041621/food-diary/commit/4a692a1d04a211572b3a1cf7dcb71862fe3860a0) 기준. [초기 시안](ui-ux.md#초기-설계안)과 개발용 샘플은 제외합니다.

## 어디에서 무엇을 여는가

```text
시작
├─ 비회원  로그인 → 가입 → 이용약관·개인정보 처리방침 / 식당 찾기 → 주변·네이버 검색 → 식당 정보
├─ 공통 상단  방문 랭킹 / 공개 리뷰 → 댓글·신고 / 차단 관리
└─ 회원  첫 프로필 입력 → 홈
   ├─ 홈  월 요약·성장 카드 / 최근 방문 → 상세 → 지출 수정·리뷰
   │  ├─ 내 활동 → 연속 기록·분석·맞춤 비교·계산기 → 근거 기록
   │  ├─ 프로필 수정 / 내 이용 내역 → 이의 신청 / 로그아웃·탈퇴
   │  └─ 관리 도구 (운영 역할)
   │     ├─ 신고·감사 → 이의 심사
   │     ├─ 식당 이력·관리 → 위치 검토 → 지도에서 위치 선택
   │     └─ 메뉴 제안 / 재방문 심사 / 식당 신청 검토 (조건부)
   ├─ 방문 달력 → 상세 검색·CSV / 사진첩 / 방문 → 지출·방문 수정·리뷰
   ├─ 기록하기 → 홈의 방문 입력
   │  ├─ 자체·주변·네이버 검색 → 직접 등록 또는 신청 → 식당 선택
   │  └─ 식당 정보·메뉴 → 방문 저장 → 메뉴 리뷰 → 수정·공개·삭제
   ├─ 즐겨찾기 → 개인 메모 / 지도 → 식당 정보 → 방문 준비
   └─ 나의 식생활 → 예산·추이 / 식당별 방문·지도 → 방문 준비
```

[하단 메뉴](../app/lib/diary_navigation.dart)는 홈, 방문 달력, 기록하기, 즐겨찾기, 나의 식생활 순입니다. 기록하기는 홈의 입력란으로 이동합니다. 같은 지도·상세로 들어가는 경로가 여러 개여도 한 번만 셉니다.

**독립 화면 37개 · 화면 안의 상태 5개 · 별도 설계한 대화상자 12개**입니다. 각 항목은 고정 ID를 가집니다. 단순 확인·확대·날짜 선택·공유되는 선택 목록은 부모에 포함합니다. 권한이나 데이터에 따라 같은 페이지의 행동이 달라지는 경우에는 아래에서 구분합니다. ‘공개’는 비회원 포함, ‘본인’은 로그인한 소유자, ‘운영자’는 감사자와 관리 담당자입니다. [권한표](PERMISSIONS.md)와 [운영 설정](rollout.md)을 함께 봅니다.


## 계정과 홈

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-001](SCREEN_SPEC.md#s-001) | 로그인 | 상태 | 비회원 | 시작·로그아웃 | [F-002](FUNCTION_SPEC.md#f-002) · [F-010](FUNCTION_SPEC.md#f-010) |
| [S-002](SCREEN_SPEC.md#s-002) | 이메일로 가입 | 화면 | 비회원 | 로그인 | [F-001](FUNCTION_SPEC.md#f-001) |
| [S-053](SCREEN_SPEC.md#s-053) | 이용약관·개인정보 처리방침 | 화면 | 공개 | 로그인·가입·프로필 수정 | [F-001](FUNCTION_SPEC.md#f-001) |
| [S-003](SCREEN_SPEC.md#s-003) | 프로필 | 상태 | 본인 | 첫 로그인·홈 프로필 수정 | [F-003](FUNCTION_SPEC.md#f-003) |
| [S-004](SCREEN_SPEC.md#s-004) | 회원 탈퇴 | 화면 | 본인 | 홈 계정 메뉴 | [F-004](FUNCTION_SPEC.md#f-004) |
| [S-005](SCREEN_SPEC.md#s-005) | 홈 | 화면 | 회원 | 로그인·하단 홈 | [F-002](FUNCTION_SPEC.md#f-002) · [F-005](FUNCTION_SPEC.md#f-005) · [F-006](FUNCTION_SPEC.md#f-006) · [F-007](FUNCTION_SPEC.md#f-007) · [F-008](FUNCTION_SPEC.md#f-008) |
| [S-006](SCREEN_SPEC.md#s-006) | 방문 기록하기 | 상태 | 회원 | 홈·하단 기록하기·식당 정보 | [F-005](FUNCTION_SPEC.md#f-005) · [F-011](FUNCTION_SPEC.md#f-011) · [F-016](FUNCTION_SPEC.md#f-016) · [F-021](FUNCTION_SPEC.md#f-021) · [F-022](FUNCTION_SPEC.md#f-022) |
| [S-007](SCREEN_SPEC.md#s-007) | 방문 상세 | 대화상자 | 본인 | 홈 최근·방금 저장한 방문 | [F-022](FUNCTION_SPEC.md#f-022) |
| [S-008](SCREEN_SPEC.md#s-008) | 홈 이탈 확인 | 대화상자 | 회원 | 홈에서 시스템 뒤로가기 | [F-005](FUNCTION_SPEC.md#f-005) |

## 식당 찾기와 등록

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-009](SCREEN_SPEC.md#s-009) | 식당 찾기 | 화면 | 비회원 | 로그인 없이 탐색 | [F-010](FUNCTION_SPEC.md#f-010) |
| [S-010](SCREEN_SPEC.md#s-010) | 내 주변 식당 찾기 | 화면 | 공개 | 검색 영역 | [F-012](FUNCTION_SPEC.md#f-012) |
| [S-011](SCREEN_SPEC.md#s-011) | 네이버 지역 검색 | 화면 | 공개·설정 필요 | 홈·식당 찾기·주변 검색 | [F-013](FUNCTION_SPEC.md#f-013) · [F-014](FUNCTION_SPEC.md#f-014) · [F-015](FUNCTION_SPEC.md#f-015) |
| [S-012](SCREEN_SPEC.md#s-012) | 새 식당 직접 등록 | 상태 | 회원·시범 | 홈 자체 결과·네이버 카드 | [F-015](FUNCTION_SPEC.md#f-015) · [F-016](FUNCTION_SPEC.md#f-016) |
| [S-013](SCREEN_SPEC.md#s-013) | 이름과 주소 입력 | 대화상자 | 회원 | 직접 등록·검토 신청 | [F-015](FUNCTION_SPEC.md#f-015) |
| [S-014](SCREEN_SPEC.md#s-014) | 식당 정보 | 화면 | 공개 | 자체 검색·지도·방문 입력 | [F-014](FUNCTION_SPEC.md#f-014) · [F-021](FUNCTION_SPEC.md#f-021) · [F-034](FUNCTION_SPEC.md#f-034) · [F-036](FUNCTION_SPEC.md#f-036) |
| [S-015](SCREEN_SPEC.md#s-015) | 식당 메뉴 | 화면 | 회원 | 방문 기록에서 식당 선택 | [F-019](FUNCTION_SPEC.md#f-019) · [F-020](FUNCTION_SPEC.md#f-020) |
| [S-016](SCREEN_SPEC.md#s-016) | 식당 등록·정정 신청 | 화면 | 회원·조건부 | 내 식당 신청·새 식당 등록·정정 | [F-015](FUNCTION_SPEC.md#f-015) · [F-017](FUNCTION_SPEC.md#f-017) |
| [S-017](SCREEN_SPEC.md#s-017) | 지도에서 위치 선택 | 화면 | 관리 담당자·조건부 신청자 | 위치 검토·식당 신청 | [F-018](FUNCTION_SPEC.md#f-018) · [F-048](FUNCTION_SPEC.md#f-048) |

## 방문과 리뷰

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-018](SCREEN_SPEC.md#s-018) | 방문 달력 | 화면 | 본인 | 하단·홈 월 요약 | [F-023](FUNCTION_SPEC.md#f-023) · [F-033](FUNCTION_SPEC.md#f-033) |
| [S-019](SCREEN_SPEC.md#s-019) | 상세 검색 | 대화상자 | 본인 | 방문 달력 | [F-023](FUNCTION_SPEC.md#f-023) |
| [S-020](SCREEN_SPEC.md#s-020) | 사진 넘겨보기 | 화면 | 본인 | 달력 사진첩 | [F-033](FUNCTION_SPEC.md#f-033) |
| [S-021](SCREEN_SPEC.md#s-021) | 방문·지출 수정 | 화면 | 본인 | 달력·방문 상세·활동 기록 | [F-026](FUNCTION_SPEC.md#f-026) · [F-027](FUNCTION_SPEC.md#f-027) |
| [S-022](SCREEN_SPEC.md#s-022) | 방문 정보 수정 | 화면 | 본인 | 방문·지출 수정 | [F-024](FUNCTION_SPEC.md#f-024) · [F-025](FUNCTION_SPEC.md#f-025) |
| [S-023](SCREEN_SPEC.md#s-023) | 메뉴 리뷰 | 화면 | 본인 | 저장 직후·기존 방문 | [F-007](FUNCTION_SPEC.md#f-007) · [F-028](FUNCTION_SPEC.md#f-028) · [F-029](FUNCTION_SPEC.md#f-029) · [F-030](FUNCTION_SPEC.md#f-030) · [F-031](FUNCTION_SPEC.md#f-031) · [F-032](FUNCTION_SPEC.md#f-032) |
| [S-024](SCREEN_SPEC.md#s-024) | 리뷰 수정 | 대화상자 | 본인 | 메뉴 리뷰 목록 | [F-030](FUNCTION_SPEC.md#f-030) |

## 즐겨찾기와 식생활

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-025](SCREEN_SPEC.md#s-025) | 즐겨찾기 | 화면 | 본인 | 하단 즐겨찾기 | [F-034](FUNCTION_SPEC.md#f-034) · [F-035](FUNCTION_SPEC.md#f-035) |
| [S-026](SCREEN_SPEC.md#s-026) | 즐겨찾기 편집 | 대화상자 | 본인 | 즐겨찾기 상세 | [F-034](FUNCTION_SPEC.md#f-034) |
| [S-027](SCREEN_SPEC.md#s-027) | 나의 식생활 | 화면 | 본인 | 하단 나의 식생활 | [F-035](FUNCTION_SPEC.md#f-035) · [F-036](FUNCTION_SPEC.md#f-036) · [F-037](FUNCTION_SPEC.md#f-037) |
| [S-028](SCREEN_SPEC.md#s-028) | 월 식비 목표 | 대화상자 | 본인 | 나의 식생활 | [F-037](FUNCTION_SPEC.md#f-037) |
| [S-029](SCREEN_SPEC.md#s-029) | 식당별 방문 | 화면 | 본인 | 나의 식생활 | [F-021](FUNCTION_SPEC.md#f-021) · [F-035](FUNCTION_SPEC.md#f-035) · [F-036](FUNCTION_SPEC.md#f-036) |
| [S-030](SCREEN_SPEC.md#s-030) | 개인 지도 | 화면 | 본인 | 즐겨찾기·나의 식생활·식당별 방문 | [F-021](FUNCTION_SPEC.md#f-021) · [F-035](FUNCTION_SPEC.md#f-035) |

## 개인 분석과 계산

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-031](SCREEN_SPEC.md#s-031) | 내 활동 | 화면 | 본인 | 홈 내 활동 | [F-038](FUNCTION_SPEC.md#f-038) |
| [S-032](SCREEN_SPEC.md#s-032) | 분석 결과 | 화면 | 본인 | 내 활동에서 분석 선택 | [F-038](FUNCTION_SPEC.md#f-038) |
| [S-033](SCREEN_SPEC.md#s-033) | 근거 기록 | 화면 | 본인 | 내 활동·분석 결과·맞춤 비교 | [F-038](FUNCTION_SPEC.md#f-038) |
| [S-034](SCREEN_SPEC.md#s-034) | 맞춤 비교 | 화면 | 본인 | 내 활동 분석 | [F-039](FUNCTION_SPEC.md#f-039) |
| [S-035](SCREEN_SPEC.md#s-035) | 식비 계산기 | 대화상자 | 본인 | 내 활동 계산기 | [F-039](FUNCTION_SPEC.md#f-039) |
| [S-036](SCREEN_SPEC.md#s-036) | 내 몫 계산 | 대화상자 | 회원 | 방문 결제액 메뉴 | [F-022](FUNCTION_SPEC.md#f-022) · [F-039](FUNCTION_SPEC.md#f-039) |

## 공개 활동과 순위

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-037](SCREEN_SPEC.md#s-037) | 공개 리뷰 | 화면 | 공개 | 상단 공개 리뷰 | [F-031](FUNCTION_SPEC.md#f-031) · [F-040](FUNCTION_SPEC.md#f-040) · [F-041](FUNCTION_SPEC.md#f-041) · [F-043](FUNCTION_SPEC.md#f-043) |
| [S-038](SCREEN_SPEC.md#s-038) | 차단 관리 | 상태 | 회원 | 공개 리뷰 | [F-043](FUNCTION_SPEC.md#f-043) |
| [S-039](SCREEN_SPEC.md#s-039) | 댓글 | 화면 | 공개 | 공개 리뷰 카드 | [F-042](FUNCTION_SPEC.md#f-042) |
| [S-040](SCREEN_SPEC.md#s-040) | 리뷰·댓글 신고 | 대화상자 | 회원 | 공개 리뷰·댓글 | [F-044](FUNCTION_SPEC.md#f-044) |
| [S-041](SCREEN_SPEC.md#s-041) | 방문 랭킹 | 화면 | 공개 | 상단 순위 아이콘 | [F-009](FUNCTION_SPEC.md#f-009) |
| [S-042](SCREEN_SPEC.md#s-042) | 지역 선택 | 대화상자 | 공개 | 순위·공개 리뷰 | [F-009](FUNCTION_SPEC.md#f-009) · [F-040](FUNCTION_SPEC.md#f-040) |

## 이의 신청과 운영

| ID | 화면명 | 구분 | 접근 | 진입 | 기능 |
|---|---|---|---|---|---|
| [S-043](SCREEN_SPEC.md#s-043) | 내 이용 내역 | 화면 | 본인 | 홈 계정 메뉴 | [F-046](FUNCTION_SPEC.md#f-046) |
| [S-044](SCREEN_SPEC.md#s-044) | 관리 도구 | 화면 | 운영자 | 홈 계정 메뉴 | [F-045](FUNCTION_SPEC.md#f-045) |
| [S-045](SCREEN_SPEC.md#s-045) | 신고 검토·감사 | 화면 | 운영자 | 관리 도구 | [F-045](FUNCTION_SPEC.md#f-045) |
| [S-046](SCREEN_SPEC.md#s-046) | 이의 심사 | 화면 | 운영자 | 신고 검토·감사 | [F-046](FUNCTION_SPEC.md#f-046) |
| [S-047](SCREEN_SPEC.md#s-047) | 조치·이의 사유 | 대화상자 | 본인 또는 담당자 | 내 이용 내역·신고·이의 | [F-045](FUNCTION_SPEC.md#f-045) · [F-046](FUNCTION_SPEC.md#f-046) |
| [S-048](SCREEN_SPEC.md#s-048) | 식당 관리·이력 | 화면 | 운영자 | 관리 도구 | [F-047](FUNCTION_SPEC.md#f-047) |
| [S-049](SCREEN_SPEC.md#s-049) | 식당 위치 검토 | 화면 | 담당자 | 식당 관리 | [F-048](FUNCTION_SPEC.md#f-048) |
| [S-054](SCREEN_SPEC.md#s-054) | 식당 위치 알림 | 화면 | 담당자 | 관리 도구 | [F-048](FUNCTION_SPEC.md#f-048) |
| [S-050](SCREEN_SPEC.md#s-050) | 식당 등록·수정 검토 | 화면 | 운영자·조건부 | 관리 도구 | [F-049](FUNCTION_SPEC.md#f-049) |
| [S-051](SCREEN_SPEC.md#s-051) | 메뉴 제안 검토 | 화면 | 담당자 | 관리 도구 | [F-050](FUNCTION_SPEC.md#f-050) |
| [S-052](SCREEN_SPEC.md#s-052) | 재방문 심사 | 화면 | 담당자 | 관리 도구 | [F-051](FUNCTION_SPEC.md#f-051) |
