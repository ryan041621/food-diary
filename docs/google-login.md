# 구글 로그인 연결 준비

AUTH-01 · DEV-098 · 2026-12-22. Ryan 요청으로 **다음에 진행**합니다. 구글 로그인 버튼은 꺼져 있습니다(Worker `OAUTH_PROVIDERS` 없음, Supabase Google 공급자 꺼짐).

## 준비된 것

- [첫 로그인 화면](../app/lib/hosted_visits.dart)에서 동의 기록이 없는 새 회원에게 만 14세 이상 확인과 이용약관·처리방침 동의를 받습니다. 동의를 저장한 뒤에만 프로필을 만듭니다. [QA-135](acceptance.md#qa-135)
- Supabase의 복귀 주소는 운영 주소로 이미 등록되어 있습니다(관리 API로 확인).
- 처리방침·약관에 넣을 문구는 [아래](#켤-때-넣을-문구)에 있습니다. 버튼을 켜기 전에 게시하면 실제와 달라지므로 아직 넣지 않았습니다.

## Ryan이 할 일

비밀 키는 채팅·저장소에 붙여 넣지 않고 Supabase 화면에만 넣습니다.

1. [Google 프로젝트](https://console.cloud.google.com/projectcreate)를 만들고 [Google 인증 플랫폼](https://console.cloud.google.com/auth/overview)에서 시작하기 → 앱 이름 `푸드다이어리`, 지원 이메일, 대상 **외부**로 등록합니다. [대상 화면](https://console.cloud.google.com/auth/audience)에서 **앱 게시**를 누릅니다.
2. [클라이언트 만들기](https://console.cloud.google.com/auth/clients/create) → **웹 애플리케이션** → 승인된 리디렉션 URI에 `https://hyvhpdhwvqxlkifgpxnk.supabase.co/auth/v1/callback`을 넣습니다. 비밀 키 전체는 [만든 직후 한 번만](https://support.google.com/cloud/answer/15549257?hl=en) 보입니다.
3. [Supabase Google 설정](https://supabase.com/dashboard/project/hyvhpdhwvqxlkifgpxnk/auth/providers?provider=Google)을 켜고 클라이언트 ID와 비밀 키를 저장합니다. 화면의 Callback URL이 위 주소와 같은지 확인합니다.

근거: [Supabase 안내](https://supabase.com/docs/guides/auth/social-login/auth-google?platform=web) · [Google 게시 상태 안내](https://support.google.com/cloud/answer/15549945?hl=en). 6개월 동안 쓰지 않은 클라이언트는 자동 삭제되므로 연결할 때 만듭니다.

## 키를 넣은 뒤 할 일

1. 아래 문구를 [처리방침](privacy-policy.md)·[약관](terms.md)에 넣고 [legal-info.json](legal-info.json)의 시행일을 켜는 날로 바꾼 뒤 `node scripts/legal-pages.mjs`를 실행합니다. 처리방침 13절에 따라 회원에게 알리는 기간도 확인합니다.
2. Worker 변수 `OAUTH_PROVIDERS=google`을 넣어 배포하고 운영 검사에서 구글 항목이 통과하는지 봅니다.
3. 실제 구글 계정으로 새 가입(동의·닉네임), 취소, 재로그인, 같은 이메일의 기존 회원 연결, 탈퇴 재인증을 확인합니다. [QA-135-TC05](acceptance.md#qa-135)

## 켤 때 넣을 문구

처리방침 2절 표에 추가:

> | 구글 로그인(선택한 경우) | 구글이 전달하는 이메일 주소와 인증 여부, 이름, 프로필 사진 주소, 구글 계정 고유 ID. 비밀번호는 받지 않습니다. 이름과 프로필 사진은 인증 서비스에 함께 저장되지만 서비스 화면에 쓰거나 다른 이용자에게 보여 주지 않습니다 | 구글 로그인을 쓸 때 |

처리방침 2절 ‘가입 조건과 동의 확인’의 “(가입 시각과 함께 보관)”은 “과 동의 시각(이메일 가입은 가입 시각)”으로 바꿉니다.

처리방침 5절 로그인 계정 항목:

> 로그인 계정(이메일·비밀번호, 구글에서 받은 정보)은 인증 서비스에서 삭제합니다. 구글 계정에 남은 연결은 구글 계정의 '서드 파티 앱 및 서비스' 설정에서 이용자가 직접 끊을 수 있습니다.

처리방침 7절에 추가(구글은 운영자의 일을 맡는 위탁 업체가 아니라 이용자가 직접 로그인하는 곳이라 6절 표에는 넣지 않음):

> - **구글 로그인:** 이용자가 구글 로그인을 누를 때만 구글(Google LLC) 로그인 화면으로 이동합니다. 구글은 이용자가 이 서비스에 로그인한다는 사실과 접속 IP·브라우저 정보를 받으며, 이는 구글의 개인정보 처리방침을 따릅니다. 식사 기록·사진·위치는 구글로 보내지 않습니다.

약관 제4조 1항:

> 만 14세 이상임을 확인하고 이 약관과 개인정보 처리방침에 동의한 뒤 이메일과 비밀번호 또는 구글 계정으로 가입합니다. 이메일로 가입하면 받은 인증 메일로 이메일을 확인하고, 구글 계정으로 가입하면 첫 로그인 화면에서 확인과 동의를 합니다. 닉네임을 정하면 가입이 끝납니다.
