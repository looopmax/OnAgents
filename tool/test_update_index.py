"""Tests for tool/update_index.py. Run with a Python that has cryptography."""

from __future__ import annotations

import base64
import copy
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

TOOL_DIR = Path(__file__).resolve().parent
ROOT = TOOL_DIR.parent
SCRIPT = TOOL_DIR / "update_index.py"
sys.path.insert(0, str(TOOL_DIR))

import update_index as ui  # noqa: E402

from cryptography.hazmat.primitives import serialization  # noqa: E402
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey  # noqa: E402


def run_cli(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        capture_output=True,
        text=True,
    )


def valid_index(**overrides) -> dict:
    now = int(time.time())
    body = {
        "format": 1,
        "channel": "stable",
        "build": 42,
        "version": "0.6.0",
        "issued": now,
        "expires": now + 30 * 86400,
        "artifacts": [{
            "target": "linux-x64-deb",
            "url": "https://github.com/looopmax/OnAgents/releases/download/v0.6.0/a.deb",
            "size": 123456,
            "sha256": "a" * 64,
            "workspaceSchema": 8,
        }],
    }
    body.update(overrides)
    return body


def valid_hotcfg(**overrides) -> dict:
    now = int(time.time())
    body = {
        "format": 1,
        "configVersion": 3,
        "schemaVersion": 1,
        "issued": now,
        "expires": now + 7 * 86400,
        "features": {"featureA": True, "new.chat": False},
    }
    body.update(overrides)
    return body


class CanonicalAndValidatorTests(unittest.TestCase):
    def test_canonical_json_bytes(self):
        data = {"b": "é", "a": [1, True]}
        self.assertEqual(ui.canonical_json_bytes(data), '{"a":[1,true],"b":"é"}'.encode("utf-8"))
        with self.assertRaises(ValueError):
            ui.canonical_json_bytes({"x": float("nan")})

    def test_pure_functions_without_cryptography_import(self):
        real_import = __import__

        def blocking_import(name, *args, **kwargs):
            if name.startswith("cryptography"):
                raise ImportError("cryptography intentionally blocked")
            return real_import(name, *args, **kwargs)

        with mock.patch("builtins.__import__", side_effect=blocking_import):
            normalized = ui.validate_index_body(valid_index())
            self.assertEqual(normalized["notes"], "")
            self.assertEqual(normalized["revokedBuilds"], [])
            self.assertEqual(normalized["minSupportedBuild"], 0)
            self.assertEqual(normalized["rolloutPercent"], 100)
            self.assertEqual(normalized["artifacts"][0]["manifestUrl"], "")

            hot = ui.validate_hotcfg_body(valid_hotcfg())
            self.assertEqual(hot["minAppBuild"], 1)
            self.assertEqual(hot["maxAppBuild"], 0)
            self.assertEqual(hot["announcement"], "")
            self.assertEqual(hot["modelPresets"], [])
            self.assertIn(b'"channel":"stable"', ui.canonical_json_bytes(normalized))

    def test_index_constraints(self):
        now = int(time.time())
        bad_cases = [
            {"format": True},
            {"format": 2},
            {"channel": "beta"},
            {"build": 0},
            {"build": -5},
            {"build": 2147483648},
            {"build": True},
            {"version": "1.2"},
            {"version": "1.2.3.4"},
            {"notes": "x" * 8001},
            {"notesUrl": "http://example.com/n"},
            {"notesUrl": "https:///missing-host"},
            {"issued": 0, "expires": 100},
            {"issued": now, "expires": now},
            {"issued": now, "expires": now - 10},
            {"issued": now, "expires": now + 90 * 86400 + 1},
            {"minSupportedBuild": -1},
            {"rolloutPercent": -1},
            {"rolloutPercent": 101},
            {"rolloutPercent": True},
            {"revokedBuilds": [1, True]},
            {"artifacts": []},
            {"artifacts": [valid_index()["artifacts"][0]] * 33},
        ]
        for patch in bad_cases:
            with self.subTest(patch=patch):
                with self.assertRaises(ValueError):
                    ui.validate_index_body(valid_index(**patch))

        for field, value in [
            ("target", "linux-x64-zip"),
            ("url", "http://example.com/a.deb"),
            ("url", "https://"),
            ("size", 0),
            ("size", 536870912 + 1),
            ("sha256", "A" * 64),
            ("sha256", "a" * 63),
            ("workspaceSchema", 0),
            ("manifestUrl", "http://example.com/m.json"),
        ]:
            art = copy.deepcopy(valid_index()["artifacts"][0])
            art[field] = value
            with self.subTest(artifact_field=field, value=value):
                with self.assertRaises(ValueError):
                    ui.validate_index_body(valid_index(artifacts=[art]))

        with self.assertRaises(ValueError):
            ui.validate_index_body(valid_index(channel="preview"), expected_channel="stable")

        exact = ui.validate_index_body(valid_index())
        exact["expires"] = exact["issued"] + 90 * 86400
        self.assertEqual(ui.validate_index_body(exact)["rolloutPercent"], 100)

    def test_hotcfg_constraints(self):
        now = int(time.time())
        bad_cases = [
            {"format": 2},
            {"configVersion": 0},
            {"schemaVersion": 2},
            {"issued": 0, "expires": 10},
            {"expires": now + 90 * 86400 + 1},
            {"minAppBuild": 0},
            {"maxAppBuild": -1},
            {"features": []},
            {"features": {"1bad": True}},
            {"features": {"a" * 65: True}},
            {"features": {"ok": 1}},
            {"features": {f"f{i}": True for i in range(129)}},
            {"announcement": "汉" * 2000},
            {"modelPresets": ["not-a-dict"]},
            {"modelPresets": [{} for _ in range(65)]},
        ]
        for patch in bad_cases:
            with self.subTest(patch=patch):
                with self.assertRaises(ValueError):
                    ui.validate_hotcfg_body(valid_hotcfg(**patch))

        ok = ui.validate_hotcfg_body(valid_hotcfg(features={f"f{i}": True for i in range(128)},
                                                announcement="汉" * 1333))
        self.assertEqual(len(ok["features"]), 128)


