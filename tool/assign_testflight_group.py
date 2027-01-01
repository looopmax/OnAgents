#!/usr/bin/env python3
"""Assign an uploaded TestFlight build to the internal beta group by default.

Uses only the Python standard library plus the openssl binary available on
macOS runners. Requires ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY and
BUILD_NUMBER in the environment. Set ONAGENTS_ASSIGN_DRY_RUN=1 to inspect
what would happen without mutating App Store Connect.
"""

from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = os.environ.get("ONAGENTS_IOS_BUNDLE_ID", "dev.looopmax.onagents")
GROUP_NAME = os.environ.get("ONAGENTS_BETA_GROUP_NAME", "OnAgents Internal")
DRY_RUN = os.environ.get("ONAGENTS_ASSIGN_DRY_RUN", "") == "1"
TIMEOUT_SECONDS = int(os.environ.get("ONAGENTS_ASSIGN_TIMEOUT_SECONDS", "1200"))


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der: bytes) -> bytes:
    i = 2
    if der[1] & 0x80:
        i = 3
    if der[i] != 0x02:
        raise RuntimeError("unexpected ECDSA signature format")
    len_r = der[i + 1]
    r = der[i + 2:i + 2 + len_r].lstrip(b"\x00")
    i = i + 2 + len_r
    if der[i] != 0x02:
        raise RuntimeError("unexpected ECDSA signature format")
    len_s = der[i + 1]
    s = der[i + 2:i + 2 + len_s].lstrip(b"\x00")
    return r.rjust(32, b"\x00") + s.rjust(32, b"\x00")


class AscClient:
    def __init__(self) -> None:
        self.key_id = os.environ["ASC_KEY_ID"]
        self.issuer = os.environ["ASC_ISSUER_ID"]
        private_key = os.environ["ASC_PRIVATE_KEY"]
        self.key_file = tempfile.NamedTemporaryFile(mode="w", suffix=".p8", delete=False)
        self.key_file.write(private_key)
        self.key_file.close()
        os.chmod(self.key_file.name, 0o600)

    def close(self) -> None:
        try:
            os.unlink(self.key_file.name)
        except OSError:
            pass

    def token(self) -> str:
        now = int(time.time())
        header = b64url(json.dumps({"alg": "ES256", "kid": self.key_id, "typ": "JWT"}).encode())
        body = b64url(json.dumps({
            "iss": self.issuer, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1",
        }).encode())
        signing_input = header + "." + body
        proc = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", self.key_file.name],
            input=signing_input.encode("ascii"), capture_output=True, check=True,
        )
        return signing_input + "." + b64url(der_to_raw(proc.stdout))

    def request(self, method: str, path: str, payload=None):
        url = API + path if path.startswith("/") else path
        body = json.dumps(payload).encode("utf-8") if payload is not None else None
        headers = {"Authorization": "Bearer " + self.token()}
        if body is not None:
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=body, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
                return resp.status, json.loads(raw) if raw else {}
        except urllib.error.HTTPError as exc:
            text = exc.read().decode("utf-8", errors="replace")
            return exc.code, text


