"""QA-108: synthetic accounts in same-origin tabs. All requests are intercepted."""

from hashlib import sha256
from shutil import which
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright

from check_recovery_web import DRAFT, KEY, Diary, click, go_home, see
from web_fixture import open_app

BOB = "food-diary.stores." + sha256(b"bob").hexdigest() + ".visit"


class Tab(Diary):
    def __init__(self, context, member):
        super().__init__()
        self.member = member
        self.withdrawals = 0
        self.responses["/v1/me/withdrawal-challenge"] = {"challenge": "test"}
        self.page = context.new_page()
        self.page.route("**/*", self.serve)
        self.page.on("pageerror", lambda _: self.errors.append("page error"))

    def serve(self, route):
        req = route.request
        if req.method == "PUT" and urlparse(req.url).path == "/v1/me/withdrawal":
            self.withdrawals += 1
            return route.fulfill(status=202, json={"status": "processing"})
        return super().serve(route)

    def seed(self):
        self.page.evaluate("""([key,other,draft]) => {
            for (const id of [key,other]) sessionStorage.setItem(id, JSON.stringify({
                ...draft, amount: id === key ? '12345' : '9876', expires: Date.now()+3600000
            }));
        }""", [KEY, BOB, DRAFT])

    def start(self):
        page = self.page
        open_app(page)
        self.seed()
        click(page, "로그인")
        see(page, "12,345원" if self.member == "alice" else "9,876원")

    def leave_record(self):
        go_home(self.page)
        # Closing clears the draft. Put it back to check that ending the login removes it.
        self.seed()

    def draft(self, key):
        return self.page.evaluate("key => sessionStorage.getItem(key)", key)


def scenario(browser, withdraw=False):
    context = browser.new_context(viewport={"width": 390, "height": 860}, locale="ko-KR",
                                  service_workers="block")
    if withdraw:
        # Cover the storage event fallback on browsers without BroadcastChannel.
        context.add_init_script("window.BroadcastChannel = undefined")
    context.add_init_script("localStorage.setItem('food-diary.login-email','alice@example.invalid')")
    source, peer, other = (Tab(context, name) for name in ("alice", "alice", "bob"))
    try:
        for tab in [source, peer, other]:
            tab.start()
        peer.leave_record()
        source.leave_record()
        click(peer.page, "홈 바로가기")
        peer.page.get_by_role("menuitem", name="프로필 수정").click(force=True)
        click(peer.page, "회원 탈퇴")
        see(peer.page, "비밀번호로 다시 인증")
        # The camera is a native browser dialog outside Flutter's navigator.
        # Use only generated pixels and never call the real media device.
        if not withdraw:
            peer.page.evaluate("""() => {
                navigator.mediaDevices.getUserMedia = async () => {
                    const canvas = document.createElement('canvas');
                    const stream = canvas.captureStream(5);
                    window.track = stream.getVideoTracks()[0];
                    return stream;
                };
                window.captureMeal();
            }""")
            peer.page.wait_for_function("window.track?.readyState === 'live'")
            expect(peer.page.locator("dialog[open]")).to_have_count(1)
        page = source.page
        page.bring_to_front()
        if withdraw:
            click(page, "홈 바로가기")
            page.get_by_role("menuitem", name="프로필 수정").click(force=True)
            click(page, "회원 탈퇴")
            see(page, "비밀번호로 다시 인증")
            page.wait_for_timeout(850)
            click(page, "취소")
            see(page, "프로필 저장")
            page.wait_for_timeout(700)
            assert peer.draft(KEY) and source.withdrawals == 0
            see(peer.page, "비밀번호로 다시 인증")
            print("PASS cancellation leaves sibling session open")
            click(page, "회원 탈퇴")
            see(page, "비밀번호로 다시 인증")
            page.wait_for_timeout(800)
            click(page, "비밀번호로 다시 인증")
            see(page, "회원 탈퇴 확정")
            page.wait_for_timeout(600)
            page.get_by_role("textbox", name="탈퇴 확인").click(force=True)
            page.wait_for_timeout(550)
            expect(page.locator("input:focus, textarea:focus")).to_have_count(1)
            page.keyboard.insert_text("탈퇴")
            page.wait_for_timeout(650)
            click(page, "회원 탈퇴 확정")
        else:
            page.mouse.move(150, 540)
            page.mouse.wheel(0, 850)
            page.wait_for_timeout(600)
            click(page, "로그아웃")
        expect(page.get_by_role("button", name="로그인", exact=True)).to_be_visible()
        assert source.withdrawals == int(withdraw)
        assert source.draft(KEY) is None
        print("PASS explicit end in source tab")
        expect(peer.page.get_by_role("button", name="로그인", exact=True)).to_be_visible()
        for tab in (peer, source, other):
            assert tab.draft(KEY) is None and tab.draft(BOB)
            assert not tab.errors, tab.errors
        assert "탈퇴" not in peer.page.locator("body").aria_snapshot()
        if not withdraw:
            expect(peer.page.locator("dialog")).to_have_count(0)
            assert peer.page.evaluate("track.readyState") == "ended"
        assert page.evaluate("localStorage.getItem('food-diary.session-end.v1')") is None
        if withdraw:
            assert page.evaluate("localStorage.getItem('food-diary.login-email')") is None
        see(other.page, "9,876원")
        print("PASS peer signed out, unrelated account retained:", "withdraw" if withdraw else "logout")
    finally:
        context.close()


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=which("chromium"),
                                     args=["--enable-unsafe-swiftshader"])
        scenario(browser, withdraw=True)
        scenario(browser)
        browser.close()
