# 푸드다이어리 작업 재개

다른 PC에서 **“푸드다이어리 이어서 작업해 줘”**라고 요청하면 [작업 규칙](AGENTS.md)에 따라 이 문서부터 확인합니다.

## 현재 지점 · 2026-12-24

- **최신 제품 방향:** 기존 앱명·원안은 **푸드다이어리**로 유지한다. 카드 수집·대전 중심 게임 앱 **먹깨비**는 별도 제품 가설로 분리 기획한다. [기획 방향](docs/PRODUCT_VISION.md)·[결정 이력](DECISIONS.md)·[IDEA-003](docs/IDEAS.md#idea-003-인증-기반-음식-카드) 참조. 밥깨비 통합 명칭 결정은 철회했으며, 기존 앱 코드·운영 환경·백로그 순서는 변경하지 않았다. 먹깨비 신규 저장소·구현 및 연동은 미정.

- **개발 도구 (STEP-030 · 2026-12-19)** — 7일차까지는 Codex, 8일차부터는 **Claude Code**로 개발한다. Claude Code는 `claude/` 브랜치에서 작업하고 `codex/local-worker`로 PR을 열어 병합한다. [결정 이력](DECISIONS.md). 클라우드 환경 변수에 Cloudflare·Supabase 토큰이 있고, DB 조회는 Supabase 관리 API로 한다(5432 직접 접속 차단).
- 저장소는 [ryan041621/food-diary](https://github.com/ryan041621/food-diary/tree/codex/local-worker), 작업 브랜치는 `codex/local-worker`입니다.
- ⑤ 실제 개발과 ⑥ 검증을 병행합니다. [운영 웹](https://food-diary-visits.le850828.workers.dev/)에 UI-068–070 코드 `d4101cd`(Cloudflare `3743a241`)를 배포했습니다. [진행 현황](PROGRESS.md)에서 운영 버전과 검증 범위를 확인합니다.
- **최근 배포 (2026-12-24) · UI-073** — 앱에 없는 식당을 검색하면 공공데이터에서 가까운 순으로 먼저 표시(운영 `2eec5bcd`, 안드로이드 0.1.7). 휴대폰 확인 [QA-140-TC06](docs/acceptance.md#qa-140)은 12-24 Ryan 통과. 남은 것은 ‘위치가 달라요’([QA-139-TC07](docs/acceptance.md#qa-139)) 대기.
- **이전 배포 (2026-12-24) · UI-072·DEV-102** — 공공데이터에 위치가 있으면 핀 없이 등록, 틀리면 ‘위치가 달라요’ → 운영자가 [위치 알림](docs/SCREEN_SPEC.md#s-054)에서 검토(운영 `a057cec9`, 안드로이드 0.1.6). SQL [location-reports.sql](docs/rollout.md#dev-102-위치-알림-적용)은 12-24 적용·확인 완료. **다음 행동:** 휴대폰 확인 [QA-139-TC07](docs/acceptance.md#qa-139).
- **이전 배포 (2026-12-24) · UI-071** — 식당 등록을 열면 회원 검색어로 공공데이터를 바로 찾아 1곳이면 채움, 띄어쓰기가 다른 상호도 찾음(운영 `c83992e1`, 안드로이드 0.1.5). 휴대폰 화면 확인 [QA-138-TC06](docs/acceptance.md#qa-138) 대기.
- **최근 배포 (2026-12-24) · UI-068–070** — Ryan이 고른 [바로 기록하는 홈](docs/ui-ux.md#바로-기록하는-홈)을 적용했습니다(운영 `3743a241`, 코드 `d4101cd`). 한 화면에서 사진·메뉴·별점까지 한 번에 저장합니다. 남은 확인은 실제 휴대폰 [QA-137-TC08](docs/acceptance.md#qa-137)이며 안드로이드 설치 파일은 이전 화면입니다.
- **이전 배포 (2026-12-24) · DEV-101** — 새로고침하거나 다시 켜도 [로그인 유지](docs/SECURITY.md#로그인-유지)(운영 `473b7ecb`, 코드 `b78e2dd`). 운영 웹과 휴대폰 앱(0.1.6) 모두 Ryan이 확인해 [QA-136](docs/acceptance.md#qa-136)을 마쳤습니다.
- **최근 확인 (2026-12-24) · QA-123·125·126** — 휴대폰 확인 4건을 로컬 휴대폰 크기 화면에서 [먼저 통과](PROGRESS.md)했습니다. 실제 휴대폰에서는 제스처 뒤로가기, 네이버 지도 앱, 실제 네이버 검색 결과만 남았습니다. 배포 변경 없음.
- **최근 개발일지** — [LOG-010 · 12월 22일](docs/reports/2026-12-22.md)에 전체 화면 개선 57건, 공공데이터 식당 채우기, 가입 동의, 1년 보관 기록 정기 삭제, 안드로이드 앱 첫 빌드를 정리했습니다. 80.60% → 83.25%. [원문·PNG·ZIP 보관함](docs/reports/README.md)
- **최근 확인** — QA-104 [사진 복원 도구와 격리 실습](docs/photo-recovery.md#서로-다른-시점의-db와-사진-백업)을 `013a866`에 저장했습니다. 누락과 손상으로 첫 복사를 보류한 뒤 3개를 복원하고, 삭제·탈퇴 사진 2개를 제외했습니다. 실제 운영 백업과 복구 시간은 미확인입니다. [출시 판정](docs/mvp-audit.md#qa-109-출시-판정)은 보류 상태입니다.
- **모바일 개선** — [식당 등록 대조·두 줄 입력과 홈 이탈 확인](docs/acceptance.md#모바일-등록과-홈-뒤로가기)을 운영 웹에 반영했습니다. 네이버 결과 자동 입력·저장은 [약관상 불가로 확인](docs/naver-search-terms.md)(12-21)해 대조 표시와 직접 입력을 유지합니다. 대신 DEV-094로 등록 신청에서 공공데이터(행안부 일반음식점) 상호·주소·좌표를 채우고 지도에서 확인합니다([QA-130](docs/acceptance.md#qa-130)). PWA는 미적용입니다.
- **DB 설계** — STEP-027 [관계도·테이블 명세·데이터 사전·변경 이력](docs/data.md)을 추가했습니다. DB 변경 시 [최신화 규칙](AGENTS.md#09-데이터베이스와-sql)을 따릅니다. 문서 생성은 격리 DB에서만 실행합니다.
- **설계·운영 문서** — STEP-028 [구성도](docs/ARCHITECTURE.md), [권한표](docs/PERMISSIONS.md), [보안](docs/SECURITY.md), [배포 이력](docs/CHANGELOG.md), [오류](docs/ERROR_CODES.md), [비용](docs/COST.md)을 [변경 범위별로 갱신](AGENTS.md#설계와-운영-문서-갱신)합니다. QA-105는 권한표의 운영 기능과 보안 문서부터 대조합니다.
- **설계 문서** — STEP-029 [요구사항별 연결](docs/requirements.md#기능과-화면-연결)에서 [기능](docs/FUNCTION_SPEC.md), [메뉴](docs/IA.md), [화면](docs/SCREEN_SPEC.md), [케이스별 판정](docs/acceptance.md#케이스별-판정)을 확인합니다. 변경 시 [공통 갱신 기준](AGENTS.md#기획부터-인수까지-문서-관리)을 따릅니다.
- **최근 확인 (2026-12-21) · QA-105** — [탈퇴 잔여 역할과 감사 이력 집계](docs/acceptance.md#탈퇴-잔여-역할과-감사-이력-집계)를 격리 DB에서 검증하고 운영 DB에서 읽기 전용으로 실행했습니다. 이상 0건, Cloudflare 로그 수집 꺼짐, Supabase 로그는 1일 보관·RPC 인자 미기록(Free 플랜). QA-105 완료. 코드·DB·운영 배포 변경 없음.
- **최근 조치 (2026-12-21)** — [QA-125-TC26](docs/acceptance.md#운영-웹-추가-점검)의 로그인 화면 이동은 아주 빠른 연속 뒤로가기가 문서를 벗어나 메모리 세션이 사라진 것으로 확인했습니다. UI-052로 저장하지 않은 입력이 있을 때만 브라우저 페이지 나가기 확인을 표시합니다. 운영 기록 변경은 없습니다.
- **최근 확인 (2026-12-21) · QA-104** — Supabase 자동 백업이 없어 [무료 논리 백업과 격리 복원](docs/photo-recovery.md#운영-db-논리-백업과-격리-복원)을 만들고 운영 DB로 실측했습니다. 54행 전부 일치, 백업 6.2초·복원 2.1초. DB·코드 배포 변경 없음.
- **최근 확인 (2026-12-21) · QA-108** — [운영 저장소·인증 확인](docs/acceptance.md#비공개-테스트-전-운영-저장소와-인증-확인): 잔여 파일·탈퇴 잔여 0건. 가입 인증 링크가 localhost로 가던 Site URL을 Ryan 승인 후 운영 주소로 변경. 메일 발송·로그인 유지·보관 기간 결정은 [BACKLOG](BACKLOG.md#1-다음-독립-작업)에 선택지로 정리. 코드·DB·배포 변경 없음.
- **최근 배포 (2026-12-21) · DEV-093** — [메뉴판 글자 인식](docs/ocr-evaluation.md#앱-적용-dev-093--2026-12-21)을 운영 `4018f6fc`(코드 `e3ae6e3`)에 배포했습니다. 브라우저에서 메뉴·가격을 읽어 제안 입력칸을 채웁니다. 휴대폰 확인은 [QA-129-TC06](docs/acceptance.md#qa-129) 대기.
- **최근 확인 (2026-12-21) · STEP-031** — [메뉴판 문자 인식 무료 도구 평가](docs/ocr-evaluation.md): 합성 메뉴판 56장에서 PaddleOCR 한국어 모델 메뉴명 89.2%·가격 100%(Tesseract 12.2%, EasyOCR 59.7%). 브라우저 실행으로 입력칸 미리 채우기를 추천하며 구현은 Ryan 확인 대기. 코드·DB·배포 변경 없음.
- **최근 문서 (2026-12-21) · STEP-020·021** — [개인정보 처리방침](docs/privacy-policy.md)과 [이용약관](docs/terms.md)의 결정 항목을 Ryan 위임으로 확정했습니다([결정](DECISIONS.md)). 앱 게시와 가입 동의는 DEV-096으로 완료, 운영자 연락처 대기.
- **최근 배포 (2026-12-22) · UI-055–067** — 전체 화면 개선 57건을 운영 `3991bb06`(코드 `0f2660a`, 직전 `06f7e23d`)에 배포했습니다. [화면 개선 SQL](docs/rollout.md#ui-055067-화면-개선-sql-적용)도 같은 날 적용했습니다. 운영 회원·관리자 화면도 확인했습니다. [QA-133](docs/acceptance.md#qa-133)
- **이전 배포 (2026-12-22) · DEV-096** — 가입 화면 만 14세 이상 확인·약관 동의와 앱 안 문서 열람(운영 `174d0fd0`, 코드 `c8b5adc`). 운영자 이름·문의 이메일은 [legal-info.json](docs/legal-info.json)만 고치면 됩니다. 1년 지난 기록 정기 삭제는 DEV-097로 [운영에 적용](docs/rollout.md#dev-097-정기-삭제-적용)했습니다(매일 04:30, 대상 0건). 구글 로그인은 [첫 로그인 동의까지 준비](docs/google-login.md)하고 Ryan 요청으로 다음에 진행(버튼 꺼짐, DEV-098 미배포).
- **이전 배포 (2026-12-22) · DEV-095** — 바로 등록의 지도 확인 위치를 후보로 저장(운영 `8ebb317e`). 운영 SQL [store-location-candidates.sql](db/store-location-candidates.sql)은 12-22 적용 확인, 백업 schemaFiles에 추가. 남은 확인은 회원 화면 [QA-131-TC07](docs/acceptance.md#qa-131).
- **최근 배포 (2026-12-22) · DEV-094 후속** — 운영은 사진 시범이라 ‘새 식당 등록’이 바로 등록 양식을 열어 공공데이터 찾기 버튼이 없었습니다. 바로 등록 양식에도 붙여 이름·주소를 채우고, 운영 `111ca69a`에서 회원 화면으로 [QA-130-TC06·07](docs/acceptance.md#qa-130)을 확인했습니다. 바로 등록은 좌표를 저장하지 않습니다.
- **최근 작업 (2026-12-22) · DEV-099** — [안드로이드 설치형 앱](docs/acceptance.md#android-설치형-앱)을 빌드하고 가상 기기에서 확인했습니다. DEV-100으로 [메뉴판 글자 인식](docs/ocr-evaluation.md#안드로이드-앱-적용-dev-100--2026-12-22)도 붙였습니다. 실제 휴대폰 확인(QA-106-TC07·QA-129-TC07)이 남았고 스토어 제출은 보류입니다.
- **다음 작업** — [QA-108](BACKLOG.md#1-다음-독립-작업). 매일 백업은 [food-diary-backups](https://github.com/ryan041621/food-diary-backups) Actions에서 돌고 12-21 첫 실행 성공. 운영 QA는 사용자가 Chrome에서 로그인해 주면 Claude in Chrome으로 진행할 수 있습니다.
- **확인 대기** — [평가 태그 SQL](docs/DB_CHANGELOG.md)은 12월 18일 사용자 실행 완료 보고를 받았습니다. 재실행 없이 휴대폰 [QA-126 식당 등록](docs/acceptance.md#qa-126)·[QA-127 뒤로가기](docs/acceptance.md#qa-127) 및 QA-107·125·117·123·124를 [한 번에 확인](BACKLOG.md#2-sql-및-휴대폰-확인-대기)합니다. 소셜 로그인 3종은 설정 대기입니다.

- **기획 시작** — 별도 전달 없이 [기획 시작 절차](PLANNING.md#시작)에서 최신 설계 문서 7종의 관련 항목을 대조합니다. [서비스 기획 방향](docs/PRODUCT_VISION.md)과 [아이디어 관리대장](docs/IDEAS.md)을 확인합니다. 검토·보류 아이디어는 개발 승인으로 보지 않습니다. 확정 요구사항과 기존 백로그가 개발 기준입니다.

- **기획·개발 채팅 동기화 (2026-12-17)** — 2. FD 기획은 [공통 규칙](AGENTS.md)과 [기획 지침](PLANNING.md), 2. FD 개발은 공통 규칙과 [개발 지침](DEVELOPMENT.md)을 적용합니다. 매 작업 시작·종료 시 원격 문서를 대조하고, 확정 정책·진행 상태·다음 작업의 변경은 해당 원본 문서에 기록하여 공유합니다. 이번 기획 세션의 지침 확인으로 기능·정책·개발 순서·배포 상태는 변경하지 않았습니다.

- **기획 아이디어 검토 (2026-12-17)** — [IDEA-003 인증 기반 음식 카드](docs/IDEAS.md#idea-003-인증-기반-음식-카드)에 사용자 제안(식사 인증·금액 능력치·메뉴명·대분류 상성)과 후속 가격 밸런스·덱 제한·음식 대분류 8종·상성 초안과 일반·강화 컬렉션 등록 시 카드 소비 및 완성에 따른 소유자 능력치 상승, 다이아 거래·합성·강화·카드 파괴를 통한 카드 소모 경제, 캐릭터 장착형 능력치 칭호(동시 1개 장착 제한), 후속 길드 거점 점령전 및 거래소 수수료 보상(1주일 후보), 활동 지역 지정과 월 1회 거점 이전, 하루 1회 요일별 속성 던전 및 랜덤 카드 보상, 일일 PvP 횟수 제한과 시즌 포인트 랭킹·희귀 카드 보상, 유저 간 거래소 및 운영자 판매 카드 뽑기 구분을 기록했습니다. 별도 제품 가설 검토이며 개발·정책 승인, 기존 백로그 순서·운영 상태 변경은 없습니다.

## 시작 순서

1. 저장소에서 아래 명령으로 브랜치와 로컬 수정, 원격 변경을 대조합니다. 아래 비교는 현재 브랜치가 `codex/local-worker`일 때 사용합니다.
   ```sh
   git status -sb
   git log -1 --oneline
   git fetch origin codex/local-worker
   git log --oneline --left-right HEAD...FETCH_HEAD
   ```
2. 로컬 수정이나 분기된 이력이 있으면 먼저 보존합니다. 원격만 앞서고 작업 트리가 깨끗하면 `git merge --ff-only FETCH_HEAD`로 맞춥니다.
3. [진행 현황](PROGRESS.md)에서 마지막 코드 커밋과 운영 버전을 구분하고 [주요 결정](DECISIONS.md)과 [남은 일](BACKLOG.md)을 확인합니다. 사용자가 새로 지정한 작업이 우선입니다.
4. [설치 안내](README.md)와 [검증·배포 규칙](AGENTS.md#11-테스트)을 따릅니다. 다른 컴퓨터의 임시 파일이나 로그인 세션에 의존하지 않습니다.

### 새 작업 환경에서 원격 브랜치 추적 확인

`git config --get-all remote.origin.fetch`에 `main`만 등록된 경우 아래 명령을 해당 저장소에서 한 번 실행합니다. 기존 `main` 추적은 유지됩니다.

```sh
git remote set-branches --add origin codex/local-worker
git fetch origin
git branch --set-upstream-to=origin/codex/local-worker codex/local-worker
git status -sb
```

`codex/local-worker`에서 상태 첫 줄에 `codex/local-worker...origin/codex/local-worker`가 표시되면 이후 `git fetch origin`으로 두 브랜치의 원격 변경을 가져올 수 있습니다.
