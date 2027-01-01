"""Offline checks for project selection and GitHub and verified email authentication."""

import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import call, patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit

import supabase_login as login
import configure_github_auth as config
from client_config import validate_config


READY = {"external": {"github": True, "email": True}, "disable_signup": False,
         "mailer_autoconfirm": False}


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
        self.http.side_effect = [READY, {"ok": True, "service": "onagents-coordinator"}]
        self.assertEqual(login.main(["--check"]), 0)
        self.assertEqual(self.http.call_args_list, [
            call(self.base + "/auth/v1/settings", "test-key"),
            call(self.base + "/functions/v1/coordinator/health", "test-key"),
        ])
        self.assertFalse(self.session.exists())
        self.assertNotIn("test-key", self.console.getvalue())

    def test_optional_apple_provider_keeps_email_confirmation_required(self):
        settings = READY | {"external": READY["external"] | {"apple": True}}
        self.assertTrue(login.auth_ready(settings))
        self.assertFalse(login.auth_ready(settings | {"mailer_autoconfirm": True}))

    def test_unrelated_health_response_is_not_success(self):
        self.http.side_effect = [READY, {"ok": True, "service": "other"}]
        self.assertEqual(login.main(["--check"]), 1)

    def test_missing_or_partial_config_does_not_send_any_credentials(self):
        for args in (["--url", "https://other.invalid"], ["--anon-key", "other"],
                     ["--url", "http://other.invalid", "--anon-key", "other"]):
            self.assertEqual(login.main(["--check", *args]), 2)
        self.project.unlink()
        self.assertEqual(login.main(["--check"]), 2)
        self.http.assert_not_called()

    def test_missing_additional_or_unverified_provider_fails(self):
        for providers in [{}, {"github": False}, {"email": False, "github": True},
                          {"github": True, "email": True, "google": True}]:
            self.http.side_effect = [READY | {"external": providers}]
            self.assertEqual(login.main(["--check"]), 1)

        for flag in ("disable_signup", "mailer_autoconfirm"):
            for value in (True, None):
                self.http.side_effect = [READY | {flag: value}]
                self.assertEqual(login.main(["--check"]), 1)

    def test_check_never_logs_remote_error_bodies(self):
        self.http.side_effect = HTTPError(self.base, 401, "error", {}, io.BytesIO(b"private-error"))
        self.assertEqual(login.main(["--check"]), 1)
        self.assertNotIn("private-error", self.console.getvalue())

    def test_credentials_and_session_options_are_not_supported(self):
        for args in (["--email", "u@example.invalid"], ["--password", "password"],
                     ["--refresh-token", "token"], self.output):
            with self.assertRaises(SystemExit):
                login.main(["--check", *args])
        self.http.assert_not_called()


