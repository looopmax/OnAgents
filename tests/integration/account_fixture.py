#!/usr/bin/env python3
"""In-process, loopback-only Supabase Auth/PostgREST fixture for integration tests.

The fixture creates disposable GitHub-shaped users and stores only in-memory
directory rows. ``sign_in`` writes the Host-compatible session file under the
provided HOME and returns its path. No real account, credentials, or network
service is used.
"""
from __future__ import annotations

import json
import base64
import hashlib
import hmac
import os
import re
from http.server import BaseHTTPRequestHandler
from pathlib import Path
import secrets
import ssl
import threading
import time
import uuid
from typing import TYPE_CHECKING
from urllib.parse import parse_qs, urlencode, urlsplit

from loopback_server import LoopbackServer
from realtime_fixture import LiveHub

if TYPE_CHECKING:
    from account_audit import AccountAudit


ANON_KEY = "sb_publishable_local_fixture"
_NAMESPACE = uuid.UUID("a74afee2-7157-4d4a-9e2e-c18336ae2e90")


class AccountFixture:
    """Disposable Supabase-compatible account and directory server.

    Usage::

        with AccountFixture() as fx:
            session_path = fx.sign_in(Path("/tmp/host-a"), "same-owner")

    The server binds only to 127.0.0.1 and chooses an ephemeral port.
    """

    def __init__(self, audit: AccountAudit | None = None) -> None:
        self._audit = audit
        self._lock = threading.RLock()
        self.live = LiveHub()
        self._users: dict[str, dict[str, object]] = {}
        self._tokens: dict[str, str] = {}  # access token -> owner key
        self._refresh_tokens: dict[str, tuple[str, str]] = {}  # refresh token -> (owner, access token)
        self._devices: list[dict[str, object]] = []
        self._agents: list[dict[str, object]] = []
        self.directory_offline = False
        self.revocation_observed = threading.Event()
        self._server: LoopbackServer | None = None
        self._thread: threading.Thread | None = None
        self._safari_server: LoopbackServer | None = None
        self._safari_thread: threading.Thread | None = None
        self._safari_owner: str | None = None
        self._safari_codes: dict[str, str] = {}
        self._safari_access: set[str] = set()
        self._safari_counts = {"denied": 0, "issued": 0, "exchanged": 0, "logged_out": 0}

    def __enter__(self) -> "AccountFixture":
        fixture = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args: object) -> None:
                pass

            def handle(self) -> None:
                try:
                    super().handle()
                except (BrokenPipeError, ConnectionResetError):
                    # A Host can be killed during a heartbeat or drop the old
                    # connection during the account-switch test.
                    self.close_connection = True

            def _reply(self, data: object = None, status: int = 200,
                       prefer: str | None = None) -> None:
                payload = b"" if status == 204 else json.dumps(data).encode("utf-8")
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                if prefer and "return=representation" in prefer:
                    self.send_header("Preference-Applied", "return=representation")
                self.end_headers()
                if payload:
                    self.wfile.write(payload)

            def _body(self) -> object:
                length = int(self.headers.get("Content-Length", "0"))
                raw = self.rfile.read(length) if length else b"{}"
                try:
                    return json.loads(raw)
                except (ValueError, UnicodeDecodeError):
                    return None

            def _owner(self, *, require_apikey: bool = True) -> str | None:
                if require_apikey and self.headers.get("apikey") != ANON_KEY:
                    return None
                auth = self.headers.get("Authorization", "")
                if not auth.startswith("Bearer "):
                    return None
                token = auth[7:]
                with fixture._lock:
                    return fixture._tokens.get(token)

            @staticmethod
            def _matches(row: dict[str, object], query: dict[str, list[str]]) -> bool:
                for key, expressions in query.items():
                    if key in ("select", "order", "limit", "offset", "on_conflict"):
                        continue
                    if not expressions:
                        continue
                    expression = expressions[-1]
                    if expression.startswith("eq."):
                        wanted = expression[3:]
                        actual = row.get(key)
                        if wanted == "null":
                            if actual is not None:
                                return False
                        elif str(actual) != wanted:
                            return False
                    elif expression.startswith("neq."):
                        wanted = expression[4:]
                        if str(row.get(key)) == wanted:
                            return False
                    elif expression.startswith("gt."):
                        wanted = expression[3:]
                        try:
                            if float(row.get(key, "nan")) <= float(wanted):
                                return False
                        except (TypeError, ValueError):
                            return False
                    elif expression == "is.null":
                        if row.get(key) is not None:
                            return False
                    elif expression == "not.is.null":
                        if row.get(key) is None:
                            return False
                    else:
                        # Unknown filters fail closed instead of widening a query.
                        return False
                return True

            @staticmethod
            def _selected(row: dict[str, object], query: dict[str, list[str]]) -> dict[str, object]:
                select = query.get("select", ["*"])[-1]
                if select == "*" or not select:
                    return dict(row)
                columns = [part.strip() for part in select.split(",") if part.strip()]
                return {column: row[column] for column in columns if column in row}

            def _rest(self, method: str) -> None:
                owner = self._owner()
                if owner is None:
                    return self._reply({"message": "JWT or API key required"}, 401)
                uri = urlsplit(self.path)
                parts = uri.path.strip("/").split("/")
                if len(parts) != 3 or parts[:2] != ["rest", "v1"]:
                    return self._reply({"message": "not found"}, 404)
                table = parts[2]
                body = self._body() if method in ("POST", "PATCH") else None
                if fixture._audit:
                    fixture._audit.observe(method, self.path, body)
                if method == "GET" and table == "agents" and fixture.directory_offline:
                    return self._reply({"message": "directory unavailable"}, 503)
                if table in ("devices", "agents"):
                    rows = fixture._devices if table == "devices" else fixture._agents
                else:
                    if method == "GET":
                        return self._reply([])
                    return self._reply({"message": "unsupported fixture table"}, 404)
                query = parse_qs(uri.query, keep_blank_values=True)
                with fixture._lock:
                    user_id = str(fixture._users[owner]["id"])
                    visible = [row for row in rows if row.get("user_id") == user_id]
                    if method == "GET":
                        result = [row for row in visible if self._matches(row, query)]
                        order = query.get("order", [""])[-1]
                        if order:
                            column, _, direction = order.partition(".")
                            result.sort(key=lambda row: row.get(column, 0), reverse=direction == "desc")
                        try:
                            offset = max(0, int(query.get("offset", ["0"])[-1]))
                            limit = max(0, int(query.get("limit", [str(len(result))])[-1]))
                        except ValueError:
                            return self._reply({"message": "invalid limit or offset"}, 400)
                        result = result[offset:offset + limit]
                        return self._reply([self._selected(row, query) for row in result])

                    if method == "POST":
                        payloads = body if isinstance(body, list) else [body]
                        if any(not isinstance(row, dict) for row in payloads):
                            return self._reply({"message": "object body required"}, 400)
                        inserted: list[dict[str, object]] = []
                        for raw in payloads:
                            row = dict(raw)
                            if row.get("user_id") not in (None, user_id):
                                return self._reply({"message": "row violates account ownership"}, 403)
                            row["user_id"] = user_id
                            now = int(time.time())
                            if table == "devices":
                                cert = row.get("cert_sha256")
                                if not isinstance(cert, str) or len(cert) != 64 or any(c not in "0123456789abcdef" for c in cert):
                                    return self._reply({"message": "invalid cert_sha256"}, 400)
                                current = next((item for item in visible if item.get("cert_sha256") == cert), None)
                                if current is not None and current.get("revoked_at") is not None:
                                    fixture.revocation_observed.set()
                                    return self._reply({"message": "device revoked"}, 403)
                                row.setdefault("name", "Test Host")
                                row.setdefault("platform", "Linux")
                                row.setdefault("endpoints", [])
                                row.setdefault("space_id", "")
                                row.setdefault("last_seen_at", now)
                                if current is None:
                                    row.setdefault("activity", "unknown")
                                    row.setdefault("activity_at", 0)
                                row.setdefault("revoked_at", None)
                                if current is None:
                                    row.update({"id": str(uuid.uuid4()), "created_at": now})
                                    rows.append(row)
                                else:
                                    current.update(row)
                                    row = current
                            else:
                                device_id = row.get("device_id")
                                device = next((d for d in fixture._devices
                                               if d.get("user_id") == user_id and d.get("id") == device_id), None)
                                key = row.get("agent_key")
                                if device is None or not isinstance(key, str) or not key or len(key) > 64 or any(not (c.isascii() and (c.isalnum() or c in "_-")) for c in key):
                                    return self._reply({"message": "invalid or unowned agent device/key"}, 400)
                                current = next((item for item in visible
                                                if item.get("device_id") == device_id and item.get("agent_key") == key), None)
                                row.setdefault("name", key)
                                row.setdefault("workspace_id", "default")
                                if current is None:
                                    row.update({"id": str(uuid.uuid4()), "created_at": now})
                                    rows.append(row)
                                else:
                                    current.update(row)
                                    row = current
                            inserted.append(dict(row))
                        prefer = self.headers.get("Prefer", "")
                        if "return=representation" in prefer:
                            return self._reply(inserted, 201, prefer)
                        return self._reply([], 201)

                    matches = [row for row in visible if self._matches(row, query)]
                    if method == "PATCH":
                        if not isinstance(body, dict):
                            return self._reply({"message": "object body required"}, 400)
                        if body.get("user_id") not in (None, user_id):
                            return self._reply({"message": "row violates account ownership"}, 403)
                        if table == "agents" and "device_id" in body:
                            if not any(d.get("user_id") == user_id and d.get("id") == body["device_id"]
                                       for d in fixture._devices):
                                return self._reply({"message": "agent device is not owned by account"}, 403)
                        if table == "devices" and "cert_sha256" in body:
                            if any(d is not row and d.get("cert_sha256") == body["cert_sha256"] for d in visible):
                                return self._reply({"message": "duplicate device certificate"}, 409)
                        for row in matches:
                            row.update(body)
                            row["user_id"] = user_id
                        prefer = self.headers.get("Prefer", "")
                        if "return=representation" in prefer:
                            return self._reply([self._selected(row, query) for row in matches], 200, prefer)
                        return self._reply(None, 204)
                    if method == "DELETE":
                        for row in matches:
                            rows.remove(row)
                        prefer = self.headers.get("Prefer", "")
                        return self._reply([dict(row) for row in matches] if "return=representation" in prefer else [], 200)
                    return self._reply({"message": "method not allowed"}, 405)

            def do_GET(self) -> None:
                uri = urlsplit(self.path)
                if uri.path == "/realtime/v1/websocket":
                    return fixture.live.serve(self, fixture, ANON_KEY)
                if self.headers.get("apikey") != ANON_KEY:
                    return self._reply({}, 403)
                if uri.path == "/auth/v1/user":
                    owner = self._owner()
                    if owner is None:
                        return self._reply({}, 401)
                    with fixture._lock:
                        return self._reply(fixture._users[owner])
                if uri.path.startswith("/rest/v1/"):
                    return self._rest("GET")
                return self._reply({}, 404)

            def do_POST(self) -> None:
                if self.headers.get("apikey") != ANON_KEY:
                    return self._reply({}, 403)
                uri = urlsplit(self.path)
                if uri.path == "/auth/v1/token" and uri.query == "grant_type=refresh_token":
                    body = self._body()
                    refresh = body.get("refresh_token") if isinstance(body, dict) else None
                    with fixture._lock:
                        credentials = fixture._refresh_tokens.get(refresh) if isinstance(refresh, str) else None
                        if credentials is None:
                            return self._reply({}, 401)
                        owner, access_token = credentials
                        return self._reply({"access_token": access_token,
                                            "refresh_token": refresh,
                                            "expires_in": 3600, "user": fixture._users[owner]})
                if uri.path == "/auth/v1/token" and uri.query == "grant_type=pkce":
                    body = self._body()
                    code = body.get("auth_code") if isinstance(body, dict) else None
                    verifier = body.get("code_verifier") if isinstance(body, dict) else None
                    if not isinstance(code, str) or not isinstance(verifier, str):
                        return self._reply({}, 400)
                    challenge = base64.urlsafe_b64encode(hashlib.sha256(
                        verifier.encode("ascii", errors="ignore")).digest()).decode("ascii").rstrip("=")
                    with fixture._lock:
                        expected = fixture._safari_codes.get(code)
                        if (expected and "rejected_old" in fixture._safari_counts
                                and not hmac.compare_digest(expected, challenge)):
                            fixture._safari_counts["rejected_old"] += 1
                            del fixture._safari_codes[code]
                            return self._reply({"error": "invalid_grant"}, 400)
                        if (not re.fullmatch(r"[A-Za-z0-9_-]{43,128}", verifier)
                                or expected is None or not hmac.compare_digest(expected, challenge)):
                            return self._reply({}, 401)
                        del fixture._safari_codes[code]
                        owner = fixture._safari_owner
                        if owner is None or owner not in fixture._users:
                            return self._reply({}, 401)
                        access_token = fixture._issue_access(str(fixture._users[owner]["id"]))
                        refresh_token = secrets.token_urlsafe(32)
                        fixture._tokens[access_token] = owner
                        fixture._refresh_tokens[refresh_token] = (owner, access_token)
                        fixture._safari_access.add(access_token)
                        fixture._safari_counts["exchanged"] += 1
                        user = fixture._users[owner]
                    return self._reply({"access_token": access_token,
                                        "refresh_token": refresh_token,
                                        "expires_in": 3600, "user": user})
                if uri.path == "/auth/v1/logout" and uri.query == "scope=local":
                    authorization = self.headers.get("Authorization", "")
                    access_token = authorization[7:] if authorization.startswith("Bearer ") else ""
                    with fixture._lock:
                        if access_token not in fixture._safari_access:
                            return self._reply({}, 401)
                        fixture._safari_access.remove(access_token)
                        fixture._tokens.pop(access_token, None)
                        for refresh_token, (_, token) in list(fixture._refresh_tokens.items()):
                            if token == access_token:
                                del fixture._refresh_tokens[refresh_token]
                        fixture._safari_counts["logged_out"] += 1
                    return self._reply(None, 204)
                if uri.path == "/functions/v1/coordinator":
                    body = self._body()
                    if fixture._audit:
                        fixture._audit.observe("POST", self.path, body)
                    return self._reply({}, 404)
                if uri.path.startswith("/rest/v1/"):
                    return self._rest("POST")
                return self._reply({}, 404)

            def do_PATCH(self) -> None:
                self._rest("PATCH")

            def do_DELETE(self) -> None:
                self._rest("DELETE")

        self._server = LoopbackServer(Handler)
        self._server.daemon_threads = True
        self._thread = threading.Thread(target=self._server.serve_forever,
                                        name="account-fixture", daemon=True)
        self._thread.start()
        return self

    @property
    def url(self) -> str:
        if self._server is None:
            raise RuntimeError("AccountFixture must be entered before use")
        return f"http://127.0.0.1:{self._server.server_port}"

    def _issue_access(self, user_id: str) -> str:
        return secrets.token_urlsafe(32)

    def sign_in(self, home: Path, owner: str) -> Path:
        """Create/return this owner's Host session at the supplied HOME."""
        if self._server is None:
            raise RuntimeError("AccountFixture must be entered before sign_in")
        owner = str(owner)
        user_id = str(uuid.uuid5(_NAMESPACE, owner))
        with self._lock:
            self._users[owner] = {
                "id": user_id,
                "user_metadata": {"user_name": owner, "full_name": owner},
                "app_metadata": {"provider": "github"},
                "identities": [{"provider": "github"}],
            }
            access_token = self._issue_access(user_id)
            refresh_token = secrets.token_urlsafe(32)
            self._tokens[access_token] = owner
            self._refresh_tokens[refresh_token] = (owner, access_token)
            session = {
                "provider": "github",
                "supabase_url": self.url,
                "anon_key": ANON_KEY,
                "refresh_token": refresh_token,
                "access_token": access_token,
                "expires_at": int(time.time()) + 3600,
                "user_id": user_id,
            }
        path = Path(home) / ".local" / "share" / "onagents" / "supabase-account.json"
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        if os.name == "posix":
            path.parent.chmod(0o700)
        path.write_text(json.dumps(session), encoding="utf-8")
        if os.name == "posix":
            path.chmod(0o600)
        return path

    def start_safari(self, cert: Path, key: Path, owner: str, *, interrupt_first=False) -> str:
        """Start the opt-in loopback TLS authorization endpoint for Safari tests."""
        if self._server is None:
            raise RuntimeError("AccountFixture must be entered before Safari auth")
        if self._safari_server is not None:
            raise RuntimeError("Safari authorization endpoint is already running")
        cert, key = Path(cert), Path(key)
        if not cert.is_file() or not key.is_file():
            raise FileNotFoundError("temporary Safari TLS certificate and key are required")
        with self._lock:
            if str(owner) not in self._users:
                raise ValueError("Safari fixture owner must be an existing test account")
            self._safari_owner = str(owner)
            self._safari_codes.clear()
            self._safari_access.clear()
            self._safari_counts = {"denied": 0, "issued": 0, "exchanged": 0, "logged_out": 0}
            if interrupt_first:
                self._safari_counts.update(interrupted=0, rejected_old=0, reused_cookie=0)
        seen: set[str] = set()
        # A short-lived marker for the disposable browser only. No account data.
        marker = "oa_session_probe=" + secrets.token_hex(12)
        delayed_code = secrets.token_urlsafe(32)
        fixture = self
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(certfile=str(cert), keyfile=str(key))

        class SafariHandler(BaseHTTPRequestHandler):
            def log_message(self, *_args: object) -> None:
                pass

            def _reply(self, status: int, location: str | None = None) -> None:
                self.send_response(status)
                if location is not None:
                    self.send_header("Location", location)
                    if interrupt_first and "error=access_denied" in location:
                        self.send_header("Set-Cookie", marker + "; Path=/auth; Max-Age=180; Secure; HttpOnly; SameSite=Lax")
                self.send_header("Content-Length", "0")
                self.end_headers()

            def do_GET(self) -> None:
                uri = urlsplit(self.path)
                if uri.path != "/auth/v1/authorize":
                    return self._reply(404)
                query = parse_qs(uri.query, keep_blank_values=True)
                required = ("provider", "redirect_to", "code_challenge_method", "code_challenge")
                if (set(query) != set(required) or any(len(query[name]) != 1 for name in required)
                        or query["provider"][0] != "github"
                        or query["redirect_to"][0] != "http://127.0.0.1:53682/auth/callback"
                        or query["code_challenge_method"][0] != "s256"
                        or not re.fullmatch(r"[A-Za-z0-9_-]{43}", query["code_challenge"][0])):
                    return self._reply(400)
                challenge = query["code_challenge"][0]
                with fixture._lock:
                    # Each retry needs a new PKCE verifier. The first page can
                    # deliberately omit the redirect until after app termination.
                    if challenge in seen:
                        return self._reply(400)
                    seen.add(challenge)
                    if interrupt_first and len(seen) == 1:
                        fixture._safari_codes[delayed_code] = challenge
                        fixture._safari_counts["interrupted"] += 1
                        return self._reply(200)
                    if interrupt_first and len(seen) == 2:
                        location = query["redirect_to"][0] + "?" + urlencode({"code": delayed_code})
                    elif fixture._safari_counts["denied"] == 0:
                        fixture._safari_counts["denied"] += 1
                        location = query["redirect_to"][0] + "?error=access_denied"
                    else:
                        code = secrets.token_urlsafe(32)
                        fixture._safari_codes[code] = challenge
                        if interrupt_first and marker in self.headers.get("Cookie", "").split("; "):
                            fixture._safari_counts["reused_cookie"] += 1
                        fixture._safari_counts["issued"] += 1
                        location = query["redirect_to"][0] + "?" + urlencode({"code": code})
                self._reply(302, location)

            def do_POST(self) -> None:
                return self._reply(405)

            def do_PUT(self) -> None:
                return self._reply(405)

            def do_DELETE(self) -> None:
                return self._reply(405)

        server = LoopbackServer(SafariHandler)
        server.daemon_threads = True
        server.socket = context.wrap_socket(server.socket, server_side=True)
        thread = threading.Thread(target=server.serve_forever, name="safari-auth-fixture", daemon=True)
        thread.start()
        self._safari_server, self._safari_thread = server, thread
        return f"https://127.0.0.1:{server.server_port}"

    def safari_status(self) -> dict[str, int]:
        with self._lock:
            return dict(self._safari_counts)

    def revoke(self, owner: str, device_id: str) -> bool:
        """Mark an owned device revoked; return whether the row was found."""
        owner = str(owner)
        with self._lock:
            row = next((d for d in self._devices
                        if d.get("user_id") == str(uuid.uuid5(_NAMESPACE, owner))
                        and d.get("id") == device_id), None)
            if row is None:
                return False
            row["revoked_at"] = int(time.time())
            return True

    def task_rows(self):
        # The in-memory fixture has only the device and profile tables.
        return 0

    def __exit__(self, *_exc: object) -> None:
        self.live.close()
        if self._safari_server is not None:
            self._safari_server.shutdown()
            self._safari_server.server_close()
            self._safari_server = None
        if self._safari_thread is not None:
            self._safari_thread.join(timeout=2)
            self._safari_thread = None
        if self._server is not None:
            self._server.shutdown()
            self._server.server_close()
            self._server = None
        if self._thread is not None:
            self._thread.join(timeout=2)
            self._thread = None


if __name__ == "__main__":
    # Small standalone check, kept intentionally local and dependency-free.
    import tempfile
    from urllib.request import Request, urlopen

    with tempfile.TemporaryDirectory() as temp, AccountFixture() as fx:
        session_path = fx.sign_in(Path(temp), "smoke-owner")
        session = json.loads(session_path.read_text(encoding="utf-8"))
        assert session_path.stat().st_mode & 0o777 == 0o600
        request = Request(fx.url + "/rest/v1/devices", method="POST",
                          data=json.dumps({"cert_sha256": "a" * 64}).encode(),
                          headers={"apikey": ANON_KEY,
                                   "Authorization": "Bearer " + session["access_token"],
                                   "Content-Type": "application/json"})
        with urlopen(request) as response:
            assert json.loads(response.read()) == []
        print("account fixture smoke check passed")
