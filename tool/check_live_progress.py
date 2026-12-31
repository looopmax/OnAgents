"""Local dashboard verification. Run uv run --with playwright tool/check_live_progress.py [port]."""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
from playwright.sync_api import expect, sync_playwright


def check(browser, origin, screenshot):
    context = browser.new_context(viewport={"width": 1280, "height": 920})
    errors = []
    try:
        page = context.new_page()
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.set_default_timeout(12000)
        page.goto(origin)
        expect(page.locator("#chart polyline")).to_have_count(3)
        expect(page.locator("#soak")).to_be_visible()
        status = context.request.get(origin + "status.json")
        assert status.status == 200 and status.headers.get("cache-control") == "no-store"
        assert "connect-src 'self'" in status.headers["content-security-policy"]
        assert context.request.post(origin + "status.json").status == 405
        assert context.request.get(origin + "dist/live-state.json").status == 404
        assert context.request.get(origin + "docs/host-soak.json").status == 404
        assert context.request.get(origin, headers={"Host": "unrelated.invalid"}).status == 403
        data = status.json()
        totals = data["totals"]
        expect(page.locator("#numbers")).to_contain_text("已完成 " + str(totals["done"]))
        expect(page.locator("#numbers")).to_contain_text("暂缓 " + str(totals.get("hold", 0)))
        passed = sum(row[1] in ("已通过", "实测通过") for row in data["checks"])
        expect(page.locator("#wave")).to_have_text(f"{passed} / {len(data['checks'])} 已通过")
        expect(page.locator("#traffic")).to_contain_text(str(data["soak"]["turns"]))
        expect(page.locator("#teams .row")).to_have_count(len(data["teams"]))
        if screenshot:
            page.screenshot(path=screenshot, full_page=True)
        for width in (1280, 768, 390, 320):
            page.set_viewport_size({"width": width, "height": 850})
            assert page.evaluate("document.body.scrollWidth <= window.innerWidth"), width
        # Try losing the service, then reconnect with an old snapshot.
        page.route("**/status.json", lambda route: route.abort())
        expect(page.locator("#live")).to_contain_text("已断开", timeout=10000)
        expect(page.locator("#chart polyline")).to_have_count(3)
        page.unroute("**/status.json")
        sample = [[label, label, ""] for label in ("实测通过", "本机通过", "部分验证", "已通过")]
        page.route("**/status.json", lambda route: route.fulfill(json={**data, "live": False, "checks": sample}))
        expect(page.locator("#live")).to_contain_text("快照", timeout=10000)
        expect(page.locator("#wave")).to_have_text("2 / 4 已通过")
        expect(page.locator("#checks .tag.wait")).to_have_count(2)
        page.unroute("**/status.json")
        page.set_viewport_size({"width": 1280, "height": 860})
        page.goto(origin + "todo.html")
        todo = page.locator(".task[data-base=verify]")
        original, untouched = [todo.nth(i).get_attribute("data-id") for i in range(2)]
        first = page.locator(f'.task[data-id="{original}"]')
        second = page.locator(f'.task[data-id="{untouched}"]')
        page.locator("[data-state=all]").click()
        first.locator("input").check()
        second.locator("summary").click()
        changed = context.request.get(origin + "todo.html").text()
        pattern = f'(<article class="task" data-id="{untouched}".*?</article>)'
        def newer(match):
            return (match[1].replace('data-base="verify"', 'data-base="done"')
                    .replace('data-label="待验证"', 'data-label="已完成"')
                    .replace('<input ', '<input checked ', 1)
                    .replace('<b>验收</b>', '<b>验收</b>本地热更新验证'))
        changed = re.sub(pattern, newer, changed, flags=re.S)
        changed = re.sub(r'data-local-revision="[^"]+"', 'data-local-revision="new"', changed)
        # Simulate a new baseline without modifying files or the user's marks.
        page.route("**/todo.html", lambda route: route.fulfill(content_type="text/html", body=changed))
        page.route("**/status.json", lambda route: route.fulfill(json={**data, "revision":"new"}))
        expect(second.locator(".detail")).to_contain_text("本地热更新验证",timeout=10000)
        expect(second.locator("input")).to_be_checked()
        expect(first.locator("input")).to_be_checked()
        expect(second.locator("details")).to_have_attribute("open", "")
        expect(page.locator("[data-state=all]")).to_have_attribute("aria-pressed", "true")
        page.reload()
        expect(first.locator("input")).to_be_checked()
        expect(second.locator("input")).to_be_checked()
        page.unroute("**/todo.html")
        page.unroute("**/status.json")
        page.goto(origin)
        expect(page.locator(".evidence a")).to_have_count(5)
        page.locator('.evidence a[href="/ship12-trial.html"]').click()
        expect(page.locator("#welcome")).to_be_visible()
        page.locator("#start").click()
        expect(page.locator("#task-heading")).to_be_visible()
        expect(page.locator("#handoff-count")).to_have_text("0")
        page.locator("#handoff").click()
        expect(page.locator("#handoff-count")).to_have_text("1")
        page.locator("#undo-handoff").click()
        expect(page.locator("#handoff-count")).to_have_text("0")
        page.go_back()
        page.locator('.evidence a[href$="#stage-1"]').click()
        expect(page.locator("#stage-1")).to_be_visible()
        expect(page.locator("#stage-1 figure:visible img")).to_have_count(1)
        expect(page.locator("#rollout dl")).to_be_hidden()
        page.go_back()
        page.locator('.evidence a[href$="#stage-6"]').click()
        expect(page.locator("#stage-6")).to_be_visible()
        for number in (6, 4, 3, 5, 2, 1):
            stage = page.locator(f"#stage-{number}")
            page.locator(f'a[data-id="{number}"]').click()
            expect(stage).to_be_visible()
            photos = stage.locator("[data-photo]")
            assert photos.count() >= 2
            for index, button in enumerate(photos.all()):
                expect(button).to_have_attribute("data-photo", str(index))
                button.click()
                expect(button).to_have_attribute("aria-pressed", "true")
                shown = stage.locator("figure:visible img")
                expect(shown).to_have_count(1)
                assert shown.evaluate("async img => { await img.decode(); return img.naturalHeight > 0 }")
        page.locator('a[data-id="1"]').click()
        with page.expect_popup() as opened:
            page.locator("#stage-1 .stage-tasks").click()
        expect(opened.value.locator("#stage")).to_have_value("1")
        opened.value.close()
        assert not errors, errors
        print("PASS  four screen widths, chart, disconnect, snapshot, live checklist, local overrides, trial and guide")
    finally:
        context.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", type=int, default=4381, nargs="?")
    parser.add_argument("--screenshot", type=Path)
    args = parser.parse_args()
    executable = shutil.which("chromium") or shutil.which("google-chrome")
    mac = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    with sync_playwright() as driver:
        browser = driver.chromium.launch(executable_path=executable or (str(mac) if mac.exists() else None))
        try:
            check(browser, f"http://127.0.0.1:{args.port}/", args.screenshot)
        finally:
            browser.close()
