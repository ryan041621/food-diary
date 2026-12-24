"""QA-136: stored login across reloads, new tabs and browser restarts. All requests are intercepted."""

from re import compile
from shutil import which
from urllib.parse import parse_qs, urlparse

from playwright.sync_api import expect, sync_playwright

from check_recovery_web import go_home, DRAFT, KEY, Diary, click, see
from web_fixture import HEADERS, open_app

SESSION = "food-diary.session"


class Auth:
    """Refresh tokens work once, like the hosted auth server."""

    def __init__(self):
        self.issued = 0
        self.valid = set()
        self.revoked = 0
        self.offline = False

    def tokens(self):
        self.issued += 1
        self.valid.add(f"refresh{self.issued}")
        return {"access_token": f"access{self.issued}", "expires_in": 3600,
                "refresh_token": f"refresh{self.issued}",
                "user": {"id": "alice", "email": "alice@example.invalid",
                         "app_metadata": {"providers": ["email"]}}}

    def serve(self, route, fallback):
        req = route.request
        url = urlparse(req.url)
        if self.offline and url.path == "/auth/v1/token":
            return route.abort("internetdisconnected")
        if req.method == "POST" and url.path == "/auth/v1/token":
            if parse_qs(url.query)["grant_type"] == ["refresh_token"]:
                token = req.post_data_json["refresh_token"]
                if token not in self.valid:
                    return route.fulfill(status=400, json={}, headers=HEADERS)
                self.valid.remove(token)
            return route.fulfill(json=self.tokens(), headers=HEADERS)
        if req.method == "POST" and url.path == "/auth/v1/logout":
            self.revoked += 1
            self.valid.clear()
            return route.fulfill(status=204, headers=HEADERS)
        return fallback(route)


def context(browser, auth, state=None):
    value = browser.new_context(viewport={"width": 390, "height": 860}, locale="ko-KR",
                                service_workers="block", storage_state=state)
    diary = Diary()
    value.route("**/*", lambda route: auth.serve(route, diary.serve))
    return value, diary


def home(page):
    # A restored draft opens the record screen instead of the home.
    expect(page.get_by_role("button", name=compile("홈 바로가기|작성 닫기"))).to_be_visible(timeout=12000)


def signed_out(page):
    expect(page.get_by_role("button", name="로그인", exact=True)).to_be_visible(timeout=12000)


def stored(page, area):
    return page.evaluate(f"key => {area}.getItem(key)", SESSION)


def check_keep(browser):
    auth = Auth()
    first, diary = context(browser, auth)
    page = first.new_page()
    open_app(page)
    signed_out(page)
    page.evaluate("""([key,draft]) => sessionStorage.setItem(key, JSON.stringify({
        ...draft, expires: Date.now() + 3600000}))""", [KEY, DRAFT])
    click(page, "로그인")
    see(page, "저장할 금액 · 12,345원")
    page.on("dialog", lambda dialog: dialog.accept())
    for _ in range(2):
        open_app(page)
        see(page, "저장할 금액 · 12,345원")
    assert "access" not in stored(page, "localStorage") and "@" not in stored(page, "localStorage")
    print("PASS reload keeps the login and the unsaved visit")
    peer = first.new_page()
    open_app(peer)
    home(peer)
    open_app(page)  # the peer renewed the shared token first
    home(page)
    state = first.storage_state()
    print("PASS new tab shares the login and its latest token")

    second, _ = context(browser, auth, state)
    reopened = second.new_page()
    auth.offline = True
    open_app(reopened)
    see(reopened, "연결을 확인하고 다시 시도해 주세요.")
    auth.offline = False
    click(reopened, "다시 시도")
    home(reopened)
    second.close()
    print("PASS restarted browser, offline first and then retried")

    # The restarted copy renewed the token, so this context must sign in again.
    open_app(page)
    signed_out(page)
    see(page, "로그인이 만료되었어요.")
    click(page, "로그인")
    home(page)
    open_app(peer)
    home(peer)
    go_home(page)
    page.mouse.move(150, 540)
    page.mouse.wheel(0, 850)
    page.wait_for_timeout(600)
    click(page, "로그아웃")
    for tab in (page, peer):
        signed_out(tab)
        assert stored(tab, "localStorage") is None and stored(tab, "sessionStorage") is None
        open_app(tab)
        signed_out(tab)
    assert auth.revoked == 1
    assert not diary.errors, diary.errors
    first.close()
    print("PASS expired login asks again, sign-out ends both tabs and the server login")


def check_tab_only(browser):
    auth = Auth()
    shared, _ = context(browser, auth)
    page = shared.new_page()
    open_app(page)
    page.get_by_role("checkbox", name="로그인 상태 유지하기").click(force=True)
    see(page, "이 탭을 닫으면 다시 로그인해요")
    click(page, "로그인")
    home(page)
    open_app(page)
    home(page)
    assert stored(page, "localStorage") is None
    other = shared.new_page()
    open_app(other)
    signed_out(other)
    see(other, "이 탭을 닫으면 다시 로그인해요")
    shared.close()
    print("PASS unchecked login lasts for this tab only")


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=which("chromium"),
                                     args=["--enable-unsafe-swiftshader"])
        check_keep(browser)
        check_tab_only(browser)
        browser.close()