class EnvelopeAndCliTests(unittest.TestCase):
    def setUp(self):
        self.key = Ed25519PrivateKey.generate()
        self.pub = self.key.public_key()

    def test_wrap_unwrap_roundtrip_and_attacks(self):
        body = valid_index(notes="你好")
        raw = ui.wrap_envelope(body, self.key, ui.INDEX_CONTEXT)
        self.assertTrue(raw.endswith(b"\n"))
        unwrapped = ui.unwrap_envelope(raw, self.pub, ui.INDEX_CONTEXT)
        self.assertEqual(unwrapped["notes"], "你好")
        ui.validate_index_body(unwrapped, expected_channel="stable")

        envelope = json.loads(raw)

        # Tampered payload (re-encoded valid base64, old signature)
        tampered_payload = dict(envelope)
        tampered_payload["payload"] = base64.b64encode(b'{"format":1}').decode()
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(ui.canonical_json_bytes(tampered_payload), self.pub, ui.INDEX_CONTEXT)

        # Tampered signature
        tampered_sig = dict(envelope)
        sig = tampered_sig["signature"]
        tampered_sig["signature"] = ("0" if sig[0] != "0" else "1") + sig[1:]
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(ui.canonical_json_bytes(tampered_sig), self.pub, ui.INDEX_CONTEXT)

        # Wrong context
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(raw, self.pub, ui.HOTCFG_CONTEXT)

        # Wrong public key
        other_pub = Ed25519PrivateKey.generate().public_key()
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(raw, other_pub, ui.INDEX_CONTEXT)

        # Duplicate JSON keys in envelope
        dup_env = raw.decode("utf-8").replace('{"payload":', '{"payload":"AAAA","payload":', 1)
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(dup_env.encode("utf-8"), self.pub, ui.INDEX_CONTEXT)

        # Duplicate JSON keys inside signed payload (valid signature over dup-key JSON)
        dup_payload = b'{"a":1,"a":2}'
        dup_signed = ui.canonical_json_bytes({
            "payload": base64.b64encode(dup_payload).decode(),
            "signature": self.key.sign(ui.INDEX_CONTEXT + dup_payload).hex(),
        })
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(dup_signed, self.pub, ui.INDEX_CONTEXT)

        # Extra envelope key / missing key / uppercase signature / bad base64
        extra = dict(envelope, extra=1)
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(ui.canonical_json_bytes(extra), self.pub, ui.INDEX_CONTEXT)
        upper = dict(envelope, signature=sig.upper())
        if sig.upper() != sig:
            with self.assertRaises(ValueError):
                ui.unwrap_envelope(ui.canonical_json_bytes(upper), self.pub, ui.INDEX_CONTEXT)
        bad_b64 = dict(envelope, payload="not base64!!")
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(ui.canonical_json_bytes(bad_b64), self.pub, ui.INDEX_CONTEXT)

        # Payload size limits
        empty_env = ui.canonical_json_bytes({
            "payload": "",
            "signature": self.key.sign(ui.INDEX_CONTEXT).hex(),
        })
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(empty_env, self.pub, ui.INDEX_CONTEXT)
        with self.assertRaises(ValueError):
            ui.unwrap_envelope(raw, self.pub, ui.INDEX_CONTEXT, max_bytes=10)

    def test_cli_end_to_end(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            priv = tmp_path / "signing.pem"
            proc = run_cli("generate-key", "--private-key", str(priv))
            self.assertEqual(proc.returncode, 0, proc.stderr)
            pub_hex = json.loads(proc.stdout)["publicKeyHex"]
            self.assertRegex(pub_hex, r"^[0-9a-f]{64}$")
            self.assertEqual(stat.S_IMODE(priv.stat().st_mode), 0o600)

            # Refuse overwriting an existing private key
            again = run_cli("generate-key", "--private-key", str(priv))
            self.assertNotEqual(again.returncode, 0)

            pub_proc = run_cli("pubkey", "--private-key", str(priv))
            self.assertEqual(json.loads(pub_proc.stdout)["publicKeyHex"], pub_hex)

            # Public key PEM verification path
            loaded_priv = serialization.load_pem_private_key(priv.read_bytes(), password=None)
            pub_pem = tmp_path / "pub.pem"
            pub_pem.write_bytes(loaded_priv.public_key().public_bytes(
                encoding=serialization.Encoding.PEM,
                format=serialization.PublicFormat.SubjectPublicKeyInfo,
            ))

            artifact = tmp_path / "pkg.deb"
            artifact.write_bytes(os.urandom(4097))
            signed = tmp_path / "index.json"
            si = run_cli(
                "sign-index",
                "--private-key", str(priv),
                "--output", str(signed),
                "--channel", "stable",
                "--build", "27",
                "--version", "0.6.0",
                "--days", "30",
                "--notes", "Preview notes",
                "--rollout-percent", "50",
                "--revoked-build", "12",
                "--revoked-build", "19",
                "--artifact",
                f"linux-x64-deb|https://downloads.example.com/OnAgents.deb|{artifact}|8",
            )
            self.assertEqual(si.returncode, 0, si.stderr)
            raw = signed.read_bytes()
            self.assertEqual(stat.S_IMODE(signed.stat().st_mode), 0o644)

            vi = run_cli("verify-index", "--public-key-hex", pub_hex,
                         "--input", str(signed), "--channel", "stable")
            self.assertEqual(vi.returncode, 0, vi.stderr)
            verified = json.loads(vi.stdout)
            self.assertEqual(verified["build"], 27)
            self.assertEqual(verified["rolloutPercent"], 50)
            self.assertEqual(verified["revokedBuilds"], [12, 19])
            self.assertEqual(verified["artifacts"][0]["size"], 4097)
            self.assertEqual(len(verified["artifacts"][0]["sha256"]), 64)

            vi_pem = run_cli("verify-index", "--public-key", str(pub_pem), "--input", str(signed))
            self.assertEqual(vi_pem.returncode, 0, vi_pem.stderr)

            # Channel mismatch must fail
            wrong_ch = run_cli("verify-index", "--public-key-hex", pub_hex,
                               "--input", str(signed), "--channel", "preview")
            self.assertNotEqual(wrong_ch.returncode, 0)

            # Invalid days > 90 rejected by CLI
            too_long = run_cli(
                "sign-index", "--private-key", str(priv), "--output", str(tmp_path / "bad.json"),
                "--channel", "stable", "--build", "27", "--version", "0.6.0", "--days", "91",
                "--artifact", f"linux-x64-deb|https://example.com/a|{artifact}|8",
            )
            self.assertNotEqual(too_long.returncode, 0)

            hot = tmp_path / "hotcfg.json"
            sh = run_cli(
                "sign-hotcfg",
                "--private-key", str(priv),
                "--output", str(hot),
                "--config-version", "9",
                "--features-json", '{"featureA": true, "featureB": false}',
                "--announcement", "Maintenance tonight",
            )
            self.assertEqual(sh.returncode, 0, sh.stderr)
            vh = run_cli("verify-hotcfg", "--public-key-hex", pub_hex, "--input", str(hot))
            self.assertEqual(vh.returncode, 0, vh.stderr)
            self.assertEqual(json.loads(vh.stdout)["features"]["featureB"], False)

            print(f"\n[test] publicKeyHex={pub_hex}")
            print(f"[test] verify-index canonical body={vi.stdout.strip()}")
            print(f"[test] sign-index output bytes ({len(raw)} bytes):")
            print(raw.decode("utf-8"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
