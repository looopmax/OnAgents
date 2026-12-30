"""Opt-in integration stack with the production coordinator, PostgREST and RLS.

The Auth issuer and transient WebSocket are local. This module never consumes a project URL, API
credential or existing user's session. All services bind to loopback.
"""
from contextlib import ExitStack
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import threading
import time
from urllib.parse import urlsplit
import uuid

import jwt  # PyJWT 2

from account_fixture import AccountFixture, ANON_KEY, _NAMESPACE

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tool"))
from test_supabase_rls import Cluster, MIGRATIONS, pick_free_port


def terminate(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


class PostgrestFixture(AccountFixture):
    def _issue_access(self, user_id):
        uid = uuid.UUID(user_id)
        self.pg.psql(f"insert into auth.users (id) values ('{uid}') on conflict do nothing;")
        return self._access(str(uid), str(uuid.uuid4()))

    def _access(self, user_id, session_id):
        token = jwt.encode({
            "sub": user_id, "session_id": session_id, "role": "authenticated",
            "exp": int(time.time()) + 3600, "amr": [{"method": "oauth"}],
            "app_metadata": {"provider": "github", "providers": ["github"]},
            "jti": str(uuid.uuid4()),
        }, self._secret, algorithm="HS256")
        self._sessions[token] = session_id
        return token

    def _renew(self, refresh):
        # This synthetic issuer must rotate both credentials. Reusing the
        # original signed token would cut off an otherwise healthy long run.
        with self._lock:
            current = self._refresh_tokens.pop(refresh, None)
            if not current:
                return None
            owner, previous = current
            user = self._users[owner]
            session_id = self._sessions.pop(previous)
            token = self._access(user["id"], session_id)
            renewed = secrets.token_urlsafe(32)
            self._tokens[token] = owner
            self._refresh_tokens[renewed] = (owner, token)
            self._renewed.add(session_id)
            return {"access_token": token, "user": user, "refresh_token": renewed, "expires_in": 3600}

    def renewal_count(self):
        with self._lock:
            return len(self._renewed)

    def __enter__(self):
        with ExitStack() as stack:
            self.pg = Cluster()
            stack.callback(self.pg.stop)
            self.pg.start()
            self.pg.bootstrap()
            # PostgREST sets request.jwt.claims, not the legacy per-claim GUC.
            self.pg.psql("""
                create or replace function auth.uid() returns uuid language sql stable as
                  $$ select (auth.jwt()->>'sub')::uuid $$;
                create role authenticator login noinherit;
                grant anon, authenticated, service_role to authenticator;
                alter default privileges in schema public grant all on tables to service_role;
                alter default privileges in schema public grant all on sequences to service_role;
            """)
            for migration in MIGRATIONS:
                self.pg.psql(Path(migration).read_text())
            # This is a fresh disposable database, never a deployed project.
            if os.environ.get("ONAGENTS_TEST_SCHEMA", "0010") == "0010":
                self.pg.psql((ROOT / "supabase/pending/20261231001000_device_only_tasks.sql").read_text())
            self._secret = secrets.token_hex(32)
            self._sessions = {}
            self._renewed = set()
            # The local coordinator is a subprocess scoped to this fixture.
            service_lifetime = 5 * 3600 if os.environ.get("ONAGENTS_TEST_SOAK") == "1" else 3600
            self._service = jwt.encode({"role": "service_role", "exp": int(time.time()) + service_lifetime},
                                       self._secret, algorithm="HS256")
            self._rest = pick_free_port()
            env = {k: v for k, v in os.environ.items() if k in ("PATH", "LANG", "LD_LIBRARY_PATH")}
            rest = subprocess.Popen(["postgrest", "+RTS", "-N2", "-RTS"], env={
                **env, "PGRST_SERVER_HOST": "127.0.0.1", "PGRST_SERVER_PORT": str(self._rest),
                "PGRST_DB_URI": f"postgres://authenticator@127.0.0.1:{self.pg.port}/postgres",
                "PGRST_DB_ANON_ROLE": "anon", "PGRST_JWT_SECRET": self._secret,
                "PGRST_LOG_LEVEL": "error", "PGRST_DB_SCHEMAS": "public",
            }, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
            stack.callback(terminate, rest)
            limit = time.monotonic() + 10
            while rest.poll() is None:
                try:
                    status, _ = self.request(self._rest, "GET", "/", {}, None)
                    if status == 200:
                        break
                except OSError:
                    pass
                if time.monotonic() > limit:
                    raise RuntimeError("Local PostgREST did not become ready")
                time.sleep(0.05)
            else:
                raise RuntimeError("Local PostgREST process failed")
            self._server = ThreadingHTTPServer(("127.0.0.1", 0), self.gateway())
            self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
            self._thread.start()
            stack.callback(super().__exit__)
            edge = subprocess.Popen(["node", str(Path(__file__).with_name("coordinator_server.mjs"))],
                                    env={**env, "SUPABASE_URL": self.url,
                                         "SUPABASE_SERVICE_ROLE_KEY": self._service},
                                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
            stack.callback(terminate, edge)
            self._edge = int(edge.stdout.readline())
            status, response = self.request(self._edge, "GET", "/health", {}, None)
            if status != 200 or response.get("service") != "onagents-coordinator":
                raise RuntimeError("Local Edge entry point did not become ready")
            self._stack = stack.pop_all()
        return self

    def __exit__(self, *_exc):
        self._stack.close()

    @staticmethod
    def request(port, method, path, headers, data):
        conn = HTTPConnection("127.0.0.1", port, timeout=30)
        try:
            conn.request(method, path, headers=headers, body=data)
            response = conn.getresponse()
            payload = response.read()
            return response.status, json.loads(payload) if payload else None
        finally:
            conn.close()

    def gateway(self):
        fx = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                pass

            def handle(self):
                try:
                    super().handle()
                except (BrokenPipeError, ConnectionResetError):
                    self.close_connection = True

            def reply(self, code, obj):
                data = json.dumps(obj).encode() if obj is not None else b""
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                if data:
                    self.wfile.write(data)

            def route(self):
                target = urlsplit(self.path)
                if target.path == "/realtime/v1/websocket":
                    return fx.live.serve(self, fx, ANON_KEY)
                raw = self.rfile.read(int(self.headers.get("Content-Length", "0"))) or None
                body = json.loads(raw) if raw else {}
                key = self.headers.get("apikey")
                if key not in (ANON_KEY, fx._service):
                    return self.reply(403, {})
                bearer = self.headers.get("Authorization", "")
                if target.path == "/auth/v1/user" and self.command == "GET":
                    token = bearer.removeprefix("Bearer ")
                    owner = fx._tokens.get(token)
                    if owner:
                        try:
                            jwt.decode(token, fx._secret, algorithms=["HS256"])
                        except jwt.InvalidTokenError:
                            return self.reply(401, {})
                    return self.reply(200, fx._users[owner]) if owner else self.reply(401, {})
                if self.path == "/auth/v1/token?grant_type=refresh_token" and self.command == "POST":
                    refresh = body.get("refresh_token")
                    renewed = fx._renew(refresh) if isinstance(refresh, str) else None
                    return self.reply(200, renewed) if renewed else self.reply(401, {})
                if fx._audit and key == ANON_KEY:
                    fx._audit.observe(self.command, self.path, body)
                headers = {k: self.headers[k] for k in ("Authorization", "Prefer", "Content-Type", "Accept")
                           if k in self.headers}
                if target.path.startswith("/rest/v1/"):
                    if target.path == "/rest/v1/agents" and self.command == "GET" and fx.directory_offline:
                        return self.reply(503, {})
                    code, result = fx.request(fx._rest, self.command, self.path[len("/rest/v1"):], headers, raw)
                    if target.path == "/rest/v1/devices" and self.command == "POST" and code == 403:
                        fx.revocation_observed.set()
                elif target.path == "/functions/v1/coordinator":
                    code, result = fx.request(fx._edge, self.command, self.path, headers, raw)
                else:
                    return self.reply(404, {})
                return self.reply(code, result)

            do_GET = do_POST = do_PATCH = do_DELETE = route

        return Handler

    def revoke(self, owner, device_id):
        uid, did = uuid.uuid5(_NAMESPACE, owner), uuid.UUID(device_id)
        return bool(self.pg.psql(f"""update public.devices set revoked_at = extract(epoch from now())::bigint
            where user_id = '{uid}' and id = '{did}' returning id;""").stdout.strip())

    def task_rows(self):
        tables = ("groups", "group_members", "group_events", "tasks", "task_steps",
                  "artifacts", "agent_sessions", "agent_session_events", "relay_envelopes")
        counts = " + ".join(f"(select count(*) from public.{table})" for table in tables)
        return int(self.pg.psql(f"select {counts};").stdout)

    def seed_legacy(self, device):
        # Simulate old records with the local fixture owner, outside the app
        # roles and only after proving all nine tables were empty.
        if self.task_rows():
            raise RuntimeError("unexpected stored task data")
        uid, did = uuid.uuid5(_NAMESPACE, "shared"), uuid.UUID(device)
        self.pg.psql(f"""
            insert into public.agent_sessions(user_id,session_uid,origin_device_id,updated_at)
              values('{uid}', 'legacy-demo', '{did}', 123);
            insert into public.agent_session_events(user_id,origin_device_id,session_uid,seq,
                task_id,revision,kind,step,created,attempt,draft,task_data)
              values('{uid}','{did}','legacy-demo',1,1,1,1,0,123,1,0,'{{}}');
        """)
        return self.task_rows() == 2