class FlutterBuild(unittest.TestCase):
    def test_only_public_values_are_allowed_in_client_builds(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "project.json"
            public = {"supabase_url": "https://example.supabase.co", "anon_key": "sb_publishable_test"}
            path.write_text(json.dumps(public))
            self.assertEqual(validate_config(path), path.resolve())
            for bad in (
                {"supabase_url": "https://example.com/other"},
                {"anon_key": "sb_secret_do_not_include"},
                {"anon_key": "eyJ-do-not-include"},
                {"SUPABASE_ACCESS_TOKEN": "private"},
                {"refresh_token": "sensitive"},
            ):
                path.write_text(json.dumps(public | bad))
                with self.assertRaises(ValueError):
                    validate_config(path)


class GitHubProjectConfig(unittest.TestCase):
    def setUp(self):
        self.current = {"external_github_enabled": True, "external_email_enabled": False,
                        "mailer_autoconfirm": True, "disable_signup": True,
                        "uri_allow_list": "https://example.invalid/a," + config.RETURNS[1],
                        "external_github_secret": "must-not-log"}
        self.patch = {"external_email_enabled": True, "mailer_autoconfirm": False,
                      "disable_signup": False, "uri_allow_list":
                      self.current["uri_allow_list"] + "," + config.RETURNS[0]}
        self.enterContext(patch.dict(os.environ, SUPABASE_ACCESS_TOKEN="test-token"))
        self.request = self.enterContext(patch.object(config, "auth_config", return_value=self.current))
        self.output = io.StringIO()
        self.enterContext(redirect_stdout(self.output))
        self.enterContext(redirect_stderr(self.output))

    def tearDown(self):
        for value in ["test-token", "must-not-log"]:
            self.assertNotIn(value, self.output.getvalue())

    def test_dry_run_does_not_write(self):
        self.assertEqual(config.main([]), 0)
        self.request.assert_called_once_with("test-token")

    def test_cancelled_flow_detects_silent_site_url_fallback_without_management_access(self):
        github = ("https://github.com/login/oauth/authorize?state=sensitive-value"
                  f"&redirect_uri={config.PUBLIC_AUTH}/callback")
        denied = "?error=access_denied#error=access_denied"
        for final, status in ((config.RETURNS[1], 0), ("http://localhost:3000/", 1)):
            redirects = [github, config.RETURNS[0] + denied, github, final + denied]
            with patch.dict(os.environ, SUPABASE_ACCESS_TOKEN=""), patch.object(
                config, "_location", side_effect=redirects
            ) as read:
                self.assertEqual(config.main(["--verify-returns"]), status)
                self.assertEqual(read.call_count, 4)
                for i, dest in enumerate(config.RETURNS):
                    start = urlsplit(read.call_args_list[2 * i].args[1])
                    self.assertEqual(start.path, "/auth/v1/authorize")
                    query = parse_qs(start.query)
                    self.assertEqual(query["provider"], ["github"])
                    self.assertEqual(query["redirect_to"], [dest])
                    self.assertEqual(query["code_challenge_method"], ["s256"])
                    callback = urlsplit(read.call_args_list[2 * i + 1].args[1])
                    self.assertEqual(callback.path, "/auth/v1/callback")
                    self.assertEqual(parse_qs(callback.query)["error"], ["access_denied"])
        self.request.assert_not_called()
        self.assertNotIn("sensitive-value", self.output.getvalue())

    def test_probe_does_not_follow_unexpected_or_ambiguous_redirects(self):
        for redirect in ("https://invalid.example/path?state=sensitive-value",
                         "https://github.com/login/oauth/authorize?state=a&state=b"
                         f"&redirect_uri={config.PUBLIC_AUTH}/callback"):
            with patch.object(config, "_location", return_value=redirect) as read:
                self.assertFalse(config.check_return(config.RETURNS[0]))
                self.assertEqual(read.call_count, 1)
        self.request.assert_not_called()
        self.assertNotIn("sensitive-value", self.output.getvalue())

    def test_preserves_existing_callbacks_and_updates_only_intended_fields(self):
        applied = {**self.current, **self.patch}
        self.request.side_effect = [self.current, {}, applied, applied]
        self.assertEqual(config.main(["--apply"]), 0)
        self.assertEqual(config.main(["--apply"]), 0)
        self.assertEqual(self.request.call_args_list, [call("test-token"), call("test-token", self.patch),
                                                      call("test-token"), call("test-token")])

    def test_no_change_without_github_or_complete_settings(self):
        for field, value in [("external_github_enabled", False), ("uri_allow_list", []),
                             ("external_email_enabled", None), ("disable_signup", None),
                             ("mailer_autoconfirm", None)]:
            self.request.reset_mock()
            self.request.return_value = {**self.current, field: value}
            self.assertEqual(config.main(["--apply"]), 1)
            self.request.assert_called_once_with("test-token")

    def test_does_not_report_success_if_readback_did_not_change(self):
        self.assertEqual(config.main(["--apply"]), 1)

    def test_no_request_without_management_access(self):
        with patch.dict(os.environ, SUPABASE_ACCESS_TOKEN=""):
            self.assertEqual(config.main(["--apply"]), 2)
        self.request.assert_not_called()


if __name__ == "__main__":
    unittest.main()
