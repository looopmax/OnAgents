"""Signed update index and hot-update config tool (Ed25519 envelopes)."""

from __future__ import annotations

import argparse
import base64
import binascii
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time
from typing import Any
from urllib.parse import urlsplit

INDEX_CONTEXT = b"OnAgents/Update/index/v1\x00"
HOTCFG_CONTEXT = b"OnAgents/Update/hotcfg/v1\x00"

MAX_ENVELOPE_BYTES = 524288
MAX_PAYLOAD_BYTES = 262144
MAX_ISSUED_WINDOW = 90 * 86400

CHANNELS = ("stable", "preview")
ARTIFACT_TARGETS = frozenset({
    "macos", "windows-x64", "linux-x64-tar", "linux-x64-deb", "linux-x64-rpm",
    "linux-x64-flatpak", "android-arm64", "android-armv7", "android-x64",
})

_VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
_SIG_RE = re.compile(r"^[0-9a-f]{128}$")
_FEATURE_RE = re.compile(r"^[a-zA-Z][a-zA-Z0-9_.-]{0,63}$")


def _require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def _is_int(value: Any) -> bool:
    return type(value) is int


def _unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON key: {key!r}")
        result[key] = value
    return result


def _loads_strict(raw: bytes, what: str) -> Any:
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ValueError(f"{what} is not valid UTF-8") from exc
    try:
        return json.loads(text, object_pairs_hook=_unique_object)
    except json.JSONDecodeError as exc:
        raise ValueError(f"{what} is not valid JSON") from exc


def _valid_https_url(value: Any) -> bool:
    if not isinstance(value, str) or not value or not value.startswith("https://"):
        return False
    if any(ch.isspace() or ord(ch) < 32 for ch in value):
        return False
    try:
        parsed = urlsplit(value)
    except ValueError:
        return False
    return parsed.scheme == "https" and bool(parsed.netloc) and bool(parsed.hostname)


def canonical_json_bytes(obj: Any) -> bytes:
    return json.dumps(
        obj, separators=(",", ":"), sort_keys=True, ensure_ascii=False, allow_nan=False
    ).encode("utf-8")


def wrap_envelope(payload_obj: dict, private_key, context: bytes) -> bytes:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

    _require(isinstance(private_key, Ed25519PrivateKey), "Expected an Ed25519 private key.")
    payload_bytes = canonical_json_bytes(payload_obj)
    envelope = {
        "payload": base64.b64encode(payload_bytes).decode("ascii"),
        "signature": private_key.sign(context + payload_bytes).hex(),
    }
    return canonical_json_bytes(envelope) + b"\n"


def unwrap_envelope(raw: bytes, public_key, context: bytes, max_bytes: int = MAX_ENVELOPE_BYTES) -> dict:
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    _require(isinstance(public_key, Ed25519PublicKey), "Expected an Ed25519 public key.")
    _require(isinstance(raw, (bytes, bytearray)), "Envelope must be bytes.")
    raw = bytes(raw)
    _require(0 < len(raw) <= max_bytes, "Envelope exceeds maximum size or is empty.")

    envelope = _loads_strict(raw, "Envelope")
    _require(isinstance(envelope, dict) and set(envelope) == {"payload", "signature"},
             "Envelope must contain exactly 'payload' and 'signature'.")

    signature = envelope["signature"]
    _require(isinstance(signature, str) and _SIG_RE.fullmatch(signature) is not None,
             "Signature must be 128 lowercase hex characters.")
    encoded = envelope["payload"]
    _require(isinstance(encoded, str), "Payload must be a base64 string.")
    try:
        payload_bytes = base64.b64decode(encoded.encode("ascii"), validate=True)
    except (ValueError, binascii.Error, UnicodeEncodeError) as exc:
        raise ValueError("Payload is not valid strict base64.") from exc

    _require(0 < len(payload_bytes) <= MAX_PAYLOAD_BYTES, "Invalid payload size.")
    try:
        public_key.verify(bytes.fromhex(signature), context + payload_bytes)
    except InvalidSignature as exc:
        raise ValueError("Signature verification failed.") from exc

    body = _loads_strict(payload_bytes, "Payload")
    _require(type(body) is dict, "Payload must be a JSON object.")
    return body


def _validate_window(body: dict) -> None:
    issued = body.get("issued")
    expires = body.get("expires")
    _require(_is_int(issued) and issued > 0, "issued must be a positive integer.")
    _require(_is_int(expires) and expires > issued, "expires must be greater than issued.")
    _require(expires - issued <= MAX_ISSUED_WINDOW, "Validity window exceeds 90 days.")


