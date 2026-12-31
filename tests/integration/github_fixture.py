#!/usr/bin/env python3
"""Local PKCE test provider for a disposable Linux HOME, never a real account."""
import base64
import hashlib
import json
from http.server import BaseHTTPRequestHandler
import secrets
from urllib.parse import parse_qs, urlsplit

from loopback_server import LoopbackServer

RETURN = "http://127.0.0.1:53682/auth/callback"
USER = {"id": "11111111-1111-4111-8111-111111111111",
        "user_metadata": {"user_name": "lin-demo", "full_name": "林夏"},
        "app_metadata": {"provider": "github"}, "identities": [{"provider": "github"}]}
KEY = "sb_publishable_local_fixture"
TOKENS = {"access_token": "test-access", "refresh_token": "test-refresh", "user": USER, "expires_in": 3600}
CHALLENGES = {}


class TestProvider(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data=None, status=200):
        payload = json.dumps(data).encode() if data is not None else b""
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        uri = urlsplit(self.path)
        if uri.path == "/auth/v1/authorize":
            params = parse_qs(uri.query)
            if (params.get("provider") != ["github"] or params.get("redirect_to") != [RETURN]
                    or params.get("code_challenge_method") != ["s256"] or not params.get("code_challenge")):
                return self.reply({}, 400)
            code = secrets.token_urlsafe()
            CHALLENGES[code] = params["code_challenge"][0]
            self.send_response(302)
            self.send_header("Location", RETURN + "?code=" + code)
            self.end_headers()
            print("Local authorization returned a code", flush=True)
            return
        if self.headers.get("apikey") != KEY:
            return self.reply({}, 403)
        if uri.path == "/auth/v1/user" and self.headers.get("Authorization") == "Bearer test-access":
            return self.reply(USER)
        if uri.path.startswith("/rest/v1/"):
            return self.reply([])
        self.reply({}, 404)

    def do_POST(self):
        if self.headers.get("apikey") != KEY:
            return self.reply({}, 403)
        data = json.loads(self.rfile.read(int(self.headers.get("content-length", 0))) or b"{}")
        if self.path == "/auth/v1/token?grant_type=pkce":
            verifier = data.get("code_verifier", "").encode()
            challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier).digest()).rstrip(b"=").decode()
            if not verifier or CHALLENGES.pop(data.get("auth_code"), None) != challenge:
                return self.reply({}, 400)
            print("Verified one-time PKCE exchange", flush=True)
            return self.reply(TOKENS)
        if self.path == "/auth/v1/token?grant_type=refresh_token" and data.get("refresh_token") == "test-refresh":
            return self.reply(TOKENS)
        if self.path == "/auth/v1/logout?scope=local":
            print("Signed out", flush=True)
            return self.reply(status=204)
        if self.path.startswith("/rest/v1/"):
            return self.reply([])
        if self.path.startswith("/functions/v1/coordinator"):
            return self.reply({"ok": True, "groups": []})
        self.reply({}, 404)


if __name__ == "__main__":
    server = LoopbackServer(TestProvider)
    print(json.dumps({"supabase_url": f"http://127.0.0.1:{server.server_port}", "anon_key": KEY}), flush=True)
    server.serve_forever()
