"""QA-107/108. Mobile-width Flutter web, synthetic users, offline API and camera."""

from base64 import b64decode
from datetime import datetime, timedelta, timezone
from hashlib import sha256
from re import compile
from shutil import which
from time import monotonic
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright

from web_fixture import HEADERS, open_app, serve_asset

TODAY = datetime.now(timezone(timedelta(hours=9))).date().isoformat()
STORE = {"id": "cafe", "name": "FixtureCafe", "address": "Test Street"}
KEY = "food-diary.stores." + sha256(b"alice").hexdigest() + ".visit"
DRAFT = {"store": STORE, "date": TODAY, "amount": "12345", "retry": None}
CAPTURE = "위치 사용에 동의하고 촬영"


class Diary:
    def __init__(self):
        self.member = "alice"
        self.errors = []
        self.visits = []
        self.reviews = []
        self.uploads = []
        self.responses = {
            "/visit-check/config": {"project": "https://mock.supabase.co",
                                    "key": "sb_publishable_test", "reviewsEnabled": True,
                                    "photoPilot": True},
            "/auth/v1/token": {"access_token": "fixture"},
            "/v1/me/progress": {},
            "/v1/me/favorites": {"ids": [], "details": {}},
            "/v1/visits/v1/reviews": {"items": [], "gpsStatus": "ready", "verification": "general"},
            "/v1/stores/cafe/menus": {"menus": [{"id": "soup", "name": "FixtureSoup"}]},
            "/v1/visits/v1/capture-token": {"token": "test-ticket"},
        }

    def serve(self, route):
        req = route.request
        url = urlparse(req.url)
        path = url.path

        def send(value):
            return route.fulfill(json=value, headers=HEADERS)

        if req.method == "OPTIONS":
            return route.fulfill(status=204, headers=HEADERS)
        if path == "/v1/me":
            return send({"id": self.member, "nickname": self.member})
        if path == "/v1/visits" and req.method == "GET":
            return send({"items": [self.responses["/v1/visits/v1"]]
                         if self.visits and self.member == "alice" else []})
        if req.method == "POST" and path in ("/v1/visits", "/v1/reviews"):
            calls = self.visits if path == "/v1/visits" else self.reviews
            calls.append((req.headers.get("idempotency-key"), req.post_data_json))
            if calls is self.visits:
                self.responses["/v1/visits/v1"] = {
                    **calls[0][1], "id": "v1", "storeName": STORE["name"]}
            # The server committed, but the first response did not reach the UI.
            if len(calls) == 1:
                return route.abort("connectionreset")
            return send({"id": "v1"} if calls is self.visits else {"id": "r1", "xpGranted": 40})
        if req.method == "PUT" and path.startswith("/v1/food-photos/"):
            self.uploads.append((path, sha256(req.post_data_buffer).digest()))
            return send({})
        if path in self.responses:
            return send(self.responses[path])
        if path.startswith("/v1/"):
            self.errors.append((req.method, path))
            return route.fulfill(status=404, json={})
        return serve_asset(route, url)


def click(page, name):
    button = page.get_by_role("button", name=name, exact=True)
    page.wait_for_timeout(350)
    if not button.count():
        page.mouse.move(180, 430)
        for _ in range(5):
            page.mouse.wheel(0, 260)
            page.wait_for_timeout(380)
            if button.count():
                break
    expect(button).to_be_enabled(timeout=6000)
    button.click(force=True)


def see(page, text):
    deadline = monotonic() + 10
    while text not in page.locator("body").aria_snapshot():
        if monotonic() > deadline:
            raise AssertionError(f"Missing {text}")
        page.wait_for_timeout(120)


def go_home(page):
    # A restored draft opens the record screen, where the home menu is hidden.
    page.wait_for_timeout(350)
    if page.get_by_role("button", name="작성 닫기").count():
        click(page, "작성 닫기")
    expect(page.get_by_role("button", name="홈 바로가기")).to_be_visible(timeout=6000)


