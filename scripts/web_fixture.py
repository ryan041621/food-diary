"""Serve a Flutter release build solely from disk for Playwright checks."""

import mimetypes
from pathlib import Path


WEB = Path(__file__).resolve().parents[1] / "app/build/web"
HEADERS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "*",
    "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
}


def serve_asset(route, url):
    if url.hostname == "localhost":
        path = WEB / (url.path.lstrip("/") or "index.html")
    elif url.hostname == "www.gstatic.com" and "/flutter-canvaskit/" in url.path:
        variant = "chromium" if "/chromium/" in url.path else ""
        path = WEB / "canvaskit" / variant / Path(url.path).name
    else:
        return route.abort()
    if not path.resolve().is_relative_to(WEB) or not path.is_file():
        return route.fulfill(status=404)
    mime = mimetypes.guess_type(path)[0] or "application/octet-stream"
    return route.fulfill(path=path, headers={**HEADERS, "Content-Type": mime})


def open_app(page):
    page.goto("http://localhost:9001/")
    page.wait_for_selector("flutter-view", state="attached", timeout=30000)
    page.locator("flt-semantics-placeholder").evaluate("(el) => el.click()", timeout=60000)
