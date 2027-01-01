"""Offline release rehearsal. Real PostgreSQL, no management account or network."""
from contextlib import redirect_stdout
from email.parser import BytesParser
from email.policy import default
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import rollout_supabase as release
from test_supabase_rls import Cluster, MIGRATIONS


class Sandbox:
    """Only the management transport is simulated. Execute the actual SQL."""
    def __init__(self, pg):
        self.pg = pg
        self.writes = []
        self.history = [{"version": "20261129145001", "name": "global_coordinator_schema"}]
        self.config = {"external_github_enabled": True, "external_email_enabled": False,
                       "disable_signup": False, "mailer_autoconfirm": True,
                       "uri_allow_list": "https://example.invalid/old",
                       "external_github_secret": "private-test-value"}
        self.fn = {"slug": "coordinator", "status": "ACTIVE", "version": 3, "verify_jwt": False}
        self.build = None
        self.backups = [{"status": "COMPLETED"}]

    def pending(self):
        return release.Admin.pending(self)

    def public(self, url, key):
        assert key == "publishable"
        if url == release.PUBLIC + "/functions/v1/coordinator/health":
            return {"service": "onagents-coordinator", "ok": True, "build": self.build}
        assert url == release.PUBLIC + "/auth/v1/settings"
        return {"external": {"github": True, "email": self.config["external_email_enabled"],
                             "apple": self.config.get("external_apple_enabled", False)},
                "disable_signup": self.config["disable_signup"],
                "mailer_autoconfirm": self.config["mailer_autoconfirm"]}

    def catalog(self):
        sql = release.PROBE.strip().rstrip(";")
        proc = self.pg.psql(f"begin read only; select row_to_json(s) from ({sql}) s; commit;")
        return json.loads(proc.stdout)

    def call(self, path, data=None, *, method=None, key=None):
        if path == "/database/query/read-only":
            if "pg_get_functiondef" in data["query"]:
                assert data["disable_statement_timeout"] is False
                sql = data["query"]
                return [json.loads(self.pg.psql(
                    f"begin read only; select row_to_json(s) from ({sql}) s; commit;").stdout)]
            assert data == {"query": release.PROBE, "disable_statement_timeout": False}
            return [self.catalog()]
        if data is None:
            return {"/database/migrations": self.history,
                    "/database/backups": {"backups": self.backups, "pitr_enabled": False},
                    "/config/auth": self.config, "/functions/coordinator": self.fn.copy()}[path]
        self.writes.append(path)
        if path == "/database/migrations":
            assert key.startswith("onagents-")
            assert set(data) == {"query", "name"}
            self.pg.psql("begin;\n" + data["query"] + "\ncommit;")
            self.history.append({"version": str(20261230110000 + len(self.history)), "name": data["name"]})
        elif path == "/config/auth":
            assert method == "PATCH"
            assert set(data) in ({"uri_allow_list"}, {"external_email_enabled", "mailer_autoconfirm"})
            self.config.update(data)
        elif path == "/functions/deploy?slug=coordinator":
            content_type, body = data
            parts = list(BytesParser(policy=default).parsebytes(
                f"Content-Type: {content_type}\r\n\r\n".encode() + body).iter_parts())
            assert json.loads(parts[0].get_payload(decode=True)) == {
                "name": "coordinator", "entrypoint_path": "index.ts", "verify_jwt": False}
            expected, modules = release.bundle()
            assert len(parts) == 1 + len(modules)
            assert {p.get_filename(): p.get_payload(decode=True) for p in parts[1:]} == modules
            self.build = expected
            self.fn["version"] += 1
        else:
            raise AssertionError(path)


