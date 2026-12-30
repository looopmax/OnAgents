"""Trusted metadata and bounded extraction for OnAgents Linux releases."""

import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import tarfile
import time
from typing import BinaryIO

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

APP = "dev.looopmax.onagents"
TARGET = "linux-x64"
CONTEXT = b"OnAgents/Linux/package/v1\x00"
MAX_ARCHIVE = 256 * 1024 * 1024
MAX_EXPANDED = 512 * 1024 * 1024
RECEIPT = "OnAgents/data/release.json"
IDENTITY = {"application", "target", "version", "build", "workspace", "login"}
BINARIES = {"OnAgents/onagents", "OnAgents/onagents-host"}
REQUIRED = BINARIES | {
    RECEIPT, "OnAgents/data/icudtl.dat", "OnAgents/lib/libapp.so",
    "OnAgents/lib/libflutter_linux_gtk.so", "OnAgents/licenses/Rust-dependencies.txt",
    "OnAgents/data/flutter_assets/AssetManifest.bin",
}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def canonical(value: dict) -> bytes:
    return json.dumps(value, separators=(",", ":"), sort_keys=True, allow_nan=False).encode("ascii")


def parse(raw: bytes) -> dict:
    def unique(pairs):
        result = {}
        for name, value in pairs:
            require(name not in result, "Duplicate JSON field.")
            result[name] = value
        return result

    require(0 < len(raw) <= 8192, "Invalid metadata size.")
    result = json.loads(raw, object_pairs_hook=unique)
    require(type(result) is dict, "Expected a metadata object.")
    return result


CURRENT_WORKSPACE = 8


def identity(meta: dict, *, historical: bool = False) -> None:
    require(set(meta) == IDENTITY, "Unexpected release fields.")
    require(meta["application"] == APP and meta["target"] == TARGET, "Wrong application or target.")
    require(type(meta["build"]) is int and 0 < meta["build"] <= 2**31 - 1, "Invalid build number.")
    # Read the previous manifest to preserve the anti-downgrade floor.
    # Do not activate an older schema that cannot check pending erasures.
    schemas = (5, 6, 7, CURRENT_WORKSPACE) if historical else (CURRENT_WORKSPACE,)
    require(type(meta["workspace"]) is int and meta["workspace"] in schemas,
            "Unsupported workspace schema. Install a release that supports task sync consent.")
    require(meta["login"] is True, "Release builds must include the public GitHub configuration.")
    require(isinstance(meta["version"], str) and
            re.fullmatch(r"(?:0|[1-9]\d{0,8})(?:\.(?:0|[1-9]\d{0,8})){2}", meta["version"], re.ASCII),
            "Invalid release version.")


def unpack(stream: BinaryIO, output: Path | None = None) -> dict:
    """Only materialize regular files. Never restore links, owners or privileged modes."""
    stream.seek(0)
    seen: set[str] = set()
    present: set[str] = set()
    total = 0
    receipt = {}
    with tarfile.open(fileobj=stream, mode="r:gz") as archive:
        for entry in archive:
            path = PurePosixPath(entry.name)
            require(len(seen) < 4096 and len(entry.name) <= 512, "Archive directory limit exceeded.")
            require(path.parts[:1] == ("OnAgents",) and ".." not in path.parts and
                    str(path) == entry.name and "\\" not in entry.name and entry.name not in seen,
                    "Unsafe or duplicate package path.")
            require((entry.isdir() and entry.size == 0) or
                    (entry.isreg() and not entry.issparse() and len(path.parts) > 1),
                    "Links, devices and special files are not allowed.")
            require(not entry.mode & 0o7000 and entry.size >= 0, "Unsafe package mode or size.")
            seen.add(entry.name)
            total += entry.size
            require(total <= MAX_EXPANDED, "Expanded package is too large.")
            if entry.isdir():
                if output is not None:
                    (output / path).mkdir(parents=True, mode=0o700, exist_ok=True)
                continue
            if entry.name in REQUIRED:
                require(entry.size > 0, "A required file is empty.")
                present.add(entry.name)
            if entry.name in BINARIES:
                require(entry.mode & 0o100, "A program is not executable.")
            if entry.name == RECEIPT:
                require(entry.size <= 8192, "Oversized release receipt.")
                with archive.extractfile(entry) as source:
                    receipt = parse(source.read())
                identity(receipt)
            if output is not None:
                destination = output / path
                destination.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                with archive.extractfile(entry) as source, destination.open("xb") as target:
                    shutil.copyfileobj(source, target, 1024 * 1024)
                    require(target.tell() == entry.size, "Incomplete extraction.")
                    target.flush()
                    os.fchmod(target.fileno(), 0o700 if entry.name in BINARIES else 0o600)
                    os.fsync(target.fileno())
    require(present == REQUIRED, "The package is missing a program, metadata, library or asset.")
    return receipt


