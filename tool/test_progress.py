"""Validate release progress against the checked-in task baseline."""

from base64 import b64decode
import re
import unittest

from build_progress import DOCS, SLOT, render, with_stage_counts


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
