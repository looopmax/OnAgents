"""Opt-in Safari PKCE route for the disposable local account service."""
from __future__ import annotations

import base64
import hashlib
import json
import os
from pathlib import Path
import ssl
import subprocess
import tempfile
import unittest
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, HTTPSHandler, Request, build_opener

from account_fixture import ANON_KEY, AccountFixture


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *_args):
        return None


def _challenge(verifier: str) -> str:
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    return base64.urlsafe_b64encode(digest).decode("ascii").rstrip("=")


class DeviceDirectoryTests(unittest.TestCase):
    def test_endpoint_patch_projection_readback_and_revocation(self):
        with tempfile.TemporaryDirectory() as temp, AccountFixture() as fx:
            root = Path(temp)
            owner = json.loads(fx.sign_in(root / "desktop", "shared").read_text())
            peer = json.loads(fx.sign_in(root / "mobile", "shared").read_text())
            other = json.loads(fx.sign_in(root / "other", "unrelated").read_text())
            opener = build_opener()

            def devices(session, method, query="", data=None):
                req = Request(fx.url + "/rest/v1/devices" + query, method=method,
                              data=json.dumps(data).encode() if data is not None else None,
                              headers={"apikey": ANON_KEY, "Content-Type": "application/json",
                                       "Authorization": "Bearer " + session["access_token"],
                                       "Prefer": "return=representation"})
                with opener.open(req, timeout=3) as response:
                    return json.load(response)

            cert = "a" * 64
            heartbeat = {"cert_sha256": cert}
            device = devices(owner, "POST", data=heartbeat)[0]["id"]
            query = f"?id=eq.{device}&cert_sha256=eq.{cert}&revoked_at=is.null&select=id"
            binding = {"iroh_endpoint_id": "b" * 64, "iroh_binding_sig": "YWJj",
                       "iroh_key_version": 1}
            self.assertEqual(devices(other, "PATCH", query, binding), [])
            self.assertEqual(devices(owner, "PATCH", query, binding), [{"id": device}])
            devices(owner, "POST", data=heartbeat)
            fields = "?select=iroh_endpoint_id,iroh_binding_sig,iroh_key_version"
            self.assertEqual(devices(peer, "GET", fields), [binding])
            self.assertEqual(devices(other, "GET", fields), [])
            self.assertTrue(fx.revoke("shared", device))
            self.assertEqual(devices(owner, "PATCH", query, binding), [])


class SafariFixtureTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="oa-safari-fixture-")
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.cert = root / "cert.pem"
        self.key = root / "key.pem"
        # A runner may point LibreSSL at an incompatible Homebrew profile.
        # Only this child process needs the disposable loopback certificate.
        profile = root / "loopback.cnf"
        profile.write_text(
            "[req]\nprompt=no\ndistinguished_name=dn\nx509_extensions=server\n"
            "[dn]\nCN=127.0.0.1\n[server]\nsubjectAltName=IP:127.0.0.1\n"
            "basicConstraints=critical,CA:FALSE\nextendedKeyUsage=serverAuth\n",
            encoding="ascii",
        )
        subprocess.run([
            "openssl", "req", "-config", str(profile), "-x509", "-newkey", "rsa:2048", "-nodes",
            "-keyout", str(self.key), "-out", str(self.cert), "-days", "1",
        ], check=True, env={**os.environ, "OPENSSL_CONF": str(profile)},
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        self.fixture = AccountFixture().__enter__()
        self.addCleanup(self.fixture.__exit__, None, None, None)
        self.owner_session = json.loads(self.fixture.sign_in(root / "seed", "shared").read_text())
        self.owner = self.owner_session["user_id"]
        self.safari = self.fixture.start_safari(self.cert, self.key, "shared")
        self.context = ssl.create_default_context(cafile=str(self.cert))
        self.redirects = build_opener(HTTPSHandler(context=self.context), _NoRedirect)

    def _authorize(self, verifier: str) -> str:
        request = Request(self._authorization_url(verifier))
        with self.assertRaises(HTTPError) as response:
            self.redirects.open(request, timeout=3)
        self.assertEqual(response.exception.code, 302)
        return response.exception.headers["Location"]

    def _authorization_url(self, verifier: str) -> str:
        query = (
            "provider=github&redirect_to=http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback"
            "&code_challenge_method=s256&code_challenge=" + _challenge(verifier)
        )
        return self.safari + "/auth/v1/authorize?" + query

    def _exchange(self, code: str, verifier: str):
        body = json.dumps({"auth_code": code, "code_verifier": verifier}).encode()
        request = Request(
            self.fixture.url + "/auth/v1/token?grant_type=pkce",
            data=body,
            headers={"apikey": ANON_KEY, "Content-Type": "application/json"},
            method="POST",
        )
        try:
            with self.redirects.open(request, timeout=3) as response:
                return response.status, json.loads(response.read() or b"{}")
        except HTTPError as error:
            return error.code, json.loads(error.read() or b"{}")

    def test_denial_pkce_exchange_replay_logout_and_loopback_only_surface(self):
        verifier = "a" * 64
        valid_url = self._authorization_url(verifier)
        for invalid_url in (
            valid_url.replace("provider=github", "provider=email"),
            valid_url.replace("53682", "53683"),
            valid_url.replace("code_challenge_method=s256", "code_challenge_method=plain"),
            valid_url.replace(_challenge(verifier), "short"),
        ):
            with self.assertRaises(HTTPError) as rejected:
                self.redirects.open(Request(invalid_url), timeout=3)
            self.assertEqual(rejected.exception.code, 400)
        wrong_method = Request(
            self.safari + "/auth/v1/authorize", data=b"{}", method="POST",
        )
        with self.assertRaises(HTTPError) as rejected:
            self.redirects.open(wrong_method, timeout=3)
        self.assertEqual(rejected.exception.code, 405)
        denied = self._authorize("d" * 64)
        self.assertIn("error=access_denied", denied)
        with self.assertRaises(HTTPError) as duplicate:
            self.redirects.open(Request(self._authorization_url("d" * 64)), timeout=3)
        self.assertEqual(duplicate.exception.code, 400)
        code_location = self._authorize(verifier)
        self.assertIn("?code=", code_location)
        code = code_location.split("?code=", 1)[1]

        status, _ = self._exchange(code, "b" * 64)
        self.assertEqual(status, 401)
        status, token = self._exchange(code, verifier)
        self.assertEqual(status, 200)
        self.assertEqual(token["user"]["id"], self.owner)
        self.assertNotEqual(token["access_token"], token["refresh_token"])
        self.assertNotEqual(token["access_token"], self.owner_session["access_token"])
        self.assertNotEqual(token["refresh_token"], self.owner_session["refresh_token"])
        self.assertEqual(self._exchange(code, verifier)[0], 401)

        user_request = Request(
            self.fixture.url + "/auth/v1/user",
            headers={"apikey": ANON_KEY, "Authorization": "Bearer " + token["access_token"]},
        )
        with self.fixture_http(user_request) as response:
            self.assertEqual(json.loads(response.read())["id"], self.owner)

        logout = Request(
            self.fixture.url + "/auth/v1/logout?scope=local",
            data=b"{}",
            headers={"apikey": ANON_KEY, "Authorization": "Bearer " + token["access_token"]},
            method="POST",
        )
        with self.fixture_http(logout) as response:
            self.assertEqual(response.status, 204)
        with self.assertRaises(HTTPError) as expired:
            self.fixture_http(user_request)
        self.assertEqual(expired.exception.code, 401)
        mac_request = Request(
            self.fixture.url + "/auth/v1/user",
            headers={"apikey": ANON_KEY,
                     "Authorization": "Bearer " + self.owner_session["access_token"]},
        )
        with self.fixture_http(mac_request) as response:
            self.assertEqual(json.loads(response.read())["id"], self.owner)
        self.assertEqual(self.fixture.safari_status(), {
            "denied": 1, "issued": 1, "exchanged": 1, "logged_out": 1,
        })

        invalid = Request(self.safari + "/auth/v1/user")
        with self.assertRaises(HTTPError) as response:
            self.redirects.open(invalid, timeout=3)
        self.assertEqual(response.exception.code, 404)

    def fixture_http(self, request):
        from urllib.request import urlopen
        return urlopen(request, timeout=3)


if __name__ == "__main__":
    unittest.main()