def public_key(path: Path) -> Ed25519PublicKey:
    with path.open("rb") as source:
        raw = source.read(8193)
    require(len(raw) <= 8192, "Oversized public key.")
    key = serialization.load_pem_public_key(raw)
    require(isinstance(key, Ed25519PublicKey), "An Ed25519 public key is required.")
    return key


def key_id(key: Ed25519PublicKey) -> str:
    raw = key.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return hashlib.sha256(raw).hexdigest()


def digest(stream: BinaryIO) -> str:
    stream.seek(0)
    return hashlib.file_digest(stream, "sha256").hexdigest()


def sign(package: Path, key: Ed25519PrivateKey, channel: str, days: int) -> bytes:
    require(channel in ("preview", "stable") and 1 <= days <= 90, "Invalid channel or validity.")
    issued = int(time.time())
    with package.open("rb") as source:
        size = os.fstat(source.fileno()).st_size
        require(0 < size <= MAX_ARCHIVE, "Invalid archive size.")
        body = {
            "format": 1, "package": unpack(source), "channel": channel, "size": size,
            "sha256": digest(source), "key": key_id(key.public_key()),
            "issued": issued, "expires": issued + days * 86400,
        }
    signature = key.sign(CONTEXT + canonical(body))
    return canonical({"body": body, "signature": signature.hex()}) + b"\n"


def validate(raw: bytes, key: Ed25519PublicKey, channel: str, *, historical: bool = False) -> dict:
    """Only the already-active version may be expired when checking its upgrade floor."""
    envelope = parse(raw)
    require(set(envelope) == {"body", "signature"} and type(envelope["body"]) is dict,
            "Invalid release manifest.")
    body = envelope["body"]
    signature = envelope["signature"]
    require(isinstance(signature, str) and re.fullmatch("[0-9a-f]{128}", signature),
            "Malformed release signature.")
    try:
        key.verify(bytes.fromhex(signature), CONTEXT + canonical(body))
    except InvalidSignature as exc:
        raise ValueError("Invalid release signature or untrusted key.") from exc
    require(set(body) == {"format", "package", "channel", "size", "sha256", "key", "issued", "expires"}
            and type(body["format"]) is int and body["format"] == 1, "Unsupported manifest format.")
    require(body["channel"] == channel and channel in ("preview", "stable") and
            body["key"] == key_id(key), "Wrong update channel or key.")
    require(type(body["package"]) is dict, "Missing release receipt.")
    identity(body["package"], historical=historical)
    require(type(body["size"]) is int and 0 < body["size"] <= MAX_ARCHIVE and
            isinstance(body["sha256"], str) and re.fullmatch("[0-9a-f]{64}", body["sha256"]),
            "Invalid package size or SHA-256.")
    start, end, now = body["issued"], body["expires"], int(time.time())
    require(type(start) is int and type(end) is int and 0 < start < end <= start + 90 * 86400 and
            start <= now + 300 and (historical or now < end), "Expired or future release manifest.")
    return body


def verify(package: Path, body: dict, output: Path | None = None) -> None:
    with package.open("rb") as source:
        require(os.fstat(source.fileno()).st_size == body["size"] and digest(source) == body["sha256"],
                "Archive size or SHA-256 does not match the signed manifest.")
        require(unpack(source, output) == body["package"], "Archive and signed release identity differ.")
