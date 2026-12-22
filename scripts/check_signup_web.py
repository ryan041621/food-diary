"""QA-132·135: consent at email sign-up and first social login in the release build.

No real account is made."""

import sys
from json import dumps, loads
from pathlib import Path
from shutil import which
from time import time
from urllib.parse import urlparse

from playwright.sync_api import sync_playwright

from check_recovery_web import click, see
from web_fixture import HEADERS, open_app, serve_asset

SHOTS = Path(sys.argv[1]) if len(sys.argv) > 1 else None


def shot(page, name):
    if SHOTS:
        page.wait_for_timeout(500)
        page.screenshot(path=SHOTS / f"{name}.png")


CONSENTS = ("만 14세 이상이에요 (필수)", "이용약관에 동의해요 (필수)", "개인정보 처리방침에 동의해요 (필수)")


def social(browser):
    """Return from Google as a new member; the provider and account are mocked."""
    writes = []

    def serve(route):
        url = urlparse(route.request.url)
        method = route.request.method
        body = {
            "/visit-check/config": {"project": "https://mock.supabase.co",
                                    "key": "sb_publishable_test", "providers": ["google"]},
            "/auth/v1/token": {"access_token": "fixture"},
            "/auth/v1/user": {"id": "new", "user_metadata": {"full_name": "Fixture"}},
            "/v1/me": {"id": "new", "nickname": "Fixture"},
            "/v1/me/progress": {},
            "/v1/me/favorites": {"ids": [], "details": {}},
            "/v1/visits": {"items": []},
        }.get(url.path)
        if body is None:
            return serve_asset(route, url)
        if method == "PUT" and url.path in ("/auth/v1/user", "/v1/me"):
            writes.append((url.path, loads(route.request.post_data)))
        if method == "GET" and url.path == "/v1/me":
            return route.fulfill(status=404, headers=HEADERS, json={"code": "PROFILE_REQUIRED"})
        return route.fulfill(headers={**HEADERS, "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS"},
                             json=body)

    page = browser.new_page(viewport={"width": 320, "height": 568}, locale="ko-KR",
                            device_scale_factor=2, service_workers="block")
    page.route("**/*", serve)
    pending = dumps({"provider": "google", "project": "https://mock.supabase.co",
                     "time": int(time() * 1000), "verifier": "a" * 43})
    page.add_init_script(f"sessionStorage.setItem('food-diary.pkce', {dumps(pending)})")
    page.goto("http://localhost:9001/?code=fixture")
    page.wait_for_selector("flutter-view", state="attached", timeout=30000)
    page.locator("flt-semantics-placeholder").evaluate("(el) => el.click()", timeout=60000)
    see(page, CONSENTS[0])
    assert page.url == "http://localhost:9001/"
    shot(page, "social-first")
    page.get_by_label("닉네임 (필수)").click(force=True)
    page.wait_for_timeout(300)
    page.keyboard.type("Fixture")
    click(page, "프로필 저장")
    see(page, "이용약관에 동의해 주세요.")
    shot(page, "social-blocked")
    assert not writes
    for label in CONSENTS:
        page.get_by_role("checkbox", name=label).click(force=True)
    click(page, "프로필 저장")
    see(page, "Fixture님")
    assert [path for path, _ in writes] == ["/auth/v1/user", "/v1/me"]
    assert writes[0][1]["data"]["ageOver14"] is True
    page.close()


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
        for label in CONSENTS:
            box = page.get_by_role("checkbox", name=label)
            box.click(force=True)
        shot(page, "checked")
        click(page, "가입 요청")
        see(page, "가입 요청을 보냈어요")
        assert len(signups) == 1
        assert signups[0]["email"] == "new@example.org"
        assert signups[0]["data"]["ageOver14"] is True
        assert signups[0]["data"]["termsVersion"] == signups[0]["data"]["privacyVersion"]
        social(browser)
        browser.close()
    print("PASS signup and social login consent")


if __name__ == "__main__":
    main()
