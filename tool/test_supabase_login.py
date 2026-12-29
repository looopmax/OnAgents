"""Offline checks for project selection, login and session isolation."""

import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import call, patch
from urllib.error import HTTPError

import supabase_login as login


class SupabaseLogin(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(patch.dict(os.environ, XDG_CONFIG_HOME=tmp.name))
        self.project = Path(tmp.name) / "onagents/supabase.json"
        self.project.parent.mkdir()
        self.base = "https://example.invalid"
        self.project.write_text(json.dumps({"supabase_url": self.base + "/", "anon_key": "test-key"}))
        self.session = Path(tmp.name) / "data/supabase-account.json"
        self.output = ["--output", str(self.session)]
        self.http = self.enterContext(patch.object(login, "request_json"))
        self.console = io.StringIO()
        self.enterContext(redirect_stdout(self.console))
        self.enterContext(redirect_stderr(self.console))

    def test_check_only_reads_public_endpoints(self):
        self.http.side_effect = [{"external": {"email": True}}, {"ok": True, "service": "onagents-coordinator"}]
        self.assertEqual(login.main(["--check"]), 0)
        self.assertEqual(self.http.call_args_list, [
            call(self.base + "/auth/v1/settings", "test-key"),
            call(self.base + "/functions/v1/coordinator/health", "test-key"),
        ])
        self.assertFalse(self.session.exists())
        self.assertNotIn("test-key", self.console.getvalue())

    def test_unrelated_health_response_is_not_success(self):
        self.http.side_effect = [{"external": {"email": True}}, {"ok": True, "service": "other"}]
        self.assertEqual(login.main(["--check"]), 1)

    def test_missing_or_partial_config_does_not_send_any_credentials(self):
        for args in (["--url", "https://other.invalid"], ["--anon-key", "other"],
                     ["--url", "http://other.invalid", "--anon-key", "other"]):
            self.assertEqual(login.main(["--check", *args]), 2)
        self.project.unlink()
        self.assertEqual(login.main(["--check"]), 2)
        self.http.assert_not_called()

    def test_prompt_and_separate_private_session(self):
        self.http.return_value = {"user": {"id": "u"}, "access_token": "access-value",
                                  "refresh_token": "refresh-value", "expires_in": 600}
        before = self.project.read_bytes()
        with patch("sys.stdin.isatty", return_value=True), patch("getpass.getpass", return_value="test-pass"):
            self.assertEqual(login.main(["--email", "u@example.invalid", *self.output]), 0)
        self.http.assert_called_once_with(self.base + "/auth/v1/token?grant_type=password", "test-key",
                                          {"email": "u@example.invalid", "password": "test-pass"})
        saved = json.loads(self.session.read_text())
        self.assertEqual(saved["refresh_token"], "refresh-value")
        self.assertNotIn("password", saved)
        self.assertEqual(self.session.stat().st_mode & 0o777, 0o600)
        self.assertEqual(before, self.project.read_bytes())
        for secret in ("test-key", "test-pass", "access-value", "refresh-value"):
            self.assertNotIn(secret, self.console.getvalue())

    def test_explicit_pair_wins_and_failed_refresh_keeps_old_session(self):
        self.session.parent.mkdir()
        self.session.write_text("old")
        local = "http://127.0.0.1:54321"
        self.http.side_effect = HTTPError(local, 401, "error", {}, io.BytesIO(b"private-error"))
        args = ["--url", local, "--anon-key", "local-key", "--refresh-token", "token", *self.output]
        self.assertEqual(login.main(args), 1)
        self.http.assert_called_once_with(local + "/auth/v1/token?grant_type=refresh_token",
                                          "local-key", {"refresh_token": "token"})
        self.assertEqual(self.session.read_text(), "old")
        self.assertNotIn("private-error", self.console.getvalue())

    def test_cannot_write_a_session_over_project_or_during_check(self):
        for args in (["--check", *self.output], ["--refresh-token", "token", "--output", str(self.project)]):
            with self.assertRaises(SystemExit) as err:
                login.main(args)
            self.assertEqual(err.exception.code, 2)
        self.http.assert_not_called()


if __name__ == "__main__":
    unittest.main()