def main() -> int:
    build_number = os.environ["BUILD_NUMBER"]
    client = AscClient()
    try:
        deadline = time.time() + TIMEOUT_SECONDS
        query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID, "limit": 1})
        status, apps = client.request("GET", "/v1/apps?" + query)
        if status != 200 or not apps.get("data"):
            raise RuntimeError("App not found for bundle id %s: %s" % (BUNDLE_ID, apps))
        app_id = apps["data"][0]["id"]

        build = None
        while time.time() < deadline:
            q = urllib.parse.urlencode({
                "filter[app]": app_id, "filter[version]": build_number, "limit": 5,
            })
            status, builds = client.request("GET", "/v1/builds?" + q)
            if status == 200 and builds.get("data"):
                candidate = builds["data"][0]
                state = candidate["attributes"]["processingState"]
                if state in ("INVALID", "FAILED"):
                    raise RuntimeError("Apple processing failed for build %s: %s" % (build_number, state))
                if state == "VALID" or DRY_RUN:
                    build = candidate
                    break
            time.sleep(10)
        if build is None:
            raise RuntimeError("Uploaded build number %s did not become VALID in App Store Connect" % build_number)

        build_id = build["id"]
        attrs = build["attributes"]
        print("Found build id=%s version=%s processingState=%s usesNonExemptEncryption=%s" % (
            build_id, attrs.get("version"), attrs.get("processingState"), attrs.get("usesNonExemptEncryption"),
        ), flush=True)

        if attrs.get("usesNonExemptEncryption") is None:
            if DRY_RUN:
                print("dry-run: would set usesNonExemptEncryption=false", flush=True)
            else:
                s, r = client.request("PATCH", "/v1/builds/" + build_id, {
                    "data": {"type": "builds", "id": build_id,
                             "attributes": {"usesNonExemptEncryption": False}},
                })
                if s != 200:
                    raise RuntimeError("Failed to set export compliance: %s %s" % (s, r))
                print("Set usesNonExemptEncryption=false", flush=True)

        q = urllib.parse.urlencode({"filter[app]": app_id, "filter[isInternalGroup]": "true", "limit": 50})
        status, groups = client.request("GET", "/v1/betaGroups?" + q)
        if status != 200 or not groups.get("data"):
            raise RuntimeError("No internal beta groups found: %s" % groups)
        named = [g for g in groups["data"] if g["attributes"].get("name") == GROUP_NAME]
        if named:
            group = named[0]
        elif len(groups["data"]) == 1:
            group = groups["data"][0]
            print("Warning: group %r not found by name, using sole internal group %r" % (
                GROUP_NAME, group["attributes"].get("name"),
            ), flush=True)
        else:
            raise RuntimeError("Internal beta group %r not found among %s" % (
                GROUP_NAME, [g["attributes"].get("name") for g in groups["data"]],
            ))
        group_id = group["id"]
        print("Target beta group: %s (%s)" % (group["attributes"].get("name"), group_id), flush=True)

        payload = {"data": [{"type": "builds", "id": build_id}]}
        assigned = False
        while time.time() < deadline:
            if DRY_RUN:
                print("dry-run: would assign build %s to group %s" % (build_id, group_id), flush=True)
                assigned = True
                break
            status, resp = client.request(
                "POST", "/v1/betaGroups/" + group_id + "/relationships/builds", payload,
            )
            if status in (200, 204) or status == 409:
                assigned = True
                print("Assigned build %s to group %s (status %s)" % (
                    attrs.get("version"), group["attributes"].get("name"), status,
                ), flush=True)
                break
            retryable = status == 422 and (
                "not in an internally testable state" in resp or "isProcessing" in resp
            )
            print("Assignment not ready yet (status %s): %s" % (status, resp[:300]), flush=True)
            if not retryable:
                raise RuntimeError("Failed to assign build to beta group: %s %s" % (status, resp))
            time.sleep(15)
        if not assigned:
            raise RuntimeError("Timed out assigning build %s to beta group" % attrs.get("version"))

        while True:
            status, detail = client.request("GET", "/v1/builds/" + build_id + "/buildBetaDetail")
            internal_state = detail["data"]["attributes"]["internalBuildState"] if status == 200 else "HTTP %s" % status
            print("internalBuildState: %s" % internal_state, flush=True)
            if DRY_RUN or internal_state == "IN_BETA_TESTING":
                break
            if time.time() >= deadline or internal_state in ("EXPIRED", "PROCESSING_EXCEPTION"):
                raise RuntimeError("Build %s not ready for internal testing: %s" % (build_number, internal_state))
            time.sleep(15)

        summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary_path and not DRY_RUN:
            with open(summary_path, "a", encoding="utf-8") as f:
                f.write("TestFlight build %s assigned to %s (state: %s)\n" % (
                    attrs.get("version"), group["attributes"].get("name"), internal_state,
                ))
        return 0
    finally:
        client.close()


if __name__ == "__main__":
    sys.exit(main())
