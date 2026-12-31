"""Offline browser checks for docs/ship12-trial.html."""

import json
import re
import tempfile
import unittest
from pathlib import Path

from playwright.sync_api import sync_playwright

PAGE = Path(__file__).resolve().parents[1] / "docs" / "ship12-trial.html"


def answer_current(page):
    title = page.locator("#task-heading").inner_text()
    if "供应单 A" in title:
        expected = {
            "decision": "buy-c",
            "facts": ["capacity-c", "time-c", "cert-c"],
            "action": "place-c",
        }
    else:
        expected = {
            "decision": "buy-w",
            "facts": ["capacity-w", "time-w", "cert-w"],
            "action": "place-w",
        }

    for name in ("decision", "action"):
        selector = f'input[name="{name}"][value="{expected[name]}"]'
        page.locator(selector).check()
    for value in expected["facts"]:
        page.locator(f'input[name="facts"][value="{value}"]').check()


def check_all_workflow_steps(page):
    for checkbox in page.locator('input[name="process-step"]').all():
        checkbox.check()


def submit_answer(page):
    page.get_by_role("button", name="提交本题").click()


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
        page = self.browser.new_page(
            viewport={"width": width, "height": 900},
            accept_downloads=True,
        )
        page.goto(PAGE.as_uri())
        return page

    def test_complete_counterbalanced_trial_and_anonymous_export(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        conditions, tasks = [], []

        for _ in range(2):
            conditions.append(page.locator("#condition").inner_text())
            title = page.locator("#task-heading").inner_text()
            tasks.append("A" if "供应单 A" in title else "B")
            check_all_workflow_steps(page)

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
            submit_answer(page)

        self.assertEqual(set(conditions), {"单会话", "组群协作"})
        self.assertEqual(set(tasks), {"A", "B"})
        self.assertEqual(page.locator(".result-card").count(), 2)
        self.assertEqual(page.locator(".bartext").all_inner_texts(), [
            "4/4",
            "2/2 · 100%",
            "4/4",
            "3/3 · 100%",
        ])
        self.assertIn("完整 OnAgents 流程自报完成率：2 / 2（100%）", page.locator("#workflow-summary").inner_text())
        for line in page.locator(".score-caption").all_inner_texts():
            self.assertIn("作答完整", line)
            self.assertIn("流程完整", line)
            self.assertIn("已做步骤", line)
            self.assertIn("人工转交 1 次", line)
            self.assertIn("撤回误点 1 次", line)
            self.assertIn("事实错误 0 项", line)

        with page.expect_download() as download_info:
            page.get_by_role("button", name="下载匿名 JSON").click()
        download = download_info.value
        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / download.suggested_filename
            download.save_as(path)
            data = json.loads(path.read_text())

        self.assertEqual(data["denominatorPerCondition"], 4)
        self.assertEqual(data["workflowSelfReportedCompleteCount"], 2)
        self.assertEqual(data["workflowConditionCount"], 2)
        self.assertEqual(data["workflowSelfReportedCompletionPercent"], 100)
        self.assertEqual(len(data["records"]), 2)
        self.assertTrue(all(row["answerStatus"] == "complete" for row in data["records"]))
        self.assertTrue(all(row["workflowSelfReportedStatus"] == "complete" for row in data["records"]))
        self.assertTrue(all("completedSteps" in row for row in data["records"]))
        self.assertFalse(any(
            key in row
            for row in data["records"]
            for key in ("name", "email", "answer", "response", "text")
        ))
        page.close()

    def test_unchecked_workflow_steps_stay_in_completion_denominator(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        submit_answer(page)

        answer_current(page)
        page.locator('input[name="process-step"]').first.check()
        submit_answer(page)

        captions = page.locator(".score-caption").all_inner_texts()
        self.assertEqual(sum("作答未完成" in caption for caption in captions), 1)
        self.assertEqual(sum("流程未完成" in caption for caption in captions), 2)
        bars = page.locator(".bartext").all_inner_texts()
        self.assertTrue(bars[0].endswith("/4"))
        self.assertTrue(bars[2].endswith("/4"))
        self.assertIn("完整 OnAgents 流程自报完成率：0 / 2（0%）", page.locator("#workflow-summary").inner_text())

        with page.expect_download() as download_info:
            page.get_by_role("button", name="下载匿名 JSON").click()
        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / download_info.value.suggested_filename
            download_info.value.save_as(path)
            data = json.loads(path.read_text())
        self.assertTrue(
            all(row["workflowSelfReportedStatus"] == "incomplete" for row in data["records"])
        )
        self.assertTrue(
            all(
                row["workflowSelfReportedCompletionPercent"] in (0, 33, 50)
                for row in data["records"]
            )
        )
        page.close()

    def test_correct_answer_does_not_mark_workflow_complete(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        answer_current(page)
        submit_answer(page)

        answer_current(page)
        check_all_workflow_steps(page)
        submit_answer(page)

        cards = page.locator(".result-card").all()
        self.assertEqual(len(cards), 2)
        self.assertEqual(sum("作答完整" in card.inner_text() for card in cards), 2)
        self.assertEqual(sum("流程完整" in card.inner_text() for card in cards), 1)
        self.assertIn("完整 OnAgents 流程自报完成率：1 / 2（50%）", page.locator("#workflow-summary").inner_text())
        self.assertEqual(page.locator(".bartext").all_inner_texts().count("4/4"), 2)
        page.close()

    def test_320px_and_keyboard_entry(self):
        page = self.open_page(width=320)
        self.assertLessEqual(page.locator("body").evaluate("element => element.scrollWidth"), 320)
        page.keyboard.press("Tab")
        self.assertEqual(page.evaluate("document.activeElement.className"), "skip")
        page.keyboard.press("Enter")
        self.assertTrue(page.evaluate("document.activeElement.id === 'main'"))

        page.get_by_role("button", name="我已阅读，开始试用").focus()
        page.keyboard.press("Enter")
        self.assertTrue(page.locator("#task-heading").evaluate(
            "element => document.activeElement === element"
        ))
        self.assertLessEqual(page.locator("body").evaluate("element => element.scrollWidth"), 320)
        self.assertEqual(page.locator("fieldset legend").count(), 4)
        self.assertIn(page.locator(".choice input").count(), (16, 17))

        page.keyboard.press("Tab")
        self.assertEqual(page.evaluate("document.activeElement.id"), "handoff")
        page.keyboard.press("Tab")
        self.assertEqual(page.evaluate("document.activeElement.name"), "process-step")
        page.keyboard.press("Space")
        self.assertTrue(page.evaluate("document.activeElement.checked"))
        self.assertEqual(page.evaluate("getComputedStyle(document.activeElement).outlineStyle"), "solid")

        answer_current(page)
        check_all_workflow_steps(page)
        submit_answer(page)
        self.assertLessEqual(page.locator("body").evaluate("element => element.scrollWidth"), 320)
        answer_current(page)
        check_all_workflow_steps(page)
        submit_answer(page)
        self.assertLessEqual(page.locator("body").evaluate("element => element.scrollWidth"), 320)
        page.close()

    def test_fact_errors_are_separate_from_wrong_recommendations(self):
        page = self.open_page()
        page.get_by_role("button", name="我已阅读，开始试用").click()
        title = page.locator("#task-heading").inner_text()
        task_id = "A" if "供应单 A" in title else "B"
        wrong_decision = "buy-a" if task_id == "A" else "buy-n"
        page.locator(f'input[name="decision"][value="{wrong_decision}"]').check()

        if task_id == "A":
            correct_facts = ["capacity-c", "time-c", "cert-c"]
            false_fact = "false-capacity-c"
            action = "place-c"
        else:
            correct_facts = ["capacity-w", "time-w", "cert-w"]
            false_fact = "false-budget-n"
            action = "place-w"

        for value in correct_facts:
            page.locator(f'input[name="facts"][value="{value}"]').check()
        page.locator(f'input[name="facts"][value="{false_fact}"]').check()
        page.locator(f'input[name="action"][value="{action}"]').check()
        submit_answer(page)

        answer_current(page)
        submit_answer(page)
        summaries = page.locator(".score-caption").all_inner_texts()
        self.assertTrue(any("事实错误 1 项" in text for text in summaries))
        self.assertTrue(any("事实错误 0 项" in text for text in summaries))
        self.assertIn("3/4", page.locator(".bartext").all_inner_texts())
        page.close()

    def test_offline_page_has_no_storage_or_network_collection(self):
        source = PAGE.read_text()
        external_or_persistent = re.compile(
            r"https?://|<script[^>]+src=|<link[^>]+href=|fetch\s*\("
            r"|XMLHttpRequest|localStorage|sessionStorage",
            re.IGNORECASE,
        )
        self.assertIsNone(external_or_persistent.search(source))
        self.assertNotIn('<input type="text"', source)


if __name__ == "__main__":
    unittest.main()
