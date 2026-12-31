"""Offline browser checks for docs/ship12-trial.html."""
from pathlib import Path
import json
import os
import tempfile
import unittest

from playwright.sync_api import sync_playwright

PAGE = Path(__file__).resolve().parents[1] / "docs" / "ship12-trial.html"


def answer_current(page):
    title = page.locator("#task-heading").inner_text()
    if "供应单 A" in title:
        expected = {"decision": "buy-c", "facts": ["capacity-c", "time-c", "cert-c"], "action": "place-c"}
    else:
        expected = {"decision": "buy-w", "facts": ["capacity-w", "time-w", "cert-w"], "action": "place-w"}
    for name in ("decision", "action"):
        page.locator(f'input[name="{name}"][value="{expected[name]}"]').check()
    for value in expected["facts"]:
        page.locator(f'input[name="facts"][value="{value}"]').check()


class Ship12TrialPageTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.play = sync_playwright().start()
        cls.browser = cls.play.chromium.launch(headless=True)

    @classmethod
    def tearDownClass(cls):
        cls.browser.close()
        cls.play.stop()

    def open_page(self, width=1280):
        page = self.browser.new_page(viewport={"width": width, "height": 900}, accept_downloads=True)
        page.goto(PAGE.as_uri())
        return page

    def test_complete_counterbalanced_trial_and_anonymous_export(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        conditions, tasks = [], []
        for idx in range(2):
            conditions.append(page.locator("#condition").inner_text())
            tasks.append("A" if "供应单 A" in page.locator("#task-heading").inner_text() else "B")
            page.get_by_role("button", name="记录一次转交").click()
            page.get_by_role("button", name="记录一次转交").click()
            page.get_by_role("button", name="撤回误点").click()
            page.get_by_role("button", name="暂停计时").click()
            before = page.locator("#clock").inner_text()
            page.wait_for_timeout(500)
            self.assertEqual(page.locator("#clock").inner_text(), before)
            page.get_by_role("button", name="继续计时").click()
            page.wait_for_timeout(1100)
            answer_current(page)
            page.get_by_role("button", name="提交本题").click()
        self.assertEqual(set(conditions), {"单会话", "组群协作"})
        self.assertEqual(set(tasks), {"A", "B"})
        self.assertEqual(page.locator(".result-card").count(), 2)
        self.assertEqual(page.locator(".bartext").all_inner_texts(), ["4 / 4", "4 / 4"])
        for line in page.locator(".score-caption").all_inner_texts():
            self.assertIn("完成", line)
            self.assertIn("人工转交 1 次", line)
            self.assertIn("撤回误点 1 次", line)
            self.assertIn("事实错误 0 项", line)
        with page.expect_download() as info:
            page.get_by_role("button", name="下载匿名 JSON").click()
        download = info.value
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / download.suggested_filename
            download.save_as(path)
            data = json.loads(path.read_text())
        self.assertEqual(data["denominatorPerCondition"], 4)
        self.assertEqual(len(data["records"]), 2)
        self.assertTrue(all("score" in row and "status" in row for row in data["records"]))
        self.assertFalse(any(k in row for row in data["records"] for k in ("name", "email", "answer", "response", "text")))
        page.close()

    def test_incomplete_answer_remains_in_denominator(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        page.get_by_role("button", name="提交本题").click()
        answer_current(page)
        page.get_by_role("button", name="提交本题").click()
        self.assertEqual(page.locator(".bartext").count(), 2)
        summaries = page.locator(".score-caption").all_inner_texts()
        self.assertEqual(sum("未完成" in text for text in summaries), 1)
        self.assertTrue(all("/ 4" in text for text in page.locator(".bartext").all_inner_texts()))
        page.close()

    def test_320px_and_keyboard_entry(self):
        page = self.open_page(width=320)
        self.assertLessEqual(page.locator("body").evaluate("el => el.scrollWidth"), 320)
        page.keyboard.press("Tab")
        self.assertEqual(page.evaluate("document.activeElement.className"), "skip")
        page.keyboard.press("Enter")
        self.assertTrue(page.evaluate("document.activeElement.id === 'main'"))
        start = page.get_by_role("button", name="我已阅读，开始试用")
        start.focus()
        page.keyboard.press("Enter")
        self.assertTrue(page.locator("#task-heading").evaluate("el => document.activeElement === el"))
        self.assertLessEqual(page.locator("body").evaluate("el => el.scrollWidth"), 320)
        self.assertEqual(page.locator("fieldset legend").count(), 3)
        self.assertIn(page.locator(".choice input").count(), (13, 14))
        self.assertLessEqual(page.locator("body").evaluate("el => el.scrollWidth"), 320)
        answer_current(page)
        page.get_by_role("button", name="提交本题").click()
        answer_current(page)
        page.get_by_role("button", name="提交本题").click()
        self.assertLessEqual(page.locator("body").evaluate("el => el.scrollWidth"), 320)
        page.close()

    def test_fact_errors_are_separate_from_wrong_recommendations(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        title = page.locator("#task-heading").inner_text()
        wrong_decision = "buy-a" if "供应单 A" in title else "buy-n"
        page.locator(f'input[name="decision"][value="{wrong_decision}"]').check()
        task_id = "A" if "供应单 A" in title else "B"
        if task_id == "A":
            correct_facts = ["capacity-c", "time-c", "cert-c"]
            false_fact = "false-capacity-c"
        else:
            correct_facts = ["capacity-w", "time-w", "cert-w"]
            false_fact = "false-budget-n"
        for value in correct_facts:
            page.locator(f'input[name="facts"][value="{value}"]').check()
        page.locator(f'input[name="facts"][value="{false_fact}"]').check()
        page.locator(f'input[name="action"][value="{"place-c" if task_id == "A" else "place-w"}"]').check()
        page.get_by_role("button", name="提交本题").click()
        answer_current(page)
        page.get_by_role("button", name="提交本题").click()
        summaries = page.locator(".score-caption").all_inner_texts()
        self.assertTrue(any("事实错误 1 项" in text for text in summaries))
        self.assertTrue(any("事实错误 0 项" in text for text in summaries))
        self.assertTrue(any("3 / 4" in text for text in page.locator(".bartext").all_inner_texts()))
        page.close()

    def test_offline_page_has_no_storage_or_network_collection(self):
        source = PAGE.read_text()
        self.assertNotRegex(source, r"(?i)https?://|<script[^>]+src=|<link[^>]+href=|fetch\s*\(|XMLHttpRequest|localStorage|sessionStorage")
        self.assertNotIn("<input type=\"text\"", source)


if __name__ == "__main__":
    unittest.main()
