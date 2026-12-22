"""QA-132: sign-up consent and legal pages in the release build. No real account is made."""

import sys
from json import loads
from pathlib import Path
from shutil import which
from urllib.parse import urlparse

from playwright.sync_api import sync_playwright

from check_recovery_web import click, see
from web_fixture import HEADERS, open_app, serve_asset

SHOTS = Path(sys.argv[1]) if len(sys.argv) > 1 else None


def shot(page, name):
    if SHOTS:
        page.wait_for_timeout(500)
        page.screenshot(path=SHOTS / f"{name}.png")


def main():
    signups = []

    def serve(route):
        url = urlparse(route.request.url)
        if url.path == "/visit-check/config":
            return route.fulfill(headers=HEADERS, json={
                "project": "https://mock.supabase.co", "key": "sb_publishable_test"})
        if url.path == "/auth/v1/signup":
            if route.request.method == "POST":
                signups.append(loads(route.request.post_data))
            return route.fulfill(headers=HEADERS, json={"id": "fixture"})
        return serve_asset(route, url)

    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=which("chromium"),
                                    args=["--no-sandbox"])
        page = browser.new_page(viewport={"width": 360, "height": 740}, locale="ko-KR",
                                device_scale_factor=2, service_workers="block")
        page.route("**/*", serve)
        open_app(page)
        see(page, "개인정보 처리방침")
        shot(page, "login")
        click(page, "이메일로 회원가입")
        see(page, "만 14세 이상이에요 (필수)")
        for name, value in (("이메일", "new@example.org"), ("비밀번호", "sample-password"),
                            ("비밀번호 확인", "sample-password")):
            page.get_by_label(name, exact=True).click(force=True)
            page.wait_for_timeout(300)
            page.keyboard.type(value)
        click(page, "가입 요청")
        see(page, "이용약관에 동의해 주세요.")
        shot(page, "blocked")
        assert not signups
        click(page, "개인정보 처리방침 보기")
        see(page, "1. 총칙")
        shot(page, "privacy")
        page.go_back(wait_until="commit")
        page.wait_for_timeout(700)
        for label in ("만 14세 이상이에요 (필수)", "이용약관에 동의해요 (필수)", "개인정보 처리방침에 동의해요 (필수)"):
            box = page.get_by_role("checkbox", name=label)
            box.click(force=True)
        shot(page, "checked")
        click(page, "가입 요청")
        see(page, "가입 요청을 보냈어요")
        assert len(signups) == 1
        assert signups[0]["email"] == "new@example.org"
        assert signups[0]["data"]["ageOver14"] is True
        assert signups[0]["data"]["termsVersion"] == signups[0]["data"]["privacyVersion"]
        browser.close()
    print("PASS signup consent")


if __name__ == "__main__":
    main()
