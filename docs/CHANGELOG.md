# 푸드다이어리 운영 웹 변경 이력

[운영 사이트](https://food-diary-visits.le850828.workers.dev/) · [배포와 검증 원본](../PROGRESS.md) · [DB 변경 이력](DB_CHANGELOG.md) · [실기기 확인 대기](../BACKLOG.md#2-sql-및-휴대폰-확인-대기)

## 최근 변경

12월 17일 배포한 UI-050·051에서 네이버 검색 결과를 보며 식당을 등록하고, 휴대폰 뒤로가기로 홈을 벗어나기 전에 의사를 확인할 수 있게 했습니다. 운영 배포 후 [등록 QA-126](acceptance.md#qa-126)과 [뒤로가기 QA-127](acceptance.md#qa-127)의 실제 휴대폰 확인은 남아 있습니다.

12월 21일 UI-053·054에서 비회원 검색 결과가 없을 때 네이버 결과를 바로 보여 주고 사진첩 넘겨보기 버튼에 이름을 표시했습니다. UI-052에서 저장하지 않은 입력이 있을 때 브라우저 페이지를 벗어나기 전에 확인하도록 했습니다.

아래는 운영 반영을 기록한 한국 날짜순입니다. 자정 무렵에는 코드 작성일과 기록일이 다를 수 있습니다. 버전은 Cloudflare 배포 ID 앞 8자리이며 링크는 해당 배포의 코드입니다. 운영 배포가 없는 문서 변경은 제외합니다.

## 2026-12-24

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `2eec5bcd` | [c752336](https://github.com/ryan041621/food-diary/commit/c752336) | UI-073 | 앱에 없는 식당을 검색하면 공공데이터에서 내 위치에 가까운 식당을 거리와 함께 먼저 보여 줌. 누르면 이름·주소·위치가 채워진 등록으로 바로 연결. 처리방침 1.2. 안드로이드 0.1.7 |
| `a057cec9` | [408086e](https://github.com/ryan041621/food-diary/commit/408086e) | UI-072·DEV-102 | 공공데이터에 위치가 있으면 지도 핀 없이 바로 등록(작은 지도로 위치 표시), 위치가 다르면 ‘위치가 달라요’만 누르고 운영자가 검토. 관리 도구 ‘식당 위치 알림’. 공공데이터 1곳 기준 누르는 횟수 6번 → 3번. 안드로이드 0.1.6 |
| `c83992e1` | [7d2c97b](https://github.com/ryan041621/food-diary/commit/7d2c97b) | UI-071 | 식당 등록을 열면 검색어로 공공데이터를 바로 찾아 1곳이면 이름·주소·위치를 채움, 띄어쓰기가 다른 상호도 찾음, 찾기 입력칸 겹침·간격 수정. 안드로이드 0.1.5 |
| `3743a241` | [d4101cd](https://github.com/ryan041621/food-diary/commit/d4101cd) | UI-068–070 | 홈에서 자주 가는 식당을 눌러 바로 기록. 사진·메뉴·별점·결제액을 한 화면에서 한 번에 저장하고, 리뷰만 실패하면 이어서 저장. 식당 정보의 길찾기·지도·링크를 위로 모으고 ‘여기서 먹었어요’ 고정. ‘내 활동’·‘프로필 수정’은 ⋮ 메뉴로 이동. 촬영 뒤 위치 안내가 가려지던 문제 수정 |
| `473b7ecb` | [b78e2dd](https://github.com/ryan041621/food-diary/commit/b78e2dd) | DEV-101 | 새로고침하거나 브라우저를 다시 켜도, 1시간 넘게 켜 두어도 로그인 유지. 로그인 화면에 ‘로그인 상태 유지하기’ 추가(기본 켜짐). 로그아웃하면 서버의 로그인도 종료. 처리방침 1.1 |

## 2026-12-22

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `d5df0305` | [9b60ed3](https://github.com/ryan041621/food-diary/commit/9b60ed3) | UI-060·061 후속 | 리뷰 작성 화면의 붙은 간격 수정, 홈 제목을 ‘최근 방문’으로 변경, 달력 목록의 0건 문구 숨김 |
| `3991bb06` | [0f2660a](https://github.com/ryan041621/food-diary/commit/0f2660a) | UI-055–067 | 첫 화면·기록하기·리뷰·달력·식생활·활동·공개 리뷰·랭킹·관리 화면 개선, 날짜 표기와 선택창 한국어 통일, PC 폭 맞춤, 첫 접속 로딩 표시. 메뉴 직접 입력, 댓글 수, 제재 대상, 관리 대기 건수, 신고 사진은 같은 날 운영 SQL 적용으로 켜짐 |
| `06f7e23d` | [51e6699](https://github.com/ryan041621/food-diary/commit/51e6699) | UI-055–067 1차 | 즐겨찾기에서 식당 정보 열기, 방문 기록하기 큰 버튼 정리, 사진 전체 보기, 내 활동 한글 글꼴, 로그인 안내의 앱 이름 |
| `174d0fd0` | [c8b5adc](https://github.com/ryan041621/food-diary/commit/c8b5adc) | DEV-096 | 가입할 때 만 14세 이상 확인과 이용약관·개인정보 처리방침 동의 필수. 로그인·가입·프로필 수정 화면에서 두 문서 열람(운영자 이름·문의 이메일은 등록 예정) |
| `e879a703` | [509f1b3](https://github.com/ryan041621/food-diary/commit/509f1b3) | DEV-095 | 지도에서 확인한 위치 문구 아래 간격 추가. 운영 SQL 적용으로 확인한 위치가 후보로 저장됨 |
| `8ebb317e` | [d5bace8](https://github.com/ryan041621/food-diary/commit/d5bace8bb343c20a5ad9d3c8f7b2ade6366c1799) | DEV-095 | 공공데이터로 채운 바로 등록은 지도에서 위치를 한 번 확인해야 등록, 확인한 위치를 후보로 저장(운영 SQL 적용 전에는 좌표 없이 등록). 관리자 위치 검토에 후보 표시 |
| `111ca69a` | [665078f](https://github.com/ryan041621/food-diary/commit/665078f306cc5d1fb6bf7a3687fccdf23c4dbec8) | DEV-094 후속 | 검색 화면의 ‘새 식당 등록’ 바로 등록 양식에도 ‘공공데이터에서 식당 찾아 채우기’ 표시, 이름·주소 채움 |

## 2026-12-21

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `8dd6823d` | [8bc9d95](https://github.com/ryan041621/food-diary/commit/8bc9d95ac1572ad81e3d17cc834ec004ebb8b23f) | DEV-094 | 새 식당 등록 신청에서 ‘공공데이터에서 식당 찾아 채우기’로 상호·주소·위치를 채우고 지도에서 확인. Worker 비밀 변수 `DATA_GO_KR_KEY` 추가 |
| `4018f6fc` | [e3ae6e3](https://github.com/ryan041621/food-diary/commit/e3ae6e3ba3867c7f4dd2adf0ed31e89d8348664a) | DEV-093 | 식당 메뉴에서 ‘메뉴판 글자 읽기’로 메뉴·가격 목록을 보고 눌러서 제안 입력칸 채우기. 인식은 기기 브라우저에서만, 처음 약 33MB 내려받기 |
| `994ac527` | [a46f60a](https://github.com/ryan041621/food-diary/commit/a46f60a038be0a450d9bf5a81fcaa60181a7047a) | UI-053·054 | 비회원 검색 결과가 없으면 네이버 결과 바로 표시, 사진첩 ‘넘겨보기’ 칩 |
| `099a7427` | [aa30f2d](https://github.com/ryan041621/food-diary/commit/aa30f2d7787d101dea44f496b6a43d1406d4ebdf) | UI-052 | 작성 중 빠른 연속 뒤로가기·탭 닫기·새로고침 전 페이지 나가기 확인 |

## 2026-12-17

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `4b7817b9` | [4a692a1](https://github.com/ryan041621/food-diary/commit/4a692a1d04a211572b3a1cf7dcb71862fe3860a0) | UI-050·051 | 상호·주소 대조와 두 줄 입력, 홈 이탈 전 확인 |
| `e8c3d886` | [7e0f090](https://github.com/ryan041621/food-diary/commit/7e0f09036857153a98d669699819d641c2df7a20) | QA-105 | 사진 정리 미리보기의 리디렉션 처리 수정. 예약 삭제는 비활성 유지 |
| `f0a9f619` | [90d2093](https://github.com/ryan041621/food-diary/commit/90d20930b5b2d5bd176806483839535d5c01a401) | UI-049 | 로그아웃·탈퇴 시 같은 계정의 다른 탭 화면과 초안 정리 |
| `c2ccd50d` | [90836c7](https://github.com/ryan041621/food-diary/commit/90836c7e2148ad819e297ad1fe9a019b19f93191) | UI-048 | 관리 권한 거부 시 이전 화면의 관리 자료 제거 |
| `49529e45` | [0220536](https://github.com/ryan041621/food-diary/commit/0220536c25b437622c2fc3970fececd62630adbf) | DEV-092·UI-047 | 리뷰 작성 중 이탈 방지와 인증만 재시도. [평가 태그 SQL](DB_CHANGELOG.md)은 배포 당시 대기, 12월 18일 실행 완료 보고 |
| `c1be9b1d` | [8af463a](https://github.com/ryan041621/food-diary/commit/8af463a11ee5fa2806d2a22280dd991bd26648da) | UI-036–046 | 식당 상세에서 내 방문·지출·사진 조회, 지도와 자주 가는 식당에서 기록 시작 |
| `a2e5e10b` | [8e6b9bb](https://github.com/ryan041621/food-diary/commit/8e6b9bba13c9e118af745fbd6fd3159752fd10d6) | UI-020·023–035 | 식당 자동완성·최근 선택, 방문 초안 복원, 지도 핀과 위치 검토 개선 |
| `79950847` | [a9a6051](https://github.com/ryan041621/food-diary/commit/a9a6051bc5e67d07dcc1782fa2beb0eb49bce819) | UI-022 | Android에서 다른 앱에 다녀온 뒤 입력 화면과 하단 메뉴 복원 |
| `6a53c13a` | [da05ec1](https://github.com/ryan041621/food-diary/commit/da05ec1b395114a63182fe2f8f42d6425dcaa5b0) | UI-021 | 식당 위치 검토 중 상호 검색·주소 대조와 지도 확대 지원 |
| `a5d2b924` | [3400a85](https://github.com/ryan041621/food-diary/commit/3400a8512e9b969a9e183f0f2290c60ecf3b4a7f) | UI-019 | 지도에 핀을 찍어 식당 검토 좌표 선택 |

## 2026-12-16

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `ccf52148` | [da105e0](https://github.com/ryan041621/food-diary/commit/da105e0c81f3491df293ddd38d72c8ad379e25ca) | UI-018 | 네이버 검색 결과에서 새 식당 등록 양식으로 이동 |
| `da7b6555` | [19bbca8](https://github.com/ryan041621/food-diary/commit/19bbca8f6f1433309e7f656ac9bcc0904db2e5fd) | UI-016·017 | 방문 저장 후 다른 식당 기록 또는 같은 식당 재방문 시작 |
| `57a2b8f1` | [d84e691](https://github.com/ryan041621/food-diary/commit/d84e691bfd639db53a3b525907071967f353cbb1) | DEV-074·075 | 방문한 식당과 즐겨찾기를 지도에서 확인하고 상세로 이동 |
| `73187ce2` | [39606fa](https://github.com/ryan041621/food-diary/commit/39606fad94e60df16d582173da29a1eef99a1e9b) | UI-015 | 한글 글꼴을 포함해 첫 입력 시 글자 깨짐 개선 |
| `1dae70bb` | [85e8b04](https://github.com/ryan041621/food-diary/commit/85e8b043996dab4830fd656b090c1b1f00a459df) | UI-014 | 네이버 지역 검색 등 상세 화면에 공통 하단 메뉴와 작성 보호 적용 |
| `dce20f5a` | [04e4ee0](https://github.com/ryan041621/food-diary/commit/04e4ee0ca05fb9a11575cf5f73d58399ede2c0fa) | DEV-072 | 식당 카드는 주소를 유지하고 네이버 지도에는 상호명만 전달 |
| `8286bc7d` | [6bf1bd8](https://github.com/ryan041621/food-diary/commit/6bf1bd8385993aeed44c1357a46cd304f3543e2b) | DEV-073 | 기기에서 반경과 거리를 계산해 주변의 위치 확인 식당 찾기 |
| `b8091cc9` | [0d41873](https://github.com/ryan041621/food-diary/commit/0d41873c4a2c4b77d93f9de13dea60fb63f48644) | DEV-072 | 가까운 식당의 지도 번호가 겹치는 현상 개선 |
| `4b384910` | [8121c49](https://github.com/ryan041621/food-diary/commit/8121c49011c524168988e6541246843bbf300035) | DEV-072 | 네이버 지도에서 검색 결과 번호와 목록을 함께 표시 |
| `5971221b` | [b891445](https://github.com/ryan041621/food-diary/commit/b89144584d238ace4e7a6e4495e23518e891b463) | DEV-071 | 자체 검색과 분리한 네이버 지역 검색 제공 |

## 2026-12-14

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `7ec53785` | [995b1c8](https://github.com/ryan041621/food-diary/commit/995b1c8ad58afd7f8dae86e4f051843c99e5fcbe) | UI-001–010 | 가입·방문·내 기록 화면 개편과 공통 기록하기 버튼 |
| `0ea9e2ff` | [8a8d73c](https://github.com/ryan041621/food-diary/commit/8a8d73c529224141ea8595eb7d46b6812e12b7ac) | UI-013 | 홈에서 방문 ID 입력란 제거. 저장 직후와 최근 목록에서 상세 열기 |
| `920aa3c4` | [3efa2f3](https://github.com/ryan041621/food-diary/commit/3efa2f3ae855505d09983303801dd49d2de1c375) | UI-012 | 하단 홈 이동과 리뷰 작성 후 복귀 개선 |

## 2026-12-13

| 배포 버전 | 코드 | 작업 | 사용자에게 달라진 점 |
|---|---|---|---|
| `c09eeeb3` | [297a7cc](https://github.com/ryan041621/food-diary/commit/297a7cc36472565c4d6dd7497fdb4654f05f0ae4) | 사진 시범 | 음식 사진을 포함한 리뷰 저장과 본인 리뷰 수정 지원 |

## 갱신 기준

[진행 현황](../PROGRESS.md)의 코드·배포 ID와 트래픽 전환 근거를 확인한 후 날짜, 버전, 커밋, 작업 번호와 체감 변화를 추가합니다. SQL·소셜 로그인 설정·실기기 확인이 남은 기능은 상태를 표시합니다. 복귀하면 이전 항목을 보존하고 복귀 버전과 영향을 새 항목으로 기록합니다.
