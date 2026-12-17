"""UI-050/051: verify a real browser history stack with local fixtures only."""

from shutil import which

from playwright.sync_api import sync_playwright

from check_recovery_web import Diary, click, login, see


def back(page):
    page.go_back(wait_until="commit", timeout=5000)
    page.wait_for_timeout(650)


def check(browser):
    page = browser.new_page(viewport={"width": 390, "height": 844}, locale="ko-KR",
                            service_workers="block")
    diary = Diary()
    diary.responses["/visit-check/config"]["naverEnabled"] = True
    diary.responses["/v1/search"] = {"stores": []}
    diary.responses["/v1/search/naver"] = {"items": [
        {"title": "Cafe A", "address": "Alpha"},
        {"title": "Cafe B", "roadAddress": "User Road", "address": "Beta"}]}
    previous = "http://localhost:9001/previous"
    page.on("pageerror", lambda _: diary.errors.append("page error"))
    page.route("**/*", diary.serve)
    page.route(previous, lambda route: route.fulfill(body="previous", content_type="text/html"))
    page.goto(previous)
    login(page)
    home = page.url
    back(page)
    see(page, "푸드다이어리를 나갈까요?")
    click(page, "계속 사용")
    see(page, "프로필 수정")
    click(page, "즐겨찾기")
    see(page, "즐겨찾기에 추가해 보세요")
    back(page)
    see(page, "프로필 수정")
    click(page, "방문 달력")
    see(page, "목록 검색")
    back(page)
    see(page, "프로필 수정")
    click(page, "기록하기")
    page.wait_for_timeout(650)
    field = page.get_by_role("textbox", name="식당 이름, 주소, 메뉴 또는 가격")
    field.click(force=True, timeout=4000)
    page.keyboard.insert_text("Cafe")
    page.keyboard.press("Enter")
    see(page, "네이버 지역 검색에서 따로 보기")
    click(page, "네이버 지역 검색에서 따로 보기")
    see(page, "Cafe B")
    back(page)
    see(page, "네이버 지역 검색에서 따로 보기")
    click(page, "네이버 지역 검색에서 따로 보기")
    see(page, "Cafe B")
    page.get_by_role("button", name="새 식당 등록", exact=True).last.click(force=True)
    see(page, "네이버 지역 검색 · 선택한 식당")
    see(page, "User Road")
    snapshot = page.locator("body").aria_snapshot()
    assert "Cafe B" in snapshot and "Cafe A" not in snapshot and "Beta" not in snapshot
    back(page)
    see(page, "식당 등록을 취소할까요?")
    click(page, "계속 작성")
    see(page, "User Road")
    back(page)
    click(page, "등록 취소")
    page.wait_for_timeout(700)
    assert "User Road" not in page.locator("body").aria_snapshot()
    assert page.url == home and len(page.context.pages) == 1
    back(page)
    click(page, "나가기")
    page.wait_for_url(previous, timeout=5000)
    assert not diary.errors and not diary.visits, diary.errors
    page.close()

    # A fresh tab may have no previous site. Returning to a nested screen
    # must still work after dismissing the exit prompt.
    page = browser.new_page(viewport={"width": 360, "height": 800}, locale="ko-KR",
                            service_workers="block")
    page.route("**/*", diary.serve)
    login(page)
    back(page)
    see(page, "푸드다이어리를 나갈까요?")
    back(page)
    see(page, "프로필 수정")
    click(page, "방문 달력")
    see(page, "목록 검색")
    back(page)
    see(page, "프로필 수정")
    assert not diary.errors, diary.errors
    page.close()


if __name__ == "__main__":
    with sync_playwright() as play:
        browser = play.chromium.launch(executable_path=which("chromium"),
                                      args=["--no-sandbox", "--enable-unsafe-swiftshader"])
        check(browser)
        browser.close()
    print("UI-050/051 mobile registration and browser history passed")