class Rollout(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pg = Cluster()
        cls.addClassCleanup(cls.pg.stop)
        cls.pg.start()
        cls.pg.bootstrap()

    def setUp(self):
        self.pg.psql("drop policy if exists oa_signal_no_publish on realtime.messages; "
                     "drop policy if exists oa_signal_no_anon on realtime.messages; "
                     "drop schema if exists onagents_backup_private cascade; "
                     "drop schema if exists onagents_task_private cascade; "
                     "drop schema public cascade; create schema public; grant usage on schema public to public;")
        for migration in MIGRATIONS[:5]:
            self.pg.psql(Path(migration).read_text())
        self.admin = Sandbox(self.pg)
        self.output = self.enterContext(redirect_stdout(StringIO()))
        self.enterContext(patch.object(release, "request_json", self.admin.public))
        self.redirect = self.enterContext(patch.object(release, "check_return", return_value=True))

    def run_plan(self, apply=True):
        return release.rollout(self.admin, "publishable", apply)

    def test_read_only_then_apply_then_no_op(self):
        self.assertFalse(self.run_plan(apply=False))
        self.assertFalse(self.admin.writes)
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes, ["/config/auth"] + ["/database/migrations"] * len(release.MIGRATIONS) +
                         ["/functions/deploy?slug=coordinator", "/config/auth"])
        self.assertEqual(self.admin.config["uri_allow_list"].split(","),
                         ["https://example.invalid/old", *release.RETURNS])
        self.assertTrue(self.admin.config["external_email_enabled"])
        self.assertFalse(self.admin.config["mailer_autoconfirm"])
        self.admin.writes.clear()
        self.assertTrue(self.run_plan())
        self.assertTrue(self.run_plan(apply=False))
        self.assertFalse(self.admin.writes)
        self.assertNotIn("private-test-value", self.output.getvalue())

    def test_edge_and_auth_delay_only_repeat_reads(self):
        observed = set()

        def delayed(url, key):
            response = self.admin.public(url, key)
            if url in observed:
                return response
            if response.get("build"):
                observed.add(url)
                response["build"] = "previous-build"
            if response.get("external", {}).get("email") is True:
                observed.add(url)
                response["external"]["email"] = False
            return response

        with patch.object(release, "request_json", delayed), patch.object(release, "sleep") as delay:
            self.assertTrue(self.run_plan())
        self.assertEqual(delay.call_count, 2)
        self.assertEqual(self.admin.writes.count("/functions/deploy?slug=coordinator"), 1)
        self.assertEqual(self.admin.writes.count("/config/auth"), 2)

    def test_stale_edge_keeps_email_and_does_not_redeploy(self):
        def stale(url, key):
            response = self.admin.public(url, key)
            if "build" in response:
                response["build"] = "previous-build"
            return response

        with patch.object(release, "request_json", stale), patch.object(release, "sleep"), \
                self.assertRaisesRegex(release.Stop, "函数版本"):
            self.run_plan()
        self.assertFalse(self.admin.config["external_email_enabled"])
        self.assertEqual(self.admin.writes.count("/functions/deploy?slug=coordinator"), 1)
        self.admin.writes.clear()
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes, ["/config/auth"])

    def test_intervening_auth_edit_preserved(self):
        read = self.admin.call
        calls = 0

        def concurrent(path, *args, **kwargs):
            nonlocal calls
            if path == "/config/auth":
                calls += 1
                if calls == 2:
                    self.admin.config["uri_allow_list"] += ",https://example.invalid/added"
            return read(path, *args, **kwargs)

        with patch.object(self.admin, "call", concurrent), self.assertRaisesRegex(release.Stop, "白名单"):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_sql_editor_history_can_differ(self):
        self.pg.psql(Path(MIGRATIONS[5]).read_text())
        self.assertEqual(self.admin.pending(), release.MIGRATIONS[1:])
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes.count("/database/migrations"), len(release.MIGRATIONS) - 1)

    def test_copy_and_later_migrations_pending_and_malformed_guard_fails_closed(self):
        for migration in MIGRATIONS[5:8]:
            self.pg.psql(Path(migration).read_text())
        self.assertEqual(self.admin.pending(), release.MIGRATIONS[3:])
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes.count("/database/migrations"), len(release.MIGRATIONS) - 3)
        self.admin.writes.clear()
        self.pg.psql("alter table public.agent_sessions disable trigger onagents_guard_task_copy;")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_email_and_apple_upgrade_does_not_enable_apple(self):
        for migration in release.MIGRATIONS[:-5]:
            self.pg.psql(migration.read_text())
        self.assertEqual(self.admin.pending(), [release.EMAIL, release.APPLE, release.SIGNAL, release.INVITE_EXPIRY, release.IROH])
        self.assertTrue(self.run_plan())
        self.assertNotIn("external_apple_enabled", self.admin.config)

    def test_apple_and_signal_upgrade_and_unexpected_helper_grants_fail_closed(self):
        for migration in release.MIGRATIONS[:-4]:
            self.pg.psql(migration.read_text())
        self.admin.config["external_apple_enabled"] = True
        self.assertEqual(self.admin.pending(), [release.APPLE, release.SIGNAL, release.INVITE_EXPIRY, release.IROH])
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes.count("/database/migrations"), 4)
        self.assertTrue(self.admin.config["external_apple_enabled"])
        self.admin.writes.clear()
        self.pg.psql("grant execute on function public.onagents_email_confirmed() to anon;")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_signal_and_invite_upgrade_and_policy_drift(self):
        for migration in release.MIGRATIONS[:-3]:
            self.pg.psql(migration.read_text())
        self.assertEqual(self.admin.pending(), [release.SIGNAL, release.INVITE_EXPIRY, release.IROH])
        self.assertTrue(self.run_plan())
        self.assertEqual(self.admin.writes.count("/database/migrations"), 3)
        self.admin.writes.clear()
        for ddl, undo in [
            ("alter table public.punch_signals disable trigger onagents_notify_signal",
             "alter table public.punch_signals enable trigger onagents_notify_signal"),
            ("grant execute on function public.onagents_signal_ready() to anon",
             "revoke execute on function public.onagents_signal_ready() from anon"),
            ("alter table realtime.messages disable row level security",
             "alter table realtime.messages enable row level security"),
            ("alter policy oa_signal_presence on realtime.messages with check (true)", release.SIGNAL.read_text()),
            ("alter policy oa_signal_scope on realtime.messages using (true)", release.SIGNAL.read_text()),
        ]:
            with self.subTest(ddl=ddl):
                self.pg.psql(ddl)
                with self.assertRaises(release.Stop):
                    self.run_plan()
                self.assertFalse(self.admin.writes)
                self.pg.psql(undo)

    def test_iroh_upgrade_and_disabled_rotation_guard(self):
        for migration in release.MIGRATIONS[:-1]:
            self.pg.psql(migration.read_text())
        self.assertEqual(self.admin.pending(), [release.IROH])
        self.assertTrue(self.run_plan())
        self.admin.writes.clear()
        self.pg.psql("alter table public.devices disable trigger onagents_iroh_guard;")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_invite_expiry_standalone_and_drift(self):
        self.pg.psql(release.INVITE_EXPIRY.read_text())
        self.assertEqual(self.admin.pending(), [m for m in release.MIGRATIONS if m != release.INVITE_EXPIRY])
        self.assertTrue(self.run_plan())
        self.admin.writes.clear()
        self.pg.psql("alter policy oa_invites_unexpired on public.pairing_invites using (true);")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_public_autoconfirm_cannot_pass_verification(self):
        self.assertTrue(self.run_plan())
        self.admin.writes.clear()
        def stale(url, key):
            return self.admin.public(url, key) | {"mailer_autoconfirm": True}
        with patch.object(release, "request_json", stale), patch.object(release, "sleep"):
            self.assertFalse(self.run_plan(apply=False))
            with self.assertRaisesRegex(release.Stop, "登录配置"):
                self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_unexpected_copy_permissions_stop_before_writes(self):
        self.assertTrue(self.run_plan())
        self.admin.writes.clear()
        self.pg.psql("grant execute on function public.onagents_task_copies(uuid,jsonb) to anon;")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_reported_migration_without_schema_stops(self):
        self.admin.history.append({"version": "20261229000600"})
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_malformed_policy_stops(self):
        self.pg.psql("alter policy devices_update_own on public.devices using (true);")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_dropped_github_guard_stops(self):
        self.run_plan()
        self.admin.writes.clear()
        self.pg.psql("drop policy onagents_require_github on public.agents")
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_no_backup_preserves_project(self):
        self.admin.backups.clear()
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertFalse(self.admin.writes)

    def test_schema_snapshot_when_managed_backups_are_unavailable(self):
        self.admin.backups.clear()
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "private"
            self.assertTrue(release.rollout(self.admin, "publishable", True, folder))
            snapshot = folder / "schema.json"
            self.assertEqual(snapshot.stat().st_mode & 0o777, 0o600)
            data = json.loads(snapshot.read_text())
            self.assertEqual(data["project"], release.PROJECT)
            self.assertIn("coordinator_sweep_expired", data["objects"][0]["sweep"])
            self.assertEqual(data["objects"][0]["qual"], "(auth.uid() = user_id)")
            self.assertNotIn("private-test-value", snapshot.read_text())

    def test_broken_return_preserves_email_and_database(self):
        self.redirect.side_effect = [True, False]
        with self.assertRaises(release.Stop):
            self.run_plan()
        self.assertEqual(self.admin.writes, ["/config/auth"])
        self.assertFalse(self.admin.config["external_email_enabled"])

    def test_response_data_cannot_reach_output(self):
        admin = release.Admin("never-show-token")
        with patch.object(admin.client, "open", side_effect=HTTPError(
                "https://example.invalid", 403, "never-show-body", {}, None)) as request:
            with self.assertRaisesRegex(release.Stop, "403") as failure:
                admin.call("/database/migrations")
            self.assertNotIn("never-show", str(failure.exception))
            self.assertEqual(request.call_args.args[0].full_url, release.API + "/database/migrations")


if __name__ == "__main__":
    unittest.main()
