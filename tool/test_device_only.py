"""Run the staged no-write policy only in a new disposable PostgreSQL."""
from pathlib import Path
import unittest

from test_supabase_rls import Cluster, MIGRATIONS, USER_A, USER_B

PENDING = Path(__file__).resolve().parents[1] / "supabase/pending/20261231001000_device_only_tasks.sql"
RESOURCES = ("groups", "group_members", "group_events", "tasks", "task_steps",
             "artifacts", "agent_sessions", "agent_session_events", "relay_envelopes")
PRINCIPALS = ("anon", "authenticated", "service_role")


class DeviceOnly(unittest.TestCase):
    def setUp(self):
        db = self.db = Cluster()
        self.addCleanup(db.stop)
        db.start()
        db.bootstrap()
        for migration in MIGRATIONS:
            db.psql(Path(migration).read_text())
        db.psql("grant all on all tables in schema public to service_role;")
        db.psql(f"insert into auth.users(id) values ('{USER_A}'), ('{USER_B}');")
        self.device = db.psql(f"""
            insert into public.devices(user_id,name,platform,cert_sha256)
            values('{USER_A}','previous','linux','{'a5'*32}') returning id;
        """).stdout.strip()
        self.legacy = f"""
            insert into public.agent_sessions(user_id,session_uid,origin_device_id,updated_at)
            values('{USER_A}','legacy','{self.device}',123);
            insert into public.agent_session_events(user_id,origin_device_id,session_uid,seq,
              task_id,revision,kind,step,created,attempt,draft,task_data)
            values('{USER_A}','{self.device}','legacy',1,1,1,1,0,123,1,0,'{{}}');
        """
        db.as_role("service_role", None, self.legacy)

    def apply(self):
        self.db.psql(PENDING.read_text())

    def test_roles_cannot_write_or_invoke_legacy_rpcs(self):
        self.apply()
        self.apply()
        for role in PRINCIPALS:
            for table in RESOURCES:
                for sql in (f"insert into public.{table} default values",
                            f"update public.{table} set user_id=user_id where false",
                            f"truncate public.{table}"):
                    with self.subTest(role=role, table=table, op=sql.split()[0]):
                        result = self.db.as_role(role, USER_A, sql+";", expect_ok=False)
                        self.assertIn("permission denied", result.stderr)
            for rpc in ("coordinator_commit('{}'::jsonb)", "coordinator_sweep_expired(1)"):
                result = self.db.as_role(role, USER_A, f"select public.{rpc};", expect_ok=False)
                self.assertIn("permission denied", result.stderr)

    def test_old_upload_fails_and_previous_data_remains_owner_managed(self):
        self.apply()
        late = self.db.as_role("service_role", None, self.legacy.replace("legacy","late"),
                               expect_ok=False)
        self.assertIn("permission denied", late.stderr)
        preview = f"select public.onagents_task_copies('{self.device}');"
        read = lambda: self.db.as_role("authenticated", USER_A, preview).stdout.strip()
        self.assertIn('"sessions": 1', read())
        self.assertIn('"events": 1', read())
        other = self.db.as_role("authenticated", USER_B, preview, expect_ok=False)
        self.assertNotEqual(other.returncode, 0)
        self.db.as_role("authenticated", USER_A,
                        f"select public.onagents_task_copies('{self.device}','{read()}'::jsonb);")
        self.assertIn('"sessions": 0', read())
        out = self.db.as_role("authenticated", USER_A,
            f"update public.devices set name='active' where id='{self.device}' returning name;")
        self.assertEqual(out.stdout.strip(), "active")

    def test_privileges_inherited_from_an_unexpected_role_abort_the_entire_update(self):
        self.db.psql("""
            create role old_writer nologin;
            grant insert(payload_b64) on public.relay_envelopes to old_writer;
            grant old_writer to service_role;
        """)
        error = self.db.psql(PENDING.read_text(),expect_ok=False)
        self.assertIn("Unexpected write access", error.stderr)
        # A late failure must not leave a partially applied set of grants.
        self.assertEqual(self.db.psql(
            "select has_table_privilege('service_role','public.agent_sessions','insert');"
        ).stdout.strip(),"t")

    def test_production_publisher_excludes_pending_device_only_change(self):
        import rollout_supabase
        self.assertEqual(rollout_supabase.MIGRATIONS[-1],Path(MIGRATIONS[-1]))
        self.assertNotIn(PENDING,rollout_supabase.MIGRATIONS)
        self.assertEqual(Path(MIGRATIONS[-1]).name, "20270101000500_iroh_device_keys.sql")


if __name__=="__main__":
    unittest.main()
