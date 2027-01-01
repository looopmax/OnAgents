"""Offline tests of the production release gate."""
from contextlib import redirect_stderr, redirect_stdout
from io import BytesIO, StringIO
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import production_auth as gate


class ProductionAuth(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.output = StringIO()
        self.enterContext(redirect_stderr(self.output))
        self.enterContext(redirect_stdout(self.output))
        self.summary = root / "summary"
        self.enterContext(patch.dict(os.environ, GITHUB_STEP_SUMMARY=str(self.summary)))
        for field in ("CONFIG", "DART", "RELEASE"):
            self.enterContext(patch.object(gate, field, root / field))
        self.http = self.enterContext(patch.object(gate, "request_json"))
        self.sleep = self.enterContext(patch.object(gate, "sleep"))
        self.key = "sb_publishable_never_print"
        self.settings = {"external": {"apple": True, "email": True, "github": True},
                         "disable_signup": False, "mailer_autoconfirm": False}
        self.health = {"service": "onagents-coordinator", "ok": True, "build": "a" * 64}
        gate.CONFIG.write_text(json.dumps({"supabase_url": gate.BASE, "anon_key": self.key}))
        gate.DART.write_text(f"static final _defaultProject = AuthProject(\n'{gate.BASE}',\n'{self.key}',\n);")
        gate.RELEASE.write_text(f"export const coordinatorBuild = '{self.health['build']}';\n")

    def tearDown(self):
        text = self.output.getvalue() + (self.summary.read_text() if self.summary.exists() else "")
        for secret in (self.key, "private-error"):
            self.assertNotIn(secret, text)

    def test_offline_and_live(self):
        self.assertEqual(gate.main([]), 0)
        self.http.assert_not_called()
        self.http.side_effect = [self.settings, self.health]
        self.assertEqual(gate.main(["--live"]), 0)
        self.assertEqual(len(self.summary.read_text().splitlines()), 2)

    def test_project_and_defaults_checked_before_network(self):
        for base, key in [(gate.BASE, "sb_secret_invalid"), (gate.BASE, "sb_publishable_other"),
                          ("https://example.invalid", self.key)]:
            gate.CONFIG.write_text(json.dumps({"supabase_url": base, "anon_key": key}))
            if base != gate.BASE:
                gate.DART.write_text(gate.DART.read_text().replace(gate.BASE, base))
            self.assertEqual(gate.main(["--live"]), 1)
        self.http.assert_not_called()

    def test_auth_and_health_must_match(self):
        for field in ("disable_signup", "mailer_autoconfirm"):
            self.http.side_effect = [self.settings | {field: True}]
            self.assertEqual(gate.main(["--live"]), 1)
        for name in ("apple", "github", "email", "google"):
            providers = self.settings["external"] | {name: name == "google"}
            self.http.side_effect = [self.settings | {"external": providers}]
            self.assertEqual(gate.main(["--live"]), 1)
        for override in ({"ok": False}, {"service": "other"}, {"build": "private-error"}):
            self.http.side_effect = [self.settings, self.health | override]
            self.assertEqual(gate.main(["--live"]), 1)
        self.assertFalse(self.summary.exists())

    def test_retry_transient_errors_only(self):
        def error(code):
            return HTTPError(gate.BASE, code, "private-error", {}, BytesIO(b"private-error"))
        self.http.side_effect = [TimeoutError(), error(503), self.settings, self.health]
        self.assertEqual(gate.main(["--live"]), 0)
        self.assertEqual(self.sleep.call_count, 2)
        self.http.reset_mock()
        self.http.side_effect = [error(403)]
        self.assertEqual(gate.main(["--live"]), 1)
        self.assertEqual(self.http.call_count, 1)
        self.http.reset_mock()
        self.http.side_effect = OSError("private-error")
        self.assertEqual(gate.main(["--live"]), 1)
        self.assertEqual(self.http.call_count, 3)


if __name__ == "__main__":
    unittest.main()
