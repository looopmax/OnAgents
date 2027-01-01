#!/usr/bin/env python3
"""Verify the Supabase RLS migration chain in an isolated PostgreSQL cluster."""

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

def find_pg_bin():
    env_bin = os.environ.get("PG_BIN")
    if env_bin:
        return env_bin
    initdb = shutil.which("initdb")
    if initdb:
        return os.path.dirname(os.path.realpath(initdb))
    for cand in (
        "/opt/homebrew/opt/postgresql@16/bin",
        "/opt/homebrew/opt/postgresql@17/bin",
        "/usr/local/opt/postgresql@16/bin",
        "/usr/local/opt/postgresql@17/bin",
    ):
        initdb_path = os.path.join(cand, "initdb")
        if os.path.isfile(initdb_path) and os.access(initdb_path, os.X_OK):
            return cand
    return ""


PG_BIN = find_pg_bin()
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATION_DIR = os.path.join(ROOT, "supabase", "migrations")
MIGRATIONS = [
    os.path.join(MIGRATION_DIR, "20261229000100_supabase_account_punch.sql"),
    os.path.join(MIGRATION_DIR, "20261229000200_agent_groups.sql"),
    os.path.join(MIGRATION_DIR, "20261229000300_harden_table_grants.sql"),
    os.path.join(MIGRATION_DIR, "20261229000400_global_coordinator.sql"),
    os.path.join(MIGRATION_DIR, "20261229000500_relay_and_session_sync.sql"),
    os.path.join(MIGRATION_DIR, "20261229000600_step_leases_and_device_revocation.sql"),
    os.path.join(MIGRATION_DIR, "20261229000700_github_sessions.sql"),
    os.path.join(MIGRATION_DIR, "20261229000800_device_activity.sql"),
    os.path.join(MIGRATION_DIR, "20261229000900_task_copy_control.sql"),
    os.path.join(MIGRATION_DIR, "20261231001100_archive_recovery.sql"),
    os.path.join(MIGRATION_DIR, "20261231001200_remove_account_device.sql"),
    os.path.join(MIGRATION_DIR, "20270101000100_email_sessions.sql"),
    os.path.join(MIGRATION_DIR, "20270101000200_apple_sessions.sql"),
    os.path.join(MIGRATION_DIR, "20270101000300_private_signal_notifications.sql"),
    os.path.join(MIGRATION_DIR, "20270101000400_hide_expired_pairing_invites.sql"),
    os.path.join(MIGRATION_DIR, "20270101000500_iroh_device_keys.sql"),
]

USER_A = "00000000-0000-0000-0000-000000000001"
USER_B = "00000000-0000-0000-0000-000000000002"
CERT_A1 = "a" * 64
CERT_A2 = "c" * 64
CERT_B1 = "b" * 64
SPACE = "1" * 32


def pick_free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]
    finally:
        s.close()


class Cluster(object):
    def __init__(self):
        self.base = tempfile.mkdtemp(prefix="supa_rls_test_")
        self.data = os.path.join(self.base, "data")
        self.sock = os.path.join(self.base, "sock")
        os.makedirs(self.sock, exist_ok=True)
        self.port = pick_free_port()
        self.log_path = os.path.join(self.base, "pg.log")
        self.started = False

    def bin(self, name):
        return os.path.join(PG_BIN, name) if PG_BIN else name

    def env(self):
        path_prefix = (PG_BIN + os.pathsep) if PG_BIN else ""
        return dict(os.environ, LC_ALL="C", LANG="C",
                    PATH=path_prefix + os.environ.get("PATH", ""))

    def start(self):
        env = self.env()
        subprocess.run(
            [self.bin("initdb"), "-D", self.data, "-U", "postgres",
             "--auth=trust", "--no-locale", "-E", "UTF8"],
            check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            universal_newlines=True, env=env,
        )
        opts = "-p {} -k {} -c listen_addresses=127.0.0.1".format(self.port, self.sock)
        with open(self.log_path, "w") as log:
            proc = subprocess.run(
                [self.bin("pg_ctl"), "-D", self.data, "-l", self.log_path,
                 "-o", opts, "-w", "start"],
                stdout=log, stderr=subprocess.STDOUT, env=env,
            )
        if proc.returncode != 0:
            with open(self.log_path) as log:
                sys.stderr.write(log.read())
            raise RuntimeError("pg_ctl start failed with rc={}".format(proc.returncode))
        self.started = True

    def stop(self):
        if self.started:
            subprocess.run(
                [self.bin("pg_ctl"), "-D", self.data, "-m", "immediate", "-w", "stop"],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                universal_newlines=True, env=self.env(),
            )
            self.started = False
        shutil.rmtree(self.base, ignore_errors=True)

    def psql_cmd(self):
        return [
            self.bin("psql"), "-X", "-q", "-A", "-t",
            "-v", "ON_ERROR_STOP=1",
            "-h", "127.0.0.1", "-p", str(self.port),
            "-U", "postgres", "-d", "postgres",
        ]

    def psql(self, sql, expect_ok=True):
        proc = subprocess.run(
            self.psql_cmd(), input=sql, capture_output=True, text=True, timeout=30, env=self.env()
        )
        if expect_ok and proc.returncode != 0:
            raise AssertionError(
                "psql failed (rc={}):\nSQL:\n{}\nSTDOUT:\n{}\nSTDERR:\n{}".format(
                    proc.returncode, sql, proc.stdout, proc.stderr
                )
            )
        return proc

    def bootstrap(self):
        """Minimal Supabase roles and Auth functions for isolated tests."""
        self.psql(
            "CREATE ROLE anon NOLOGIN NOSUPERUSER NOBYPASSRLS;\n"
            "CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOBYPASSRLS;\n"
            "CREATE ROLE service_role NOLOGIN NOSUPERUSER BYPASSRLS;\n"
            "CREATE SCHEMA auth;\n"
            "CREATE TABLE auth.users (id uuid primary key, email text, email_confirmed_at timestamptz);\n"
            "GRANT USAGE ON SCHEMA auth TO authenticated, anon;\n"
            "GRANT SELECT ON auth.users TO authenticated;\n"
            "CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS "
            "$$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;\n"
            "CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS "
            "$$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;\n"
        )

        # Simulate only the Realtime extension boundary. PostgreSQL evaluates
        # actual triggers, role permissions, transaction rollback and RLS.
        self.psql("""
            create schema realtime;
            grant usage on schema realtime to authenticated, anon;
            create table realtime.messages (
                topic text not null, extension text not null, event text, payload jsonb, private boolean
            );
            alter table realtime.messages enable row level security;
            grant select, insert on realtime.messages to authenticated, anon;
            create function realtime.topic() returns text language sql stable as $$
                select current_setting('realtime.topic', true)
            $$;
            create function realtime.send(jsonb, text, text, boolean) returns void
            language sql as $$
                insert into realtime.messages (topic, extension, event, payload, private)
                values ($3, 'broadcast', $2, $1, $4)
            $$;
        """)

    def as_role(self, role, sub, body, expect_ok=True, claims=None):
        return self.psql(self.role_sql(role, sub, body, claims) + "COMMIT;\n", expect_ok=expect_ok)

    @staticmethod
    def role_sql(role, sub, body, claims=None):
        claim = "SET LOCAL request.jwt.claim.sub = '{}';\n".format(sub) if sub else ""
        if sub:
            token = {
                "sub": sub, "role": role, "app_metadata": {"provider": "github"},
                "amr": [{"method": "oauth"}], **(claims or {}),
            }
            value = json.dumps(token).replace("'", "''")
            claim += "SET LOCAL request.jwt.claims = '{}';\n".format(value)
        sql = (
            "BEGIN;\n"
            "SET LOCAL ROLE {};\n"
            "{}\n"
            "{}\n"
        ).format(role, claim, body)
        return sql

    def race_erase_and_push(self, erase, push):
        """Hold the real DELETE transaction until another connection is waiting."""
        pipes = dict(stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                     text=True, env=self.env())
        with subprocess.Popen(self.psql_cmd(), **pipes) as writer, \
                subprocess.Popen(self.psql_cmd(), **pipes) as uploader:
            try:
                writer.stdin.write(self.role_sql("authenticated", USER_A, erase))
                writer.stdin.flush()
                result = json.loads(writer.stdout.readline())
                uploader.stdin.write("set application_name = 'oa_late_push';\n" +
                                     self.role_sql("service_role", None, push) + "commit;\n")
                uploader.stdin.flush()
                limit = time.monotonic() + 8
                while time.monotonic() < limit:
                    blocked = self.psql("select count(*) from pg_stat_activity "
                                        "where application_name='oa_late_push' "
                                        "and cardinality(pg_blocking_pids(pid))>0;")
                    if lines(blocked) == ["1"]:
                        break
                    if uploader.poll() is not None:
                        raise AssertionError("late upload completed before erasure committed")
                else:
                    raise AssertionError("late upload did not wait for the same device lock")
                writer.communicate("commit;\n", timeout=8)
                _, error = uploader.communicate(timeout=8)
                check(result["deleted"] and writer.returncode == 0 and uploader.returncode != 0
                      and "retired task copy generation" in error,
                      "12h: concurrent upload waits for erasure then rejects the old generation")
            finally:
                for process in (writer, uploader):
                    if process.poll() is None:
                        process.kill()