def login(page):
    open_app(page)
    click(page, "로그인")
    # A restored draft opens the record screen instead of the home.
    expect(page.get_by_role("button", name=compile("홈 바로가기|작성 닫기"))).to_be_visible(timeout=12000)


def check_recovery(browser):
    page = browser.new_page(viewport={"width": 360, "height": 800}, locale="ko-KR",
                            service_workers="block")
    diary = Diary()
    page.on("pageerror", lambda _: diary.errors.append("page error"))
    page.route("**/*", diary.serve)
    page.add_init_script("""
        window.calls = [];
        navigator.mediaDevices.getUserMedia = async () => {
          calls.push('camera');
          if (!window.cameraEnabled) throw new DOMException('denied', 'NotAllowedError');
          const canvas = document.createElement('canvas');
          canvas.width = canvas.height = 200;
          const stream = canvas.captureStream(5);
          canvas.getContext('2d').fillRect(0, 0, 160, 130);
          window.track = stream.getVideoTracks()[0];
          return stream;
        };
        navigator.geolocation.getCurrentPosition = (_, fail) => {
          calls.push('location');
          fail({code: 1});
        };
    """)
    try:
        open_app(page)
        page.evaluate("""([key,draft]) => sessionStorage.setItem(key, JSON.stringify({
            ...draft, expires: Date.now() + 3600000
        }))""", [KEY, DRAFT])
        click(page, "로그인")
        see(page, "저장할 금액 · 12,345원")
        click(page, "방문만 저장")
        see(page, "연결을 확인하고 다시 시도해 주세요.")
        assert diary.visits[0][1] == {"storeId": "cafe", "recordedDate": TODAY, "paidKrw": 12345}
        assert diary.visits[0][0] and page.evaluate(
            "key => JSON.parse(sessionStorage.getItem(key)).retry", KEY) == diary.visits[0][0]
        print("PASS lost visit response retains payment and retry key")
        diary.member = "bob"
        login(page)
        snapshot = page.locator("body").aria_snapshot()
        assert "bob님" in snapshot and "FixtureCafe" not in snapshot and "12,345" not in snapshot
        assert page.get_by_role("button", name="방문만 저장").count() == 0
        diary.member = "alice"
        login(page)
        see(page, "저장할 금액 · 12,345원")
        click(page, "방문만 저장")
        see(page, "방문을 저장했습니다.")
        assert diary.visits == [diary.visits[0]] * 2
        assert page.evaluate("key => sessionStorage.getItem(key)", KEY) is None
        print("PASS account isolation, same-tab login and idempotent visit retry")
        click(page, "사진과 리뷰 남기기")
        see(page, "FixtureSoup")
        page.get_by_role("checkbox", name="FixtureSoup").click(force=True)
        click(page, "4점")
        see(page, "4점 · 맛있어요")
        assert page.evaluate("calls") == []
        click(page, CAPTURE)
        see(page, "촬영할 수 없어요.")
        assert page.evaluate("calls") == ["camera"]
        assert page.locator("dialog").count() == 0
        assert not diary.uploads
        # Exercise the real web file picker with a synthetic PNG, then remove it.
        image = page.evaluate("document.createElement('canvas').toDataURL().split(',')[1]")
        with page.expect_file_chooser() as picker:
            click(page, "음식 사진 1장 선택")
        picker.value.set_files({"name": "meal.png", "mimeType": "image/png",
                                "buffer": b64decode(image)})
        see(page, "첨부 완료")
        assert page.evaluate("calls") == ["camera"]
        assert not diary.uploads
        click(page, "첨부 취소")
        see(page, "음식 사진 1장 선택")
        print("PASS camera denied, manual photo selection and removal without GPS or upload")
        page.evaluate("window.cameraEnabled = true")
        click(page, CAPTURE)
        page.get_by_role("dialog").get_by_role("button", name="촬영").click()
        see(page, "위치 권한이 꺼져 있어")
        assert page.evaluate("calls") == ["camera", "camera", "location"]
        assert page.evaluate("track.readyState") == "ended"
        assert not diary.uploads
        print("PASS location denied, photo retained and camera stopped")
        click(page, "비공개 리뷰 저장")
        see(page, "연결을 확인하고 다시 시도해 주세요.")
        click(page, "비공개 리뷰 저장")
        see(page, "리뷰 저장 완료")
        assert diary.reviews[0][0] and diary.reviews == [diary.reviews[0]] * 2
        path, digest = diary.uploads[0]
        assert len(diary.uploads) in (1, 2)
        assert all(item == (path, digest) for item in diary.uploads)
        assert diary.reviews[0][1] == {
            "visitId": "v1", "menuId": "soup", "stars": 4, "visibility": "private",
            "body": "", "foodUploadId": path.split("/")[-1],
        }
        assert not diary.errors, diary.errors
        print("PASS private review retry with identical upload, payload and key, no GPS")
    except Exception:
        print("Recovery fixture errors:", diary.errors)
        raise
    finally:
        page.close()


