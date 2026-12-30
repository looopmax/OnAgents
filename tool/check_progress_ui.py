"""Optional, isolated browser checks for the offline progress guide.

Requires Playwright and Chromium. Only an in-memory document and loopback
are used. No signed-in browser, real checklist, OAuth or account data.
"""
import json
import re
import shutil
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from build_progress import render


def check(browser, document: str, origin: str, width: int, offline: bool):
    context = browser.new_context(viewport={"width": width, "height": 900})
    try:
        page = context.new_page()
        page.set_default_timeout(9000)
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        if offline:
            # Opaque origin with localStorage unavailable. No web server,
            # shared storage or opener is needed for the in-page checklist.
            page.set_content(document)
        else:
            page.goto(origin)
        data = json.loads(page.locator('#task-index').text_content())
        tasks = data["tasks"]
        done = sum(item[2] == "done" for item in tasks)
        stage = [item for item in tasks if item[1] == "1"]
        complete = sum(item[2] == "done" for item in stage)
        key = next(item[0] for item in stage if item[2] != "done")
        row = f'.task[data-id="{key}"]'
        amount = page.locator('.totals a[data-filter="state-done"] b')
        official = f"{done} / {len(tasks)}"
        mine = f"{done + 1} / {len(tasks)}"
        expect(amount).to_have_text(official)
        expect(page.locator('#record')).to_be_hidden()
        latest = page.locator('#latest')
        latest.click()
        expect(page.locator(latest.get_attribute('href'))).to_be_visible()
        page.locator('#home').click()
        expect(page.locator('#stage-1')).to_be_visible()

        def show(locator):
            if offline:
                locator.click()
                expect(page.locator('#task-dialog')).to_be_visible()
                return page.frame_locator('#guide-tasks')
            with page.expect_popup() as opened:
                locator.click()
            opened.value.on("pageerror", lambda error: errors.append(str(error)))
            return opened.value

        def close(checklist):
            if offline:
                page.locator('#task-dialog button').click()
            else:
                checklist.close()

        link = page.locator('#stage-1 .stage-tasks')
        sheet = show(link)
        expect(sheet.locator('select#stage')).to_have_value("1")
        expect(sheet.locator('.task:visible')).to_have_count(len(stage) - complete)
        sheet.locator(row + ' input').check()
        expect(amount).to_have_text(mine)
        expect(link.locator('span')).to_have_text(f"已勾选 {complete + 1} / {len(stage)} 项")
        with page.expect_download() if offline else sheet.expect_download() as export:
            sheet.locator('#save').click()
        copy = Path(export.value.path()).read_text(encoding="utf-8")
        assert re.search(r'data-id="' + key + r'"[^>]+data-view="done"', copy)
        assert data["edition"] != re.search(r'data-edition="([^"]+)"', copy)[1]
        close(sheet)
        toggle = page.locator('#record button')
        toggle.click()
        expect(amount).to_have_text(official)
        published = show(link)
        expect(published.locator('.task:visible')).to_have_count(len(stage) - complete)
        expect(published.locator(row + ' input')).to_be_disabled()
        expect(published.locator(row + ' input')).not_to_be_checked()
        close(published)
        released = show(amount)
        expect(released.locator('.task:visible')).to_have_count(done)
        expect(released.locator('#save')).to_be_hidden()
        released.locator('#mine').click()
        expect(released.locator(row + ' input')).to_be_checked()
        expect(released.locator('.task:visible')).to_have_count(done + 1)
        close(released)
        toggle.click()
        expect(amount).to_have_text(mine)
        if not offline:
            page.reload()
            expect(amount).to_have_text(mine)
        assert page.evaluate("document.body.scrollWidth <= innerWidth")
        checked = show(amount)
        expect(checked.locator('.task:visible')).to_have_count(done + 1)
        checked.locator(row + ' input').uncheck()
        close(checked)
        expect(amount).to_have_text(official)
        expect(page.locator('#record')).to_be_hidden()
        assert not errors, errors
        print("PASS", width, "in-page" if offline else "cross-tab",
              "stage, live counts, export, baseline, reopen and undo")
    finally:
        context.close()


def main():
    document = render()
    blob = document.encode()

    class Guide(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != '/':
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html;charset=utf-8")
            self.send_header("Content-Length", str(len(blob)))
            self.end_headers()
            self.wfile.write(blob)

        def log_message(self, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Guide) as server:
        origin = f"http://127.0.0.1:{server.server_port}/"
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            with sync_playwright() as driver:
                browser = driver.chromium.launch(executable_path=shutil.which("chromium"))
                for width in (1380, 390):
                    for offline in (True, False):
                        check(browser, document, origin, width, offline)
                browser.close()
        finally:
            server.shutdown()
            worker.join()


if __name__ == "__main__":
    main()
