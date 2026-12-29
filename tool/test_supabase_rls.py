#!/usr/bin/env python3
"""Verify Supabase RLS migration on a temporary local PostgreSQL 16 cluster."""

import os
import shutil
import socket
import subprocess
import sys
import tempfile

PG_BIN = "/opt/homebrew/opt/postgresql@16/bin"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATION_DIR = os.path.join(ROOT, "supabase", "migrations")
MIGRATIONS = [
    os.path.join(MIGRATION_DIR, "20261229000100_supabase_account_punch.sql"),
    os.path.join(MIGRATION_DIR, "20261229000200_agent_groups.sql"),
    os.path.join(MIGRATION_DIR, "20261229000300_harden_table_grants.sql"),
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
        return os.path.join(PG_BIN, name)

    def start(self):
        env = dict(os.environ, LC_ALL="C", LANG="C")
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
                universal_newlines=True,
            )
            self.started = False
        shutil.rmtree(self.base, ignore_errors=True)

    def psql(self, sql, expect_ok=True):
        cmd = [
            self.bin("psql"), "-X", "-q", "-A", "-t",
            "-v", "ON_ERROR_STOP=1",
            "-h", "127.0.0.1", "-p", str(self.port),
            "-U", "postgres", "-d", "postgres",
        ]
        proc = subprocess.run(
            cmd, input=sql, capture_output=True, text=True, timeout=30
        )
        if expect_ok and proc.returncode != 0:
            raise AssertionError(
                "psql failed (rc={}):\nSQL:\n{}\nSTDOUT:\n{}\nSTDERR:\n{}".format(
                    proc.returncode, sql, proc.stdout, proc.stderr
                )
            )
        return proc

    def as_role(self, role, sub, body, expect_ok=True):
        claim = "SET LOCAL request.jwt.claim.sub = '{}';\n".format(sub) if sub else ""
        sql = (
            "BEGIN;\n"
            "SET LOCAL ROLE {};\n"
            "{}\n"
            "{}\n"
            "COMMIT;\n"
        ).format(role, claim, body)
        return self.psql(sql, expect_ok=expect_ok)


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

        c.psql(
            "CREATE ROLE anon NOLOGIN NOSUPERUSER NOBYPASSRLS;\n"
            "CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOBYPASSRLS;\n"
            "CREATE SCHEMA auth;\n"
            "CREATE TABLE auth.users (id uuid primary key);\n"
            "GRANT USAGE ON SCHEMA auth TO authenticated, anon;\n"
            "GRANT SELECT ON auth.users TO authenticated;\n"
            "CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS "
            "$$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;\n"
        )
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
            c.psql(open(path).read())
        check(True, "both migrations applied unchanged via psql ON_ERROR_STOP=1")

        expected_tables = [
            "agents", "artifacts", "devices", "group_events", "group_members",
            "groups", "pairing_invites", "profiles", "punch_signals", "task_steps", "tasks",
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
            "all eleven public tables have RLS enabled (pg_class.relrowsecurity)",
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

        # 9. Agent groups, members, append-only events, tasks, steps, artifacts
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.groups (space_id, group_id, name, coordinator_device_id, lead_agent_id) "
            "VALUES ('{}', 'weekly', '周报小组', '{}', 'writer');"
        ).format(SPACE, dev_a1))
        check(p.returncode == 0, "9a: A creates group with own coordinator device_id")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.groups (space_id, group_id, name, coordinator_device_id) "
            "VALUES ('{}', 'bad-coord', '坏协调器', '{}');"
        ).format(SPACE, dev_b1), expect_ok=False)
        expect_rls_fail(p, "9b: A cannot set coordinator_device_id belonging to B")
        p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.groups;")
        check(lines(p) == ["0"], "9c: B sees 0 of A's groups")

        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_members (group_id, agent_id, host_device_id, duty, joined_seq) "
            "VALUES ('weekly', 'writer', '{}', 'editor', 0);"
        ).format(dev_a1))
        check(p.returncode == 0, "9d: A adds group member bound to own host_device_id")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_members (group_id, agent_id, host_device_id) "
            "VALUES ('weekly', 'other', '{}');"
        ).format(dev_b1), expect_ok=False)
        expect_rls_fail(p, "9e: A cannot bind group member to B's host_device_id")

        # group_events append-only + dedup
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_events "
            "(group_id, seq, event_id, sender_kind, sender_id, kind, command_id, body) VALUES "
            "('weekly', 1, 'evt-1', 'user', '{}', 'chat.message', 'cmd-1', '{{\"text\":\"hi\"}}'::jsonb), "
            "('weekly', 2, 'evt-2', 'agent', 'writer', 'agent.reply', 'cmd-2', '{{\"text\":\"ok\"}}'::jsonb);"
        ).format(USER_A))
        check(p.returncode == 0, "9f: A appends two ordered group events")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_events "
            "(group_id, seq, event_id, sender_kind, sender_id, kind) "
            "VALUES ('weekly', 2, 'evt-dup', 'agent', 'writer', 'agent.reply');"
        ), expect_ok=False)
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9g: duplicate (group_id, seq) rejected by unique constraint")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_events "
            "(group_id, seq, event_id, sender_kind, sender_id, kind, command_id) "
            "VALUES ('weekly', 3, 'evt-3', 'agent', 'writer', 'agent.reply', 'cmd-1');"
        ), expect_ok=False)
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9h: duplicate command_id rejected (idempotent command dedup)")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.group_events "
            "(group_id, seq, event_id, sender_kind, sender_id, kind) "
            "VALUES ('weekly', 3, 'evt-spoof', 'user', '{}', 'chat.message');"
        ).format(USER_B), expect_ok=False)
        expect_rls_fail(p, "9i: user event sender_id must equal auth.uid()")
        for verb in ("UPDATE public.group_events SET kind = 'x';", "DELETE FROM public.group_events;"):
            p = c.as_role("authenticated", USER_A, verb, expect_ok=False)
            check(p.returncode != 0 and "permission denied" in p.stderr,
                  "9j: group_events immutable to authenticated ({})".format(verb.split()[0]))

        # tasks, task_steps, artifacts
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.tasks (group_id, task_id, goal, assignee_agent_id) "
            "VALUES ('weekly', 't-1', '完成周报', 'writer');"
            "INSERT INTO public.task_steps (group_id, task_id, step_id, epoch, attempt, assignee_agent_id) "
            "VALUES ('weekly', 't-1', 's-1', 1, 1, 'writer');"
            "INSERT INTO public.artifacts (group_id, task_id, artifact_id, version, status) "
            "VALUES ('weekly', 't-1', 'report-v', 1, 'submitted');"
        ))
        check(p.returncode == 0, "9k: A creates task, step and versioned artifact in group")
        p = c.as_role("authenticated", USER_A, (
            "INSERT INTO public.task_steps (group_id, task_id, step_id, epoch, attempt, assignee_agent_id) "
            "VALUES ('weekly', 't-1', 's-1', 1, 1, 'writer');"
        ), expect_ok=False)
        check(p.returncode != 0 and "duplicate key" in p.stderr,
              "9l: duplicate (task_id, epoch, step_id, attempt) rejected")
        for tbl in ("group_members", "group_events", "tasks", "task_steps", "artifacts"):
            p = c.as_role("authenticated", USER_B, "SELECT count(*) FROM public.{};".format(tbl))
            check(lines(p) == ["0"], "9m: B sees 0 of A's {}".format(tbl))

        # 10. idempotency of full migration chain
        for path in MIGRATIONS:
            c.psql(open(path).read())
        check(True, "10: re-applying both migrations a second time succeeds cleanly")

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