def check(cond, label):
    if not cond:
        raise AssertionError("FAIL: " + label)
    print("PASS: " + label)


def lines(proc):
    return [l for l in proc.stdout.splitlines() if l.strip()]


def expect_rls_fail(proc, label):
    err = proc.stderr
    if proc.returncode == 0 or "row-level security" not in err:
        raise AssertionError(
            "FAIL: {} expected RLS violation, rc={} stderr={}".format(
                label, proc.returncode, err
            )
        )
    print("PASS: " + label)


def main():
    cluster = Cluster()
    try:
        cluster.start()
        c = cluster

        c.bootstrap()
        roles = lines(c.psql(
            "SELECT rolname, rolcanlogin, rolsuper, rolbypassrls FROM pg_roles "
            "WHERE rolname IN ('anon', 'authenticated') ORDER BY rolname;"
        ))
        check(
            roles == ["anon|f|f|f", "authenticated|f|f|f"],
            "roles anon and authenticated exist with NOLOGIN NOSUPERUSER NOBYPASSRLS",
        )

        sub_check = c.psql(
            "BEGIN; SET LOCAL request.jwt.claim.sub = '{}';\n"
            "SELECT auth.uid();\nCOMMIT;".format(USER_A)
        )
        check(lines(sub_check) == [USER_A], "auth.uid() honors SET LOCAL JWT claim")

        for path in MIGRATIONS:
            with open(path, encoding="utf-8") as migration:
                c.psql(migration.read())
        # Use the deployment entry point to exercise the same files a second
        # time. The cluster listens only on the temporary loopback port.
        url = f"postgresql://postgres:local%40test@127.0.0.1:{c.port}/postgres?sslmode=disable"
        program = os.path.join(ROOT, "apps/coordinator/scripts/apply-migrations.py")
        rerun = subprocess.run([sys.executable, program], env=dict(c.env(), SUPABASE_DB_URL=url),
                               capture_output=True, text=True, timeout=60)
        if rerun.returncode:
            raise AssertionError(rerun.stderr)
        check(True, "the coordinator deployment script reapplies its base and archive authorization in one transaction")
        c.psql(
            "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO service_role;\n"
            "GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role;"
        )
        check(True, "full migration chain (0001-0009) applied unchanged via psql ON_ERROR_STOP=1")

        expected_tables = [
            "agent_session_events", "agent_sessions", "agents", "artifacts", "devices",
            "group_events", "group_members", "groups", "pairing_invites", "profiles",
            "punch_signals", "relay_envelopes", "task_steps", "tasks",
        ]
        rls_rows = lines(c.psql(
            "SELECT relname, relrowsecurity FROM pg_class "
            "WHERE relnamespace = 'public'::regnamespace "
            "AND relname IN ({}) ORDER BY relname;".format(
                ", ".join("'{}'".format(t) for t in expected_tables)
            )
        ))
        check(
            rls_rows == ["{}|t".format(t) for t in expected_tables],
            "all fourteen public tables have RLS enabled (pg_class.relrowsecurity)",
        )

        c.psql("INSERT INTO auth.users (id) VALUES ('{}'), ('{}');".format(USER_A, USER_B))
        p = c.psql("SELECT count(*) FROM public.profiles;")
        check(lines(p) == ["2"], "profiles auto-created for new auth.users via trigger")

        # 1. default user_id
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.devices (name, platform, cert_sha256) "
            "VALUES ('A-laptop', 'macos', '{}');\n"
            "SELECT user_id FROM public.devices WHERE cert_sha256 = '{}';"
        ).format(CERT_A1, CERT_A1))
        check(lines(p) == [USER_A], "1a: A inserts device without user_id, default auth.uid() stored")

        # The legacy GitHub policy now covers all supported Supabase sessions.
        guarded = lines(c.psql(
            "SELECT tablename FROM pg_policies WHERE schemaname='public' "
            "AND policyname='onagents_require_github' AND permissive='RESTRICTIVE' "
            "AND cmd='ALL' ORDER BY tablename"
        ))
        check(guarded == expected_tables, "1b: restrictive session gate covers all fourteen tables")
        for label, claims in [
            ("no authentication method", {"amr": []}),
            ("password on a GitHub-linked account", {"amr": [{"method": "password"}]}),
            ("anonymous", {"is_anonymous": True}),
            ("other account", {"sub": USER_B}),
            ("third party OAuth client", {"client_id": "external"}),
            ("provider in editable metadata", {"app_metadata": {}, "user_metadata": {"provider": "github"}}),
            ("another provider", {"app_metadata": {"provider": "gitlab"}}),
            ("ambiguous providers", {"app_metadata": {"providers": ["github", "gitlab"]}}),
        ]:
            hidden = c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.devices;", claims=claims)
            check(lines(hidden) == ["0"], "1c: directory hidden for " + label)
            failed = c.as_role("authenticated", USER_A,
                "INSERT INTO public.devices (name,platform,cert_sha256) "
                "VALUES ('denied','linux','{}');".format("8" * 64), expect_ok=False, claims=claims)
            expect_rls_fail(failed, "1d: device insert denied for " + label)
        linked = c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.devices;",
            claims={"amr": [{"method": "oauth"}, {"method": "totp"}],
                    "app_metadata": {"provider": "email", "providers": ["email", "github"]}})
        check(lines(linked) == ["1"], "1e: GitHub OAuth with linked email and MFA still works")

        email = {"email": "a@example.test", "amr": [{"method": "password"}],
                 "app_metadata": {"provider": "email"}}
        def visible(claims):
            return lines(c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.devices;", claims=claims))
        check(visible(email) == ["0"], "unconfirmed email denied")
        c.psql("UPDATE auth.users SET email='a@example.test', email_confirmed_at=now() WHERE id='{}'".format(USER_A))
        check(visible(email) == ["1"], "confirmed email sees own devices")
        check(visible(dict(email, email="other@example.test")) == ["0"], "stale email denied")

        apple = {"app_metadata": {"provider": "apple", "providers": ["apple"]}}
        check(visible(apple) == ["1"], "Apple OAuth sees own devices")
        check(visible(dict(apple, amr=[{"method": "password"}])) == ["0"], "Apple identity alone cannot use password")
        check(visible(dict(apple, is_anonymous=True)) == ["0"], "anonymous Apple rejected")

        # Auth links identities before RLS runs. The first provider and the
        # method of this session may differ, but the owner must remain sub.
        directory = "SELECT user_id, cert_sha256 FROM public.devices;"
        for primary in ("email", "apple", "github"):
            providers = [primary] + [p for p in ("github", "email", "apple") if p != primary]
            for method in ("oauth", "password"):
                claims = {"email": email["email"], "amr": [{"method": method}],
                          "app_metadata": {"provider": primary, "providers": providers}}
                rows = lines(c.as_role("authenticated", USER_A, directory, claims=claims))
                check(rows == [USER_A + "|" + CERT_A1],
                      "linked {} account retains device via {}".format(primary, method))
        # Even a token carrying A's email must never grant B access to A's devices.
        other = dict(apple, email=email["email"])
        check(not lines(c.as_role("authenticated", USER_B, directory, claims=other)),
              "email alone cannot cross the device owner's uid boundary")

        # 2. explicit other user_id rejected
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.devices (user_id, name, platform, cert_sha256) "
            "VALUES ('{}', 'spoof', 'macos', '{}');"
        ).format(USER_B, "d" * 64), expect_ok=False)
        expect_rls_fail(p, "2: A cannot insert device with user_id = B (WITH CHECK)")

        # 3. select isolation + anon denied
        p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.devices;")
        check(lines(p) == ["0"], "3a: B sees 0 of A's devices")
        p = c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.devices;")
        check(lines(p) == ["1"], "3b: A sees own 1 device")
        p = c.as_role("anon", None, "SELECT count(*) FROM public.devices;", expect_ok=False)
        check(p.returncode != 0 and "permission denied" in p.stderr,
              "3c: anon SELECT on devices fails with permission denied")

        # 4. update/delete isolation
        p_b = c.as_role("authenticated", USER_B, (
            "WITH u AS (UPDATE public.devices SET name = 'hacked' "
            "WHERE cert_sha256 = '{}' RETURNING 1), "
            "d AS (DELETE FROM public.devices WHERE cert_sha256 = '{}' RETURNING 1) "
            "SELECT (SELECT count(*) FROM u), (SELECT count(*) FROM d);"
        ).format(CERT_A1, CERT_A1))
        check(lines(p_b)[-1] == "0|0", "4a: B UPDATE/DELETE on A's device affect 0 rows")
        p_a = c.as_role("authenticated", USER_A, (
            "UPDATE public.devices SET name = 'A-renamed' WHERE cert_sha256 = '{}';"
            "SELECT name FROM public.devices WHERE cert_sha256 = '{}';"
        ).format(CERT_A1, CERT_A1))
        check(lines(p_a)[-1] == "A-renamed", "4b: A can UPDATE own device name")

        p = c.as_role("authenticated", USER_A, "SELECT activity, activity_at FROM public.devices;")
        check(lines(p) == ["unknown|0"], "4c: old device registration has no activity")
        p = c.as_role("authenticated", USER_A, (
            "UPDATE public.devices SET activity='busy',activity_at=last_seen_at "
            "RETURNING activity, activity_at=last_seen_at;"))
        check(lines(p)[0] == "busy|t", "4d: active owner reports the current heartbeat")
        p = c.as_role("authenticated", USER_B,
                      "WITH r AS (UPDATE public.devices SET activity='suspending' RETURNING 1) SELECT count(*) FROM r;")
        check(lines(p) == ["0"], "4e: other account cannot change device activity")
        for assignment in ("activity='task title'", "activity_at=-1"):
            p = c.as_role("authenticated", USER_A,
                          "UPDATE public.devices SET " + assignment + ";", expect_ok=False)
            check(p.returncode != 0 and "check constraint" in p.stderr,
                  "4f: device activity rejects non-enum payloads and invalid timestamps")

        # Public endpoint keys share the devices RLS and must rotate atomically.
        p = c.as_role("authenticated", USER_A,
                      "UPDATE public.devices SET iroh_endpoint_id=repeat('1',64), "
                      "iroh_key_version=1, iroh_binding_sig='YWJj' RETURNING iroh_key_version;")
        check(lines(p) == ["1"], "iroh: active device accepts a complete public binding")
        p = c.as_role("authenticated", USER_B,
                      "SELECT count(iroh_endpoint_id) FROM public.devices;")
        check(lines(p) == ["0"], "iroh: cross-account binding is invisible")
        for assignment in ("iroh_binding_sig=null", "iroh_binding_sig='!!?!'",
                           "iroh_endpoint_id=repeat('2',64)", "iroh_key_version=0",
                           "iroh_binding_sig=null,iroh_endpoint_id=null,iroh_key_version=null"):
            p = c.as_role("authenticated", USER_A,
                          "UPDATE public.devices SET " + assignment + ";", expect_ok=False)
            check(p.returncode != 0, "iroh: reject invalid binding " + assignment)
        p = c.as_role("authenticated", USER_A,
                      "UPDATE public.devices SET iroh_endpoint_id=repeat('2',64), "
                      "iroh_key_version=2, iroh_binding_sig='YWJk' RETURNING iroh_key_version;")
        check(lines(p) == ["2"], "iroh: active device rotates its key")
        p = c.as_role("authenticated", USER_A,
                      "UPDATE public.devices SET iroh_key_version=1;", expect_ok=False)
        check("iroh key version conflict" in p.stderr, "iroh: rollback rejected")

        # 5. pairing_invites
        exp = 2000000000
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.pairing_invites "
            "(manager_host_id, space_id, code, expires_at) "
            "VALUES ('{}', '{}', '0123456789abcdef', {});\n"
            "SELECT count(*) FROM public.pairing_invites;"
        ).format(CERT_A1, SPACE, exp))
        check(lines(p)[-1] == "1", "5a: A inserts invite for own registered manager device")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.pairing_invites "
            "(manager_host_id, space_id, code, expires_at) "
            "VALUES ('{}', '{}', '0123456789abcdef', {});"
        ).format("e" * 64, SPACE, exp), expect_ok=False)
        expect_rls_fail(p, "5b: A cannot insert invite for unregistered manager_host_id")

        # 6. invite isolation
        p = c.as_role("authenticated", USER_B,
                      "SELECT count(*) FROM public.pairing_invites;")
        check(lines(p) == ["0"], "6a: B sees 0 of A's pairing_invites")
        p = c.as_role("authenticated", USER_B, (
            "WITH u AS (UPDATE public.pairing_invites SET consumed_at = 123 RETURNING 1) "
            "SELECT count(*) FROM u;"
        ))
        check(lines(p)[-1] == "0", "6b: B cannot consume/update A's invites (0 rows)")

        # 7. punch_signals
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.devices (name, platform, cert_sha256) "
            "VALUES ('A-phone', 'android', '{}');\n"
            "INSERT INTO public.punch_signals "
            "(from_cert, to_cert, kind, body, expires_at) "
            "VALUES ('{}', '{}', 'offer', '{}'::jsonb, {});\n"
            "SELECT count(*) FROM public.punch_signals;"
        ).format(CERT_A2, CERT_A1, CERT_A2, '{"sdp":"x"}', exp))
        check(lines(p)[-1] == "1", "7a: A inserts signal between own devices")

        # The broadcast contains only the receiving certificate. RLS checks
        # the requested channel and row, including Realtime's empty probe.
        signal_a = "oa-signal:" + USER_A
        signal_b = "oa-signal:" + USER_B
        def read_notifications(owner, topic, claims=None):
            return lines(c.as_role("authenticated" if owner else "anon", owner,
                f"set local realtime.topic = '{topic}'; select count(*) from realtime.messages;",
                claims=claims))

        messages = lines(c.psql("select topic, event, private, payload from realtime.messages"))
        check(messages == [f"{signal_a}|signal|t|" + json.dumps({"to_cert": CERT_A2})],
              "7a: exactly one private notification exposes only to_cert")
        check(read_notifications(USER_A, signal_a) == ["1"],
              "7a: owner can listen on its own topic")
        c.psql(f"""
            insert into realtime.messages(topic,extension)
                values ('{signal_a}','broadcast'), ('{signal_a}','presence'), ('{signal_b}','broadcast');
            create policy test_unrelated_read on realtime.messages for select using (true);
            create policy test_unrelated_write on realtime.messages for insert with check (true);
        """)
        check(read_notifications(USER_A, signal_a) == ["3"],
              "7a: owner sees both broadcast and presence probes")
        check(read_notifications(USER_A, signal_b) == ["0"]
              and read_notifications(USER_B, signal_a) == ["0"]
              and read_notifications(USER_A, 'other') == ["0"],
              "7a: requested topic and row must both match the owner")
        check(read_notifications(None, signal_a) == ["0"],
              "7a: anonymous user cannot join a signal topic")
        check(read_notifications(USER_A, signal_a, {"amr": []}) == ["0"],
              "7a: unapproved session cannot listen")
        for role, owner in (("anon", None), ("authenticated", USER_A)):
            forged = c.as_role(role, owner,
                f"insert into realtime.messages(topic,extension) values ('{signal_a}','broadcast');",
                expect_ok=False)
            expect_rls_fail(forged, "7a: clients cannot forge private notifications as " + role)
        c.psql("drop policy test_unrelated_read on realtime.messages; "
               "drop policy test_unrelated_write on realtime.messages;")
        def presence(owner, channel, claims=None, ok=False):
            return c.as_role("authenticated", owner, f"""
                set local realtime.topic = '{channel}';
                insert into realtime.messages(topic, extension) values ('{signal_a}','presence');
            """, claims=claims, expect_ok=ok)
        presence(USER_A, signal_a, ok=True)
        check(read_notifications(USER_A, signal_a) == ["4"],
              "7a: owner can publish presence without unrelated policies")
        expect_rls_fail(presence(USER_B, signal_a), "7a: cross-account presence denied")
        expect_rls_fail(presence(USER_A, signal_b), "7a: wrong presence topic denied")
        expect_rls_fail(presence(USER_A, signal_a, {"amr": []}), "7a: unauthorized presence denied")
        ready = "select public.onagents_signal_ready();"
        check(lines(c.as_role("authenticated", USER_A, ready)) == ["t"]
              and lines(c.as_role("authenticated", USER_A, ready, claims={"amr": []})) == ["f"]
              and c.as_role("anon", None, ready, expect_ok=False).returncode != 0,
              "7a: readiness requires a valid account session")
        c.psql("alter table public.punch_signals disable trigger onagents_notify_signal;")
        check(lines(c.as_role("authenticated", USER_A, ready)) == ["f"],
              "7a: disabled trigger signals fallback")
        c.psql("alter table public.punch_signals enable trigger onagents_notify_signal;")
        # Realtime maintenance cannot break polling fallback.
        c.psql("alter table realtime.messages add constraint test_unavailable check (false) not valid;")
        result = c.as_role("authenticated", USER_A, f"""
            insert into public.punch_signals (from_cert,to_cert,kind,body,expires_at)
            values ('{CERT_A1}','{CERT_A2}','retry','{{}}',{exp});
            delete from public.punch_signals where kind='retry' returning kind;
        """)
        check(lines(result) == ["retry"], "7a: notification failure preserves the signal row")
        c.psql("alter table realtime.messages drop constraint test_unavailable;")

        # Register B's device as superuser for setup, then test spoofing
        c.psql(
            "INSERT INTO public.devices (user_id, name, platform, cert_sha256) "
            "VALUES ('{}', 'B-pc', 'linux', '{}');".format(USER_B, CERT_B1)
        )
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.punch_signals "
            "(from_cert, to_cert, kind, body, expires_at) "
            "VALUES ('{}', '{}', 'offer', '{}'::jsonb, {});"
        ).format(CERT_B1, CERT_A1, '{"sdp":"spoof"}', exp), expect_ok=False)
        expect_rls_fail(p, "7b: A cannot spoof from_cert belonging to B")

        for label, frm, to in [
            ("to_cert from A", CERT_B1, CERT_A1),
            ("from_cert from A", CERT_A1, CERT_B1),
        ]:
            p = c.as_role("authenticated", USER_B, (
                "INSERT INTO public.punch_signals "
                "(from_cert, to_cert, kind, body, expires_at) "
                "VALUES ('{}', '{}', 'offer', '{}'::jsonb, {});"
            ).format(frm, to, '{"sdp":"x"}', exp), expect_ok=False)
            expect_rls_fail(p, "7c: B cannot insert signal with {}".format(label))

        p = c.as_role("authenticated", USER_B,
                      "SELECT count(*) FROM public.punch_signals;")
        check(lines(p) == ["0"], "7d: B sees 0 of A's punch_signals")

        p = c.psql(
            "SELECT has_table_privilege('authenticated', 'public.punch_signals', 'UPDATE');"
        )
        check(lines(p) == ["f"], "7e: authenticated lacks UPDATE privilege on punch_signals")
        p = c.as_role("authenticated", USER_A,
                      "UPDATE public.punch_signals SET kind = 'answer';", expect_ok=False)
        check(p.returncode != 0 and "permission denied" in p.stderr,
              "7f: UPDATE on punch_signals as A fails with permission denied")

        p = c.as_role("authenticated", USER_A, (
            "WITH d AS (DELETE FROM public.punch_signals RETURNING 1) "
            "SELECT count(*) FROM d;"
        ))
        check(lines(p)[-1] == "1", "7g: A can DELETE own signal")

        # 7h. agents ownership via device_id uuid FK and RLS
        dev_a1 = lines(c.psql("SELECT id FROM public.devices WHERE cert_sha256 = '{}';".format(CERT_A1)))[0]
        dev_a2 = lines(c.psql("SELECT id FROM public.devices WHERE cert_sha256 = '{}';".format(CERT_A2)))[0]
        dev_b1 = lines(c.psql("SELECT id FROM public.devices WHERE cert_sha256 = '{}';".format(CERT_B1)))[0]
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.agents (device_id, agent_key, name, workspace_id) "
            "VALUES ('{}', 'writer', '写作助手', 'default');\n"
            "SELECT count(*) FROM public.agents;"
        ).format(dev_a1))
        check(lines(p)[-1] == "1", "7h-a: A inserts agent with device_id FK to own device")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.agents (device_id, agent_key, name) "
            "VALUES ('{}', 'spoof', '挂载他人设备');"
        ).format(dev_b1), expect_ok=False)
        expect_rls_fail(p, "7h-b: A cannot bind an agent to B's device_id")
        p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.agents;")
        check(lines(p) == ["0"], "7h-c: B sees 0 of A's agents")
        p = c.as_role("anon", None, "SELECT count(*) FROM public.agents;", expect_ok=False)
        check(p.returncode != 0 and "permission denied" in p.stderr,
              "7h-d: anon SELECT on agents fails with permission denied")
        p = c.as_role("authenticated", USER_A, (
            "UPDATE public.agents SET workspace_id = 'writer-dir' WHERE agent_key = 'writer'; "
            "SELECT workspace_id FROM public.agents WHERE agent_key = 'writer';"
        ))
        check(lines(p)[-1] == "writer-dir", "7h-e: A updates own agent workspace_id")

        # Deleting device cascades to its agents via FK
        c.psql(
            "INSERT INTO public.agents (user_id, device_id, agent_key, name) "
            "VALUES ('{}', '{}', 'temp', '临时');".format(USER_A, dev_a2)
        )
        p = c.as_role("authenticated", USER_A, (
            "WITH d AS (DELETE FROM public.devices WHERE cert_sha256 = '{}' RETURNING 1) "
            "SELECT count(*) FROM d;"
        ).format(CERT_A2))
        check(lines(p)[-1] == "1", "4c: A can DELETE own device row")
        p = c.psql("SELECT count(*) FROM public.agents WHERE agent_key = 'temp';")
        check(lines(p) == ["0"], "4d: deleting device cascades delete to its agents (no orphans)")

        def commit_req(req, role="postgres"):
            body = "SELECT public.coordinator_commit($co${}$co$::jsonb);".format(json.dumps(req))
            if role == "postgres":
                return c.psql(body)
            return c.as_role(role, None, body)

        # 9. Agent groups, members, append-only events, tasks, steps, artifacts
        # After 0004, authenticated has SELECT-only on the 5 group data tables (+ events)
        # and no EXECUTE on coordinator_commit; all writes go through coordinator RPC.
        for label, sql in [
            ("groups INSERT", "INSERT INTO public.groups DEFAULT VALUES;"),
            ("group_members INSERT", "INSERT INTO public.group_members DEFAULT VALUES;"),
            ("group_events INSERT", "INSERT INTO public.group_events DEFAULT VALUES;"),
            ("tasks INSERT", "INSERT INTO public.tasks DEFAULT VALUES;"),
            ("task_steps INSERT", "INSERT INTO public.task_steps DEFAULT VALUES;"),
            ("artifacts INSERT", "INSERT INTO public.artifacts DEFAULT VALUES;"),
            ("groups UPDATE", "UPDATE public.groups SET group_id = group_id;"),
            ("group_members UPDATE", "UPDATE public.group_members SET group_id = group_id;"),
            ("group_events UPDATE", "UPDATE public.group_events SET group_id = group_id;"),
            ("tasks UPDATE", "UPDATE public.tasks SET group_id = group_id;"),
            ("task_steps UPDATE", "UPDATE public.task_steps SET group_id = group_id;"),
            ("artifacts UPDATE", "UPDATE public.artifacts SET group_id = group_id;"),
            ("groups DELETE", "DELETE FROM public.groups;"),
            ("group_members DELETE", "DELETE FROM public.group_members;"),
            ("group_events DELETE", "DELETE FROM public.group_events;"),
            ("tasks DELETE", "DELETE FROM public.tasks;"),
            ("task_steps DELETE", "DELETE FROM public.task_steps;"),
            ("artifacts DELETE", "DELETE FROM public.artifacts;"),
        ]:
            p = c.as_role("authenticated", USER_A, sql, expect_ok=False)
            check(p.returncode != 0 and "permission denied" in p.stderr,
                  "9-priv: authenticated direct {} denied".format(label))

        p = c.as_role("authenticated", USER_A,
                      "SELECT public.coordinator_commit('{}'::jsonb);", expect_ok=False)
        check(p.returncode != 0 and "permission denied" in p.stderr,
              "9-rpc: authenticated cannot EXECUTE coordinator_commit")

        p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.groups;")
        check(lines(p) == ["0"], "9c: B sees 0 of A's groups")

        # Create group as superuser (mirrors service_role group creation path).
        c.psql(
            "INSERT INTO public.groups (user_id, space_id, group_id, name, coordinator_device_id, lead_agent_id) "
            "VALUES ('{}', '{}', 'weekly', '周报小组', '{}', 'writer');".format(USER_A, SPACE, dev_a1)
        )
        p = c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.groups WHERE group_id = 'weekly';")
        check(lines(p)[-1] == "1", "9a: group readable by owner via SELECT RLS (created outside direct INSERT)")

        # 9d: member upsert works via coordinator_commit (service_role role) and not direct INSERT
        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "member_ops": [{"op": "upsert", "agent_id": "writer", "host_device_id": dev_a1, "duty": "editor"}],
            "event": None,
        }, role="service_role")
        check(p.returncode == 0 and '"ok": true' in p.stdout
              and lines(c.psql("SELECT count(*) FROM public.group_members WHERE group_id = 'weekly';")) == ["1"],
              "9d: coordinator_commit via service_role upserts group member")

        # 9e: coordinator_commit rejects host_device_id belonging to another user
        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "member_ops": [{"op": "upsert", "agent_id": "other", "host_device_id": dev_b1}],
        })
        check(p.returncode == 0 and '"INVALID_HOST_DEVICE"' in p.stdout,
              "9e: coordinator_commit rejects member bound to B's host_device_id (INVALID_HOST_DEVICE)")

        # 9f: happy-path event append via coordinator_commit assigns monotonic seq
        for evid, cid, text in [("evt-1", "cmd-1", "hi"), ("evt-2", "cmd-2", "ok")]:
            p = commit_req({
                "user_id": USER_A, "group_id": "weekly",
                "event": {
                    "event_id": evid, "task_id": None, "sender_kind": "user", "sender_id": USER_A,
                    "kind": "chat.message", "command_id": cid, "body": {"text": text},
                },
            })
            check(p.returncode == 0 and '"ok": true' in p.stdout,
                  "9f: coordinator_commit appends event {} ok".format(evid))
        p = c.psql("SELECT string_agg(event_id || ':' || seq, ',' ORDER BY seq) FROM public.group_events;")
        check(lines(p) == ["evt-1:1,evt-2:2"], "9f-b: group_events seq is 1,2 via coordinator_commit")

        # 9g/9h: unique constraints still enforced on direct SQL writes
        p = c.psql(
            "INSERT INTO public.group_events (user_id, group_id, seq, event_id, sender_kind, sender_id, kind) "
            "VALUES ('{}', 'weekly', 2, 'evt-dup', 'agent', 'writer', 'agent.reply');".format(USER_A),
            expect_ok=False,
        )
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9g: duplicate (group_id, seq) rejected by unique constraint")

        p = c.psql(
            "INSERT INTO public.group_events (user_id, group_id, seq, event_id, sender_kind, sender_id, kind, command_id) "
            "VALUES ('{}', 'weekly', 3, 'evt-3', 'agent', 'writer', 'agent.reply', 'cmd-1');".format(USER_A),
            expect_ok=False,
        )
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9h: duplicate command_id rejected (idempotent command dedup)")

        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "event": {
                "event_id": "evt-conflict", "sender_kind": "user", "sender_id": USER_A,
                "kind": "chat.message", "command_id": "cmd-1", "body": {"text": "different"},
            },
        })
        check(p.returncode == 0 and '"COMMAND_CONFLICT"' in p.stdout,
              "9h-b: coordinator_commit returns COMMAND_CONFLICT for reused command_id with new content")

        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "event": {
                "event_id": "evt-spoof", "sender_kind": "user", "sender_id": USER_B,
                "kind": "chat.message", "command_id": "cmd-spoof", "body": {"text": "x"},
            },
        })
        check(p.returncode == 0 and '"SENDER_MISMATCH"' in p.stdout,
              "9i: coordinator_commit rejects user event sender_id != user_id (SENDER_MISMATCH)")

        for tbl in ("group_members", "group_events", "tasks", "task_steps", "artifacts", "groups"):
            p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.{};".format(tbl))
            check(lines(p) == ["0"], "9m: B sees 0 of A's {}".format(tbl))

        # 9k: coordinator_commit happy path creates task, step and versioned artifact
        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "task_ops": [{"op": "insert", "task_id": "t-1", "goal": "完成周报", "acceptance": "",
                          "assignee_agent_id": "writer", "status": "queued", "epoch": 1}],
            "step_ops": [{"op": "insert", "task_id": "t-1", "step_id": "s-1", "epoch": 1, "attempt": 1,
                          "assignee_agent_id": "writer", "depends_on": [], "status": "pending"}],
            "artifact_op": {"op": "insert_version", "task_id": "t-1", "artifact_id": "report-v",
                            "title": "v1", "status": "submitted"},
            "event": {
                "event_id": "evt-task-1", "task_id": "t-1", "sender_kind": "user", "sender_id": USER_A,
                "kind": "task.created", "command_id": "cmd-task-1", "body": {"goal": "完成周报"},
            },
        })
        check(p.returncode == 0 and '"ok": true' in p.stdout,
              "9k: coordinator_commit creates task, step and versioned artifact")
        check(lines(c.psql(
            "SELECT (SELECT count(*) FROM public.tasks), (SELECT count(*) FROM public.task_steps), "
            "(SELECT count(*) FROM public.artifacts);"
        )) == ["1|1|1"], "9k-b: task/step/artifact rows persisted via coordinator_commit")

        p = c.psql(
            "INSERT INTO public.task_steps (user_id, group_id, task_id, step_id, epoch, attempt, assignee_agent_id) "
            "VALUES ('{}', 'weekly', 't-1', 's-1', 1, 1, 'writer');".format(USER_A),
            expect_ok=False,
        )
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9l: duplicate (task_id, epoch, step_id, attempt) rejected by unique constraint")

        # 9n: independent expired-step lease sweep in SQL coordinator_sweep_expired
        now_epoch = int(lines(c.psql("SELECT extract(epoch from now())::bigint;"))[0])
        p = commit_req({
            "user_id": USER_A, "group_id": "weekly",
            "task_ops": [{"op": "update", "task_id": "t-1",
                          "patch": {"status": "running", "claimed_by_device_id": dev_a1,
                                    "lease_expires_at": now_epoch + 3600}}],
            "step_ops": [{"op": "update", "task_id": "t-1", "step_id": "s-1", "epoch": 1, "attempt": 1,
                          "expected_status": "pending",
                          "patch": {"status": "running", "claimed_by_device_id": dev_a1,
                                    "lease_expires_at": now_epoch + 60}}],
        })
        check(p.returncode == 0 and '"ok": true' in p.stdout, "9n-a: claimed task and step lease for sweep test")
        c.psql("UPDATE public.task_steps SET lease_expires_at = {} WHERE task_id = 't-1' AND epoch = 1;"
               .format(now_epoch - 10))
        p = c.as_role("service_role", None, "SELECT public.coordinator_sweep_expired(100);")
        check(p.returncode == 0 and '"step_leases_reset"' in p.stdout,
              "9n-b: service_role can execute coordinator_sweep_expired")
        sweep_row = lines(c.psql(
            "SELECT t.status, t.epoch, s.status, s.attempt, s.lease_expires_at IS NULL, s.claimed_by_device_id IS NULL "
            "FROM public.tasks t JOIN public.task_steps s ON s.task_id = t.task_id AND s.epoch = t.epoch "
            "WHERE t.task_id = 't-1' AND s.step_id = 's-1';"
        ))
        check(sweep_row == ["running|1|pending|2|t|t"],
              "9n-c: expired step reset to pending with attempt+1 while task lease and epoch stay intact")

        # 10. idempotency of full migration chain
        for path in MIGRATIONS:
            with open(path, encoding="utf-8") as migration:
                c.psql(migration.read())
        # Use the deployment entry point to exercise the same files a second
        # time. The cluster listens only on the temporary loopback port.
        url = f"postgresql://postgres:local%40test@127.0.0.1:{c.port}/postgres?sslmode=disable"
        program = os.path.join(ROOT, "apps/coordinator/scripts/apply-migrations.py")
        rerun = subprocess.run([sys.executable, program], env=dict(c.env(), SUPABASE_DB_URL=url),
                               capture_output=True, text=True, timeout=60)
        if rerun.returncode:
            raise AssertionError(rerun.stderr)
        check(True, "the coordinator deployment script reapplies its base and archive authorization in one transaction")
        check(True, "10: re-applying full migration chain a second time succeeds cleanly")

        # Verify hardened devices_update_own policy survived full chain re-apply
        pol = lines(c.psql(
            "SELECT qual, with_check FROM pg_policies "
            "WHERE schemaname = 'public' AND tablename = 'devices' AND policyname = 'devices_update_own';"
        ))
        check(len(pol) == 1 and pol[0].count("revoked_at IS NULL") == 2,
              "11a: devices_update_own policy has revoked_at is null in USING and WITH CHECK")

        # 11b. 0005 relay/session tables: SELECT own only, all client writes denied
        c.psql(
            "INSERT INTO public.relay_envelopes "
            "(user_id, from_device_id, to_device_id, envelope_id, kind, payload_b64, created_at, expires_at) "
            "VALUES ('{ua}', '{da}', '{da}', 'env-1', 'relay.test', 'aGk=', 1700000000, 2000000000);"
            "INSERT INTO public.agent_sessions (user_id, session_uid, origin_device_id, updated_at) "
            "VALUES ('{ua}', 'sess-1', '{da}', 1700000000);"
            "INSERT INTO public.agent_session_events "
            "(user_id, origin_device_id, session_uid, seq, task_id, revision, kind, step, created, attempt, draft, task_data) "
            "VALUES ('{ua}', '{da}', 'sess-1', 1, 1, 1, 1, 0, 1700000000, 1, 0, '{{\"k\":1}}'::jsonb);"
            .format(ua=USER_A, da=dev_a1)
        )
        for tbl in ("relay_envelopes", "agent_sessions", "agent_session_events"):
            p = c.as_role("authenticated", USER_A, "SELECT count(*) FROM public.{};".format(tbl))
            check(lines(p)[-1] == "1", "11b: A can SELECT own row in {}".format(tbl))
            p_b = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.{};".format(tbl))
            check(lines(p_b) == ["0"], "11c: B cannot SELECT A's rows in {} (0 rows)".format(tbl))
            for verb_sql, op_name in [
                ("INSERT INTO public.{} DEFAULT VALUES;".format(tbl), "INSERT"),
                ("UPDATE public.{} SET user_id = user_id;".format(tbl), "UPDATE"),
                ("DELETE FROM public.{};".format(tbl), "DELETE"),
            ]:
                p_w = c.as_role("authenticated", USER_A, verb_sql, expect_ok=False)
                check(p_w.returncode != 0 and "permission denied" in p_w.stderr,
                      "11d: authenticated {} on {} is denied".format(op_name, tbl))

        # 11e. service_role can still write 0005 tables
        p = c.as_role("service_role", None,
                      "INSERT INTO public.agent_sessions (user_id, session_uid, origin_device_id, updated_at) "
                      "VALUES ('{}', 'sess-b', '{}', 1700000001);".format(USER_B, dev_b1))
        check(p.returncode == 0, "11e: service_role can insert into agent_sessions")

        # Task erasure must never affect another source or re-create a
        # deleted session via an in-flight page of late events.
        origin = lines(c.psql(f"""
            insert into public.devices(user_id,name,platform,cert_sha256)
              values('{USER_A}','preserved','linux','{'a7'*32}') returning id;
        """))[0]
        c.psql(f"""
            insert into public.agent_sessions(user_id,session_uid,origin_device_id,updated_at)
              values('{USER_A}','keep-me','{origin}',404);
        """)
        inspect = f"select public.onagents_task_copies('{dev_a1}');"
        review = json.loads(c.as_role("authenticated", USER_A, inspect).stdout)
        check(review == {"device_id":dev_a1, "generation":"initial",
                         "sessions":1, "events":1, "deleted":False},
              "12a: owner sees only counts for the selected origin")
        erase = f"select public.onagents_task_copies('{dev_a1}','{json.dumps(review)}'::jsonb);"
        for role, owner, claims in [
            ("anon", None, None), ("service_role", None, None), ("authenticated", USER_B, None),
            ("authenticated", USER_A, {"amr":[{"method":"password"}]}),
            ("authenticated", USER_A, {"client_id":"third-party"}),
        ]:
            p = c.as_role(role, owner, erase, expect_ok=False, claims=claims)
            check(p.returncode != 0, "12b: erasure requires the owner's own GitHub session")
        c.psql(f"""
            insert into public.agent_sessions(user_id,session_uid,origin_device_id,updated_at)
              values('{USER_A}','also-remove','{dev_a1}',101);
        """)
        p = c.as_role("authenticated", USER_A, erase, expect_ok=False)
        check(p.returncode != 0 and 'refresh task copy review' in p.stderr,
              "12c: changed counts invalidate the review and preserve all rows")
        review = json.loads(c.as_role("authenticated", USER_A, inspect).stdout)
        erase = f"select public.onagents_task_copies('{dev_a1}','{json.dumps(review)}'::jsonb);"
        deleted = json.loads(c.as_role("authenticated", USER_A, erase).stdout)
        generation = deleted["generation"]
        counts = lines(c.psql("""
            select (select count(*) from public.agent_sessions),
                   (select count(*) from public.agent_session_events),
                   (select count(*) from public.relay_envelopes);
        """))
        check(deleted["deleted"] and len(generation) == 32 and deleted["sessions"] == 2 and
              deleted["events"] == 1 and counts == ["2|0|1"],
              "12d: atomic cleanup leaves another user, another device and encrypted mail intact")
        insert_late = f"""
            insert into public.agent_sessions(user_id,session_uid,origin_device_id,updated_at)
              values('{USER_A}','new-but-late','{dev_a1}',808);
        """
        insert_event = f"""
            insert into public.agent_session_events(user_id,origin_device_id,session_uid,seq,
                task_id,revision,kind,step,created,attempt,draft,task_data)
              values('{USER_A}','{dev_a1}','sess-1',4,1,2,1,2,333,0,0,'{{}}');
        """
        for sql in (insert_late, insert_event):
            p = c.as_role("service_role", None, sql, expect_ok=False)
            check(p.returncode != 0 and 'retired task copy generation' in p.stderr,
                  "12e: a delayed upload cannot restore an erased session or event")
        fresh_uid = 's_' + generation + '_' + 'd' * 32
        c.as_role("service_role", None, insert_late.replace('new-but-late',fresh_uid) +
                  insert_event.replace('sess-1',fresh_uid))
        p = c.as_role("authenticated", USER_A, erase, expect_ok=False)
        check(p.returncode != 0 and
              json.loads(c.as_role("authenticated", USER_A, inspect).stdout)["events"] == 1,
              "12f: old confirmation cannot erase freshly authorized content")
        for role in ("authenticated", "anon", "service_role"):
            p = c.as_role(role, USER_A if role == 'authenticated' else None,
                          "select * from onagents_task_private.generations;",expect_ok=False)
            check(p.returncode != 0, "12g: copy generations cannot be queried or changed directly")

        review = json.loads(c.as_role("authenticated", USER_A, inspect).stdout)
        c.race_erase_and_push(
            f"select public.onagents_task_copies('{dev_a1}','{json.dumps(review)}'::jsonb);",
            insert_late.replace('new-but-late', 's_' + generation + '_' + 'e' * 32))
        check(json.loads(c.as_role("authenticated", USER_A, inspect).stdout)["sessions"] == 0,
              "12i: a concurrent, previously valid upload leaves no task copies")

        check(lines(c.as_role("authenticated", USER_A,
            f"update public.devices set client_info=jsonb_build_object('arch','arm64') "
            f"where id='{dev_a1}' returning client_info->>'arch';")) == ["arm64"],
              "active device accepts client metadata")
        for value in ["'[]'::jsonb", "jsonb_build_object('os',repeat('x',2049))"]:
            p = c.as_role("authenticated", USER_A,
                f"update public.devices set client_info={value} where id='{dev_a1}';", expect_ok=False)
            check(p.returncode != 0 and "devices_client_info_check" in p.stderr,
                  "client metadata must be an object of at most 2048 bytes")

        session = "12345678-1234-1234-1234-123456789abc"
        target = lines(c.as_role("authenticated", USER_A,
            "insert into public.devices(name,platform,cert_sha256) "
            "values ('remote','linux',repeat('d',64)) returning id;",
            claims={"session_id": session}))[0]

        def remove(device=target, cert="d"*64, current=dev_a1, owner=USER_A, claims=None):
            sql = f"select public.remove_account_device('{device}','{cert}','{current}');"
            return lines(c.as_role("authenticated", owner, sql, claims=claims))

        check(remove(current=target) == ["f"] and remove(claims={"session_id": session}) == ["f"],
              "device removal rejects self and the target's enrollment session")
        check(remove(cert=CERT_A1) == ["f"] and remove(current=dev_b1) == ["f"]
              and remove(current=dev_b1, owner=USER_B) == ["f"]
              and remove(claims={"amr": [{"method": "password"}]}) == ["f"],
              "device removal checks certificate, both owners and GitHub authorization")
        check(remove() == ["t"] and remove() == ["f"] and remove(dev_a1, CERT_A1, target) == ["f"],
              "device removal revokes once and rejects a revoked current device")
        expect_rls_fail(c.as_role("authenticated", USER_A,
            "insert into public.devices(name,platform,cert_sha256) values ('remote','linux',repeat('d',64)) "
            "on conflict(user_id,cert_sha256) do update set last_seen_at=excluded.last_seen_at, revoked_at=null;",
            expect_ok=False), "heartbeat cannot revive a removed device")
        check(lines(c.as_role("authenticated", USER_A,
            f"delete from public.devices where id='{target}'; "
            f"select revoked_at > 0 from public.devices where id='{target}';")) == ["t"],
              "the revoked certificate survives a direct delete")

        # 11f. devices revocation: active update allowed; revoked row cannot be updated/un-revoked by owner
        p = c.as_role("authenticated", USER_A, (
            "UPDATE public.devices SET name = 'active-ok' WHERE id = '{}';"
            "SELECT name FROM public.devices WHERE id = '{}';"
        ).format(dev_a1, dev_a1))
        check(lines(p)[-1] == "active-ok", "11f-a: active device owner can still UPDATE own device row")

        p = c.as_role("authenticated", USER_A, (
            "UPDATE public.devices SET revoked_at = 12345 WHERE id = '{}';"
        ).format(dev_a1), expect_ok=False)
        check(p.returncode != 0 and "row-level security" in p.stderr
              and lines(c.psql("SELECT revoked_at IS NULL FROM public.devices WHERE id = '{}';".format(dev_a1))) == ["t"],
              "11f-b: active owner cannot self-revoke (WITH CHECK revoked_at is null)")

        c.psql("UPDATE public.devices SET revoked_at = 1700000123 WHERE id = '{}';".format(dev_a1))
        p = c.as_role("authenticated", USER_A, (
            "UPDATE public.devices SET revoked_at = NULL, name = 'unrevoked' WHERE id = '{}';"
        ).format(dev_a1))
        readback = lines(c.psql("SELECT revoked_at, name FROM public.devices WHERE id = '{}';".format(dev_a1)))
        check(p.returncode == 0 and readback == ["1700000123|active-ok"],
              "11f-c: after revoke, authenticated un-revoke/rename affects 0 rows and revoked_at stays set")

        p = c.as_role("authenticated", USER_A, (
            "WITH u AS (UPDATE public.devices SET activity = 'idle' WHERE id = '{}' RETURNING 1) "
            "SELECT count(*) FROM u;"
        ).format(dev_a1))
        check(lines(p) == ["0"], "11f: revoked device cannot publish activity")

        p = c.as_role("service_role", None,
                      "UPDATE public.devices SET revoked_at = 1700000456 WHERE id = '{}';".format(dev_a1))
        check(p.returncode == 0 and lines(c.psql(
            "SELECT revoked_at FROM public.devices WHERE id = '{}';".format(dev_a1))) == ["1700000456"],
            "11f-d: service_role can still update revoked_at on a revoked device")

        check(c.as_role("authenticated", USER_A, inspect, expect_ok=False).returncode != 0,
              "12j: an inactive device cannot manage task copies")
        from test_archive_roles import check_archive_roles
        check_archive_roles(c, USER_A, USER_B)
        print("\nALL SUPABASE RLS CHECKS PASSED")
        return 0
    finally:
        cluster.stop()
        # Confirm nothing is left listening/running from this temp cluster
        leftover = subprocess.run(
            ["pgrep", "-f", cluster.data], capture_output=True, text=True
        )
        if leftover.stdout.strip():
            print("WARNING: leftover postgres pids: " + leftover.stdout.strip(),
                  file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())