def check_storage(browser):
    page = browser.new_page(viewport={"width": 390, "height": 800}, locale="ko-KR",
                            service_workers="block")
    diary = Diary()
    page.route("**/*", diary.serve)
    page.on("pageerror", lambda _: diary.errors.append("page error"))
    try:
        open_app(page)
        page.evaluate("""([key,draft]) => {
            localStorage.setItem('food-diary.login-email', 'alice@example.invalid');
            sessionStorage.setItem(key, JSON.stringify({...draft, expires: Date.now()+3600000}));
        }""", [KEY, DRAFT])
        open_app(page)
        remember = page.get_by_role("checkbox", name="이 기기에 이메일 기억하기")
        expect(remember).to_be_checked()
        remember.click(force=True)
        expect(remember).not_to_be_checked()
        assert page.evaluate("localStorage.getItem('food-diary.login-email')") is None
        # Existing tab can read the draft but a quota error prevents any new write.
        page.evaluate("""() => {
            Storage.prototype.setItem = () => { throw new DOMException('full', 'QuotaExceededError') };
        }""")
        click(page, "로그인")
        see(page, "임시저장 실패")
        see(page, "저장할 금액 · 12,345원")
        click(page, "방문만 저장")
        see(page, "연결을 확인하고 다시 시도해 주세요.")
        click(page, "방문만 저장")
        see(page, "방문을 저장했습니다.")
        assert diary.visits[0][0] and diary.visits == [diary.visits[0]] * 2
        assert page.evaluate("key => sessionStorage.getItem(key)", KEY) is None
        assert page.evaluate("localStorage.getItem('food-diary.login-email')") is None
        print("PASS email opt-out, quota error warning, retry and draft cleanup")
        open_app(page)
        expect(remember).not_to_be_checked()
        page.evaluate("""([key,draft]) => sessionStorage.setItem(key, JSON.stringify({
            ...draft, expires: Date.now() - 1000
        }))""", [KEY, DRAFT])
        click(page, "로그인")
        see(page, "alice님")
        assert page.evaluate("key => sessionStorage.getItem(key)", KEY) is None
        assert "방문을 복원했어요" not in page.locator("body").aria_snapshot()
        print("PASS expired draft discarded on read")
        page.add_init_script("""
            for (const key of ['localStorage','sessionStorage']) {
                Object.defineProperty(window, key, {get() {
                    throw new DOMException('denied', 'SecurityError');
                }});
            }
        """)
        diary.member = "bob"
        login(page)
        snapshot = page.locator("body").aria_snapshot()
        assert "FixtureCafe" not in snapshot and "alice" not in snapshot
        assert not diary.errors, diary.errors
        print("PASS login with browser storage blocked")
    except Exception:
        print("Storage fixture errors:", diary.errors)
        raise
    finally:
        page.close()


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=which("chromium"),
                                     args=["--enable-unsafe-swiftshader"])
        check_storage(browser)
        check_recovery(browser)
        browser.close()