def validate_index_body(body: dict, expected_channel: str | None = None) -> dict:
    _require(type(body) is dict, "Index body must be a dict.")
    _require(_is_int(body.get("format")) and body["format"] == 1, "format must be integer 1.")

    channel = body.get("channel")
    _require(isinstance(channel, str) and channel in CHANNELS, "Invalid channel.")
    if expected_channel is not None:
        _require(channel == expected_channel, "Channel does not match expected channel.")

    build = body.get("build")
    _require(_is_int(build) and 1 <= build <= 2147483647, "build out of range.")

    version = body.get("version")
    _require(isinstance(version, str) and _VERSION_RE.fullmatch(version) is not None,
             "version must match X.Y.Z.")

    notes = body.get("notes", "")
    _require(isinstance(notes, str) and len(notes.encode("utf-8")) <= 8000, "Invalid notes.")

    notes_url = body.get("notesUrl", "")
    _require(isinstance(notes_url, str) and (notes_url == "" or _valid_https_url(notes_url)),
             "notesUrl must be empty or an https:// URL.")

    _validate_window(body)

    min_supported = body.get("minSupportedBuild", 0)
    _require(_is_int(min_supported) and min_supported >= 0, "Invalid minSupportedBuild.")

    rollout = body.get("rolloutPercent", 100)
    _require(_is_int(rollout) and 0 <= rollout <= 100, "rolloutPercent must be 0..100.")

    revoked = body.get("revokedBuilds", [])
    _require(isinstance(revoked, list) and all(_is_int(item) for item in revoked),
             "revokedBuilds must be a list of integers.")

    artifacts_in = body.get("artifacts")
    _require(isinstance(artifacts_in, list) and 1 <= len(artifacts_in) <= 32,
             "artifacts must contain 1..32 items.")
    artifacts = []
    for item in artifacts_in:
        _require(type(item) is dict, "Each artifact must be a dict.")
        target = item.get("target")
        _require(isinstance(target, str) and target in ARTIFACT_TARGETS, "Invalid artifact target.")
        url = item.get("url")
        _require(_valid_https_url(url), "Artifact url must be a valid https:// URL.")
        size = item.get("size")
        _require(_is_int(size) and 1 <= size <= 536870912, "Artifact size out of range.")
        sha256 = item.get("sha256")
        _require(isinstance(sha256, str) and _SHA256_RE.fullmatch(sha256) is not None,
                 "Artifact sha256 must be 64 lowercase hex characters.")
        schema = item.get("workspaceSchema")
        _require(_is_int(schema) and schema > 0, "Invalid workspaceSchema.")
        manifest_url = item.get("manifestUrl", "")
        _require(isinstance(manifest_url, str)
                 and (manifest_url == "" or _valid_https_url(manifest_url)),
                 "manifestUrl must be empty or an https:// URL.")
        artifacts.append({
            "target": target,
            "url": url,
            "size": size,
            "sha256": sha256,
            "workspaceSchema": schema,
            "manifestUrl": manifest_url,
        })

    return {
        "format": 1,
        "channel": channel,
        "build": build,
        "version": version,
        "notes": notes,
        "notesUrl": notes_url,
        "issued": body["issued"],
        "expires": body["expires"],
        "minSupportedBuild": min_supported,
        "rolloutPercent": rollout,
        "revokedBuilds": list(revoked),
        "artifacts": artifacts,
    }


def validate_hotcfg_body(body: dict) -> dict:
    _require(type(body) is dict, "HotConfig body must be a dict.")
    _require(_is_int(body.get("format")) and body["format"] == 1, "format must be integer 1.")

    config_version = body.get("configVersion")
    _require(_is_int(config_version) and config_version >= 1, "Invalid configVersion.")

    _require(_is_int(body.get("schemaVersion")) and body["schemaVersion"] == 1,
             "schemaVersion must be integer 1.")
    _validate_window(body)

    min_app = body.get("minAppBuild", 1)
    _require(_is_int(min_app) and min_app >= 1, "Invalid minAppBuild.")
    max_app = body.get("maxAppBuild", 0)
    _require(_is_int(max_app) and max_app >= 0, "Invalid maxAppBuild.")

    features_in = body.get("features", {})
    _require(type(features_in) is dict and len(features_in) <= 128, "Invalid features map.")
    features = {}
    for key, value in features_in.items():
        _require(isinstance(key, str) and _FEATURE_RE.fullmatch(key) is not None,
                 f"Invalid feature name: {key!r}")
        _require(type(value) is bool, "Feature values must be booleans.")
        features[key] = value

    announcement = body.get("announcement", "")
    _require(isinstance(announcement, str) and len(announcement.encode("utf-8")) <= 4000,
             "Invalid announcement.")

    presets_in = body.get("modelPresets", [])
    _require(isinstance(presets_in, list) and len(presets_in) <= 64
             and all(type(item) is dict for item in presets_in),
             "modelPresets must be a list of at most 64 objects.")

    return {
        "format": 1,
        "configVersion": config_version,
        "schemaVersion": 1,
        "issued": body["issued"],
        "expires": body["expires"],
        "minAppBuild": min_app,
        "maxAppBuild": max_app,
        "features": features,
        "announcement": announcement,
        "modelPresets": list(presets_in),
    }


