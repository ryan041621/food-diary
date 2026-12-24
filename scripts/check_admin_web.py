"""QA-105 / QA-107. Run a local web build with synthetic accounts, no network."""

from shutil import which
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright

from web_fixture import HEADERS, WEB, open_app, serve_asset


def check(browser, width, role):
    page = browser.new_page(viewport={"width": width, "height": 780},
                            locale="ko-KR", service_workers="block")
    page.set_default_timeout(15000)
    errors = []
    page.on("pageerror", lambda _: errors.append("runtime error"))
    menu_reads = 0
    responses = {
        "/visit-check/config": {"project": "https://mock.supabase.co",
                                "key": "sb_publishable_test"},
        "/auth/v1/token": {"access_token": "fixture"},
        "/v1/me": {"id": "member", "nickname": "fixture", "moderationRole": role},
        "/v1/visits": {"items": []},
        "/v1/me/progress": {},
        "/v1/admin/pending": {},
        "/v1/me/favorites": {"ids": [], "details": {}},
    }

    def serve(route):
        nonlocal menu_reads
        req = route.request
        url = urlparse(req.url)
        if req.method == "OPTIONS":
            return route.fulfill(status=204, headers=HEADERS)
        if url.path == "/v1/admin/menus" and req.method == "GET":
            menu_reads += 1
            if menu_reads > 1:
                return route.fulfill(status=403, json={"message": "권한이 변경됐어요."})
            return route.fulfill(json={"items": [{
                "id": "mock", "name": "FixtureMenu", "storeName": "Cafe",
                "address": "Street", "boardIds": [], "agreements": 0, "disagreements": 0
            }]})
        if url.path in responses:
            return route.fulfill(json=responses[url.path], headers=HEADERS)
        if url.path.startswith("/v1/"):
            errors.append(f"unexpected API call {url.path}")
            return route.fulfill(status=404, json={})
        return serve_asset(route, url)

    page.route("**/*", serve)
    open_app(page)

    def button(label):
        return page.get_by_role("button", name=label, exact=True)

    button("로그인").click(force=True)
    expect(button("홈 바로가기")).to_be_visible()
    if role is None:
        expect(button("관리 도구")).to_have_count(0)
    else:
        button("관리 도구").click(force=True)
        if role == "auditor":
            expect(button("신고 감사")).to_be_visible()
            expect(button("메뉴 제안 검토")).to_have_count(0)
            expect(button("재방문 심사")).to_have_count(0)
        else:
            button("메뉴 제안 검토").click(force=True)
            item = page.get_by_text("FixtureMenu", exact=False)
            expect(item).to_be_visible()
            button("대기 목록 새로고침").click(force=True)
            expect(page.get_by_text("권한이 변경됐어요.")).to_be_visible()
            expect(item).to_have_count(0)
    assert menu_reads == (2 if role == "moderator" else 0)
    assert not errors, errors
    print(f"PASS {width}px {role or 'member'}")
    page.close()


if __name__ == "__main__":
    if not (WEB / "main.dart.js").is_file():
        raise SystemExit("Build app/ with flutter build web before running this check.")
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=which("chromium"),
                                     args=["--enable-unsafe-swiftshader"])
        for screen, account in [(360, "moderator"), (390, "auditor"), (320, None)]:
            check(browser, screen, account)
        browser.close()
