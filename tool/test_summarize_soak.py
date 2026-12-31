"""Only verified aggregate metrics may be published on the local dashboard."""
import json
import unittest

from summarize_soak import summarize


def run_log():
    for t in (0, 17):
        sample = {name: dict(rss_kib=1024 + t, waiting=0, outbox=0, incoming=0,
                             machine="private-host") for name in "ABC"}
        sample.update(elapsed_s=t, turns=2 if not t else 4, restarts=int(t > 0))
        yield "[local-smoke] SAMPLE " + json.dumps(sample)
    yield "[local-smoke] RESULT " + json.dumps(
        dict(seconds=18, turns=4, samples=2, restarts=1, p50_ms=20, p95_ms=25,
             diagnostics="private-host"))
    yield "[local-smoke] PASS  simultaneous private chat, recovery, and revocation"


class SummaryTests(unittest.TestCase):
    def test_export_is_numeric_and_contains_only_public_metrics(self):
        report = summarize(run_log())
        self.assertEqual(report["points"], [[0, 2, 0, 1024, 1024, 1024],
                                             [17, 4, 1, 1041, 1041, 1041]])
        self.assertEqual(report["turns"], 4)
        self.assertNotIn("private-host", json.dumps(report))

    def test_no_unfinished_or_concatenated_runs(self):
        rows = list(run_log())
        for invalid in (rows[:-1], rows[1:], rows + rows[2:], rows + rows[:1]):
            with self.subTest(end=invalid[-1][:25]), self.assertRaises(ValueError):
                summarize(invalid)

    def test_malformed_or_unverified_metrics(self):
        for index, original, replacement in [
            (0, '"waiting": 0', '"waiting": 1'),
            (1, '"outbox": 0', '"outbox": false'),
            (1, '"incoming": 0', '"incoming": null'),
            (1, '"rss_kib": 1041', '"rss_kib": "private-host"'),
            (1, '"turns": 4', '"turns": 2'),
            (2, '"p95_ms": 25', '"p95_ms": 5'),
            (2, '"seconds": 18', '"seconds": 10'),
            (2, '"turns": 4', '"turns": 8'),
        ]:
            rows = list(run_log())
            self.assertIn(original, rows[index])
            rows[index] = rows[index].replace(original, replacement)
            with self.subTest(replacement=replacement), self.assertRaises(ValueError):
                summarize(rows)