def load_private_key(path: Path):
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

    key = serialization.load_pem_private_key(Path(path).read_bytes(), password=None)
    _require(isinstance(key, Ed25519PrivateKey), "PEM does not contain an Ed25519 private key.")
    return key


def load_public_key(path: Path | None = None, key_hex: str | None = None):
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    if key_hex is not None:
        try:
            raw = bytes.fromhex(key_hex.strip())
        except ValueError as exc:
            raise ValueError("Public key hex is invalid.") from exc
        _require(len(raw) == 32, "Raw Ed25519 public key must be 32 bytes.")
        return Ed25519PublicKey.from_public_bytes(raw)

    assert path is not None
    data = Path(path).read_bytes().strip()
    try:
        key = serialization.load_pem_public_key(data)
        if isinstance(key, Ed25519PublicKey):
            return key
    except ValueError:
        pass
    try:
        text = data.decode("ascii").strip()
        raw = bytes.fromhex(text)
        if len(raw) == 32:
            return Ed25519PublicKey.from_public_bytes(raw)
    except (ValueError, UnicodeDecodeError):
        pass
    raise ValueError("Unsupported public key format (expected Ed25519 PEM or 32-byte hex).")


def _public_hex(private_key) -> str:
    from cryptography.hazmat.primitives import serialization

    raw = private_key.public_key().public_bytes(
        encoding=serialization.Encoding.Raw,
        format=serialization.PublicFormat.Raw,
    )
    return raw.hex()


def _atomic_write(path: Path, data: bytes, mode: int = 0o644) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(temp_name, mode)
        os.replace(temp_name, path)
    except BaseException:
        if os.path.exists(temp_name):
            os.unlink(temp_name)
        raise


def _write_key_exclusive(path: Path, data: bytes) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(path, 0o600)
    except BaseException:
        if os.path.exists(path):
            os.unlink(path)
        raise


