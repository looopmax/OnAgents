#!/usr/bin/env python3
"""Assemble a GitHub release and upload a signed update-index.json.

Only used for tagged releases (e.g. v0.6.0). Does not touch preview releases.
Requires update_index.py helpers and cryptography.
"""
from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tool"))

import update_index  # noqa: E402
from cryptography.hazmat.primitives import serialization  # noqa: E402


def sha256_file(path: Path):
    h = hashlib.sha256()
    size = 0
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
            size += len(chunk)
    return size, h.hexdigest()


def find_one(folder: Path, pattern: str):
    matches = sorted(folder.glob(pattern))
    if len(matches) > 1:
        raise SystemExit(f"Multiple matches for {pattern}: {matches}")
    return matches[0] if matches else None


def artifact(target, url, local: Path, schema: int, manifest_url=""):
    size, digest = sha256_file(local)
    return {
        "target": target,
        "url": url,
        "size": size,
        "sha256": digest,
        "workspaceSchema": schema,
        "manifestUrl": manifest_url,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--channel", choices=("stable", "preview"), default="stable")
    parser.add_argument("--target-sha", required=True)
    parser.add_argument("--artifacts-dir", type=Path, required=True)
    parser.add_argument("--private-key", type=Path, required=True, help="Ed25519 PEM private key for update-index.json")
    parser.add_argument("--linux-key", type=Path, help="Optional Ed25519 PEM key for release_linux.py package manifest")
    parser.add_argument("--workspace-schema", type=int, default=8)
    parser.add_argument("--min-supported-build", type=int, default=0)
    parser.add_argument("--rollout-percent", type=int, default=100)
    parser.add_argument("--notes", default="")
    parser.add_argument("--revoked-build", type=int, action="append", default=[])
    parser.add_argument("--draft", action="store_true")
    parser.add_argument("--prerelease", action="store_true")
    parser.add_argument("--dry-run", action="store_true", help="Write and verify locally without calling gh")
    args = parser.parse_args()

    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.tag):
        raise SystemExit("--tag must look like v0.6.0")
    if not re.fullmatch(r"[0-9a-f]{40}", args.target_sha):
        raise SystemExit("--target-sha must be a 40-char hex commit")

    work = args.artifacts_dir.resolve()
    work.mkdir(parents=True, exist_ok=True)
    priv = serialization.load_pem_private_key(args.private_key.read_bytes(), password=None)
    pk_hex = priv.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw).hex()
    print(f"Update feed signing public key: {pk_hex}", flush=True)

    base_url = f"https://github.com/looopmax/OnAgents/releases/download/{args.tag}"
    assets = {}

    def add(path: Path | None):
        if path is not None and path.is_file():
            assets[path.name] = path
            return path
        return None

    entries = []
    mac_zip = add(find_one(work, f"OnAgents-{args.tag[1:]}+*-macos.zip"))
    if mac_zip:
        entries.append(artifact("macos", f"{base_url}/{mac_zip.name}", mac_zip, args.workspace_schema))
    add(find_one(work, f"OnAgents-{args.tag[1:]}+*-macos.dmg"))

    win_setup = add(find_one(work, "OnAgents-*-windows-*-setup.exe") or find_one(work, "*-setup.exe"))
    if win_setup:
        entries.append(artifact("windows-x64", f"{base_url}/{win_setup.name}", win_setup, args.workspace_schema))

    manifest_url = ""
    tar = add(work / f"OnAgents-{args.tag[1:]}-linux-x64.tar.gz")
    if tar:
        if args.linux_key:
            manifest_path = work / f"OnAgents-{args.tag[1:]}-linux-x64.manifest.json"
            subprocess.run([
                sys.executable, str(ROOT / "tool/release_linux.py"), "sign",
                "--channel", args.channel, "--private-key", str(args.linux_key),
                "--package", str(tar), "--manifest", str(manifest_path),
            ], check=True)
            add(manifest_path)
            manifest_url = f"{base_url}/{manifest_path.name}"
        entries.append(artifact("linux-x64-tar", f"{base_url}/{tar.name}", tar, args.workspace_schema, manifest_url))
    for ext, target in (("deb", "linux-x64-deb"), ("rpm", "linux-x64-rpm")):
        f = add(work / f"OnAgents-{args.tag[1:]}-linux-x64.{ext}")
        if f:
            entries.append(artifact(target, f"{base_url}/{f.name}", f, args.workspace_schema))

    for abi, target in (("arm64-v8a", "android-arm64"), ("armeabi-v7a", "android-armv7"), ("x86_64", "android-x64")):
        apk = add(work / f"app-{abi}-release.apk")
        if apk:
            entries.append(artifact(target, f"{base_url}/{apk.name}", apk, args.workspace_schema))

    if not entries:
        raise SystemExit("No release artifacts found to index.")

    m = re.search(r"(?m)^version:\s*\d+\.\d+\.\d+\+(\d+)\s*$", (ROOT / "apps/client/pubspec.yaml").read_text())
    if not m:
        raise SystemExit("Cannot read build number from pubspec.yaml")

    now = int(time.time())
    body = {
        "format": 1,
        "channel": args.channel,
        "build": int(m.group(1)),
        "version": args.tag[1:],
        "notes": args.notes or f"OnAgents {args.tag} release",
        "notesUrl": f"https://github.com/looopmax/OnAgents/releases/tag/{args.tag}",
        "issued": now,
        "expires": now + 30 * 86400,
        "minSupportedBuild": args.min_supported_build,
        "rolloutPercent": args.rollout_percent,
        "revokedBuilds": sorted(set(args.revoked_build)),
        "artifacts": entries,
    }
    envelope = update_index.wrap_envelope(
        update_index.validate_index_body(body, args.channel), priv, update_index.INDEX_CONTEXT
    )
    index_file = work / "update-index.json"
    index_file.write_bytes(envelope)
    parsed = update_index.unwrap_envelope(index_file.read_bytes(), priv.public_key(), update_index.INDEX_CONTEXT)
    update_index.validate_index_body(parsed, args.channel)
    assets["update-index.json"] = index_file

    lines = []
    for name in sorted(assets):
        if name == "SHA256SUMS":
            continue
        _, digest = sha256_file(assets[name])
        lines.append(f"{digest}  {name}")
    sums = work / "SHA256SUMS"
    sums.write_text("\n".join(lines) + "\n", encoding="utf-8")
    assets["SHA256SUMS"] = sums

    print(f"Signed update-index.json verified locally for build {body['build']} ({len(entries)} artifacts).", flush=True)
    if args.dry_run:
        print(f"Dry run complete. Assets staged in {work}", flush=True)
        return

    exists = subprocess.run(["gh", "release", "view", args.tag, "--json", "tagName"], capture_output=True).returncode == 0
    asset_paths = [str(p) for p in assets.values()]
    if exists:
        cmd = ["gh", "release", "upload", args.tag, *asset_paths, "--clobber"]
    else:
        cmd = [
            "gh", "release", "create", args.tag, *asset_paths,
            "--target", args.target_sha, "--title", f"OnAgents {args.tag}", "--notes",
            args.notes or f"OnAgents {args.tag} release.",
        ]
        if args.draft:
            cmd.append("--draft")
        if args.prerelease:
            cmd.append("--prerelease")
    subprocess.run(cmd, check=True)
    print(f"Published GitHub release {args.tag} with {len(assets)} assets.", flush=True)


if __name__ == "__main__":
    main()
