"""Validate release progress against the checked-in task baseline."""

from base64 import b64decode
import json
import re
import unittest

from build_progress import DOCS, SLOT, render, with_checklist_counts, with_stage_counts
from client_config import client_version


class ProgressTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.guide = (DOCS / "progress.html").read_text(encoding="utf-8")
        cls.tasks = (DOCS / "todo.html").read_text(encoding="utf-8")

    def test_guide_matches_checked_in_baseline(self):
        self.assertTrue(
            with_stage_counts(self.guide, self.tasks) == self.guide,
            "Update stage totals with python3 tool/build_progress.py --sync",
        )
        for section in re.findall(r'<article id="stage-[1-7]">.*?</article>', self.guide, re.S):
            self.assertEqual(
                re.findall(r'data-photo="(\d+)"', section),
                [str(n) for n in range(section.count("<figure>"))],
            )

    def test_sync_updates_overview_and_static_counters(self):
        self.assertTrue(with_checklist_counts(self.tasks) == self.tasks)
        finished = self.tasks.count('data-base="done"')
        total = self.tasks.count('<article class="task"')
        version, build = client_version()
        changed = self.tasks.replace('data-base="done"', 'data-base="open"', 1)
        adjusted = with_checklist_counts(changed)
        guide = with_stage_counts(self.guide.replace(f"{version}+{build}", "0.0.0+0"), adjusted)
        self.assertEqual(guide.count(f"<span data-build>{version}+{build}</span>"), 2)
        self.assertIn(f"已完成 <b>{finished-1} / {total}</b>", guide)
        self.assertIn(f"共 {total} 项，{total-finished+1} 项未完成", adjusted)
        self.assertTrue(adjusted == with_checklist_counts(adjusted))
        with self.assertRaises(ValueError):
            with_stage_counts(self.guide.replace("#state-verify", "#state-open"), self.tasks)

    def test_bundle_includes_current_checklist_and_images(self):
        bundle = render()
        self.assertNotIn('src="screenshots/', bundle)
        raw = bundle.split(SLOT)[1].split("</script>", 1)[0]
        self.assertTrue(b64decode(raw, validate=True) == self.tasks.encode())

    def test_only_baseline_status_affects_stage_totals(self):
        edited = self.tasks.replace('data-view="done"', 'data-view="open"')
        self.assertTrue(with_stage_counts(self.guide, edited) == self.guide)
        changed = self.tasks.replace('data-base="done"', 'data-base="verify"', 1)
        self.assertTrue(with_stage_counts(self.guide, changed) != self.guide)

    def test_personal_marks_are_bound_to_the_current_checklist(self):
        data = json.loads(re.search(
            r'<script id="task-index" type="application/json">([^<]+)</script>',
            self.guide,
        )[1])
        self.assertIn(f'data-edition="{data["edition"]}"', self.tasks)
        self.assertEqual(len(data['tasks']), self.tasks.count('<article class="task"'))
        for key, stage, state in data['tasks']:
            self.assertIn(f'data-id="{key}" data-stage="{stage}" data-base="{state}"', self.tasks)
        with self.assertRaises(ValueError):
            with_stage_counts(self.guide, self.tasks.replace('data-edition="', 'data-edition="<', 1))

    def test_no_duplicated_or_unassigned_tasks(self):
        for broken in (
            self.tasks + self.tasks,
            self.tasks.replace('data-stage="1"', 'data-stage="0"', 1),
            self.tasks.replace('data-base="done"', 'data-base="other"', 1),
        ):
            with self.subTest(), self.assertRaises(ValueError):
                with_stage_counts(self.guide, broken)


if __name__ == "__main__":
    unittest.main()