def _file_sha256_and_size(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with Path(path).open("rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            size += len(chunk)
            digest.update(chunk)
    return digest.hexdigest(), size


def _parse_artifact(spec: str) -> dict:
    parts = spec.split("|")
    if len(parts) not in (4, 5):
        raise ValueError("Artifact must be target|url|local_file|workspaceSchema[|manifestUrl].")
    target, url, local_file, schema_text = parts[:4]
    manifest_url = parts[4] if len(parts) == 5 else ""
    if not re.fullmatch(r"[0-9]+", schema_text):
        raise ValueError("workspaceSchema must be a positive integer.")
    local = Path(local_file)
    if not local.is_file():
        raise ValueError(f"Artifact local file does not exist: {local}")
    sha256, size = _file_sha256_and_size(local)
    return {
        "target": target,
        "url": url,
        "size": size,
        "sha256": sha256,
        "workspaceSchema": int(schema_text),
        "manifestUrl": manifest_url,
    }


def _read_notes(args: argparse.Namespace) -> str:
    if args.notes is not None and args.notes_file is not None:
        raise ValueError("Use either --notes or --notes-file, not both.")
    if args.notes_file is not None:
        return args.notes_file.read_text(encoding="utf-8")
    return args.notes if args.notes is not None else ""


def _days(value: int) -> int:
    if value < 1 or value > 90:
        raise ValueError("--days must be between 1 and 90.")
    return value


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_gen = sub.add_parser("generate-key", help="Generate an Ed25519 private key PEM.")
    p_gen.add_argument("--private-key", type=Path, required=True)

    p_pub = sub.add_parser("pubkey", help="Print raw hex public key from private key PEM.")
    p_pub.add_argument("--private-key", type=Path, required=True)

    p_si = sub.add_parser("sign-index", help="Sign an update index.")
    p_si.add_argument("--private-key", type=Path, required=True)
    p_si.add_argument("--output", type=Path, required=True)
    p_si.add_argument("--channel", choices=CHANNELS, required=True)
    p_si.add_argument("--build", type=int, required=True)
    p_si.add_argument("--version", required=True)
    p_si.add_argument("--days", type=int, default=30)
    p_si.add_argument("--notes", default=None)
    p_si.add_argument("--notes-file", type=Path, default=None)
    p_si.add_argument("--notes-url", default="")
    p_si.add_argument("--min-supported-build", type=int, default=0)
    p_si.add_argument("--rollout-percent", type=int, default=100)
    p_si.add_argument("--revoked-build", action="append", type=int, default=[])
    p_si.add_argument("--artifact", action="append", default=[], required=True)

    p_sh = sub.add_parser("sign-hotcfg", help="Sign a hot-update config.")
    p_sh.add_argument("--private-key", type=Path, required=True)
    p_sh.add_argument("--output", type=Path, required=True)
    p_sh.add_argument("--config-version", type=int, required=True)
    p_sh.add_argument("--features-json", default="{}")
    p_sh.add_argument("--announcement", default="")
    p_sh.add_argument("--min-app-build", type=int, default=1)
    p_sh.add_argument("--max-app-build", type=int, default=0)
    p_sh.add_argument("--days", type=int, default=30)

    p_vi = sub.add_parser("verify-index", help="Verify a signed update index.")
    p_vi.add_argument("--public-key", type=Path, default=None)
    p_vi.add_argument("--public-key-hex", default=None)
    p_vi.add_argument("--input", type=Path, required=True)
    p_vi.add_argument("--channel", choices=CHANNELS, default=None)

    p_vh = sub.add_parser("verify-hotcfg", help="Verify a signed hot-update config.")
    p_vh.add_argument("--public-key", type=Path, default=None)
    p_vh.add_argument("--public-key-hex", default=None)
    p_vh.add_argument("--input", type=Path, required=True)

    args = parser.parse_args(argv)

    try:
        if args.command == "generate-key":
            from cryptography.hazmat.primitives import serialization
            from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

            key = Ed25519PrivateKey.generate()
            pem = key.private_bytes(
                encoding=serialization.Encoding.PEM,
                format=serialization.PrivateFormat.PKCS8,
                encryption_algorithm=serialization.NoEncryption(),
            )
            _write_key_exclusive(args.private_key, pem)
            print(json.dumps({"publicKeyHex": _public_hex(key)}))
            return 0

        if args.command == "pubkey":
            key = load_private_key(args.private_key)
            print(json.dumps({"publicKeyHex": _public_hex(key)}))
            return 0

        if args.command == "sign-index":
            days = _days(args.days)
            body = {
                "format": 1,
                "channel": args.channel,
                "build": args.build,
                "version": args.version,
                "notes": _read_notes(args),
                "notesUrl": args.notes_url,
                "issued": int(time.time()),
                "expires": int(time.time()) + days * 86400,
                "minSupportedBuild": args.min_supported_build,
                "rolloutPercent": args.rollout_percent,
                "revokedBuilds": list(args.revoked_build),
                "artifacts": [_parse_artifact(item) for item in args.artifact],
            }
            normalized = validate_index_body(body, expected_channel=args.channel)
            key = load_private_key(args.private_key)
            _atomic_write(args.output, wrap_envelope(normalized, key, INDEX_CONTEXT), 0o644)
            return 0

        if args.command == "sign-hotcfg":
            days = _days(args.days)
            features = json.loads(args.features_json)
            now = int(time.time())
            body = {
                "format": 1,
                "configVersion": args.config_version,
                "schemaVersion": 1,
                "issued": now,
                "expires": now + days * 86400,
                "minAppBuild": args.min_app_build,
                "maxAppBuild": args.max_app_build,
                "features": features,
                "announcement": args.announcement,
                "modelPresets": [],
            }
            normalized = validate_hotcfg_body(body)
            key = load_private_key(args.private_key)
            _atomic_write(args.output, wrap_envelope(normalized, key, HOTCFG_CONTEXT), 0o644)
            return 0

        if args.command == "verify-index":
            if (args.public_key is None) == (args.public_key_hex is None):
                raise ValueError("Supply exactly one of --public-key or --public-key-hex.")
            pub = load_public_key(args.public_key, args.public_key_hex)
            body = unwrap_envelope(args.input.read_bytes(), pub, INDEX_CONTEXT)
            normalized = validate_index_body(body, expected_channel=args.channel)
            print(json.dumps(normalized, ensure_ascii=False, sort_keys=True))
            return 0

        if args.command == "verify-hotcfg":
            if (args.public_key is None) == (args.public_key_hex is None):
                raise ValueError("Supply exactly one of --public-key or --public-key-hex.")
            pub = load_public_key(args.public_key, args.public_key_hex)
            body = unwrap_envelope(args.input.read_bytes(), pub, HOTCFG_CONTEXT)
            normalized = validate_hotcfg_body(body)
            print(json.dumps(normalized, ensure_ascii=False, sort_keys=True))
            return 0
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    return 2


if __name__ == "__main__":
    sys.exit(main())
