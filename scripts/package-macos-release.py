#!/usr/bin/env python3
"""Notarize and staple a Developer ID signed OnAgents.app, then build release assets.

Outputs into --out:
  OnAgents-<version>+<build>-macos.zip   (stapled .app, used by automatic updater)
  OnAgents-<version>+<build>-macos.dmg   (signed, notarized, stapled disk image)
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile


def run(*args):
    print("+", " ".join(str(a) for a in args), flush=True)
    subprocess.run([str(a) for a in args], check=True)


def notary_args(profile, key_path, key_id, issuer):
    if profile:
        return ["--keychain-profile", profile]
    if key_path and key_id and issuer:
        return ["--key", key_path, "--key-id", key_id, "--issuer", issuer]
    raise SystemExit("Provide --keychain-profile or APPLE_NOTARY_KEY / KEY_ID / ISSUER.")


def sha256(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--identity", default=os.environ.get("ONAGENTS_MACOS_SIGN_IDENTITY", ""))
    parser.add_argument("--keychain-profile", default=os.environ.get("ONAGENTS_NOTARY_PROFILE", ""))
    parser.add_argument("--key-path", default=os.environ.get("APPLE_NOTARY_KEY", ""))
    parser.add_argument("--key-id", default=os.environ.get("APPLE_NOTARY_KEY_ID", ""))
    parser.add_argument("--issuer", default=os.environ.get("APPLE_NOTARY_ISSUER", ""))
    args = parser.parse_args()

    app = args.app.resolve()
    if not app.is_dir() or app.suffix != ".app":
        raise SystemExit(f"Expected .app bundle, got {app}")
    if not args.identity or args.identity == "-":
        raise SystemExit("macOS distribution requires ONAGENTS_MACOS_SIGN_IDENTITY (Developer ID Application).")

    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    build = str(info["CFBundleVersion"])
    args.out.mkdir(parents=True, exist_ok=True)
    name = f"OnAgents-{version}+{build}-macos"
    zip_out = args.out / f"{name}.zip"
    dmg_out = args.out / f"{name}.dmg"

    with tempfile.TemporaryDirectory(prefix="oa-mac-rel-") as tmp:
        tmp = Path(tmp)
        # Notarize the app bundle via a submission zip, then staple into the real bundle.
        submit_zip = tmp / "notary-app.zip"
        run("ditto", "-c", "-k", "--keepParent", app, submit_zip)
        run("xcrun", "notarytool", "submit", submit_zip, *notary_args(args.keychain_profile, args.key_path, args.key_id, args.issuer), "--wait")
        run("xcrun", "stapler", "staple", app)
        run("xcrun", "stapler", "validate", app)
        run("codesign", "--verify", "--deep", "--strict", "--verbose", app)
        run("spctl", "--assess", "--type", "execute", "-vv", app)

        # Update package: archive the stapled bundle with ditto (preserves signatures).
        run("ditto", "-c", "-k", "--keepParent", "--norsrc", app, zip_out)

        # Human download DMG: signed, notarized, stapled.
        vol = tmp / "volume"
        vol.mkdir()
        run("ditto", app, vol / "OnAgents.app")
        os.symlink("/Applications", vol / "Applications")
        run("hdiutil", "create", "-volname", "OnAgents", "-srcfolder", vol, "-format", "UDZO", dmg_out)
        run("codesign", "--force", "--sign", args.identity, "--options", "runtime", "--timestamp", dmg_out)
        run("xcrun", "notarytool", "submit", dmg_out, *notary_args(args.keychain_profile, args.key_path, args.key_id, args.issuer), "--wait")
        run("xcrun", "stapler", "staple", dmg_out)

    report = {
        "target": "macos",
        "version": version,
        "build": int(build),
        "zip": {"name": zip_out.name, "size": zip_out.stat().st_size, "sha256": sha256(zip_out)},
        "dmg": {"name": dmg_out.name, "size": dmg_out.stat().st_size, "sha256": sha256(dmg_out)},
    }
    (args.out / "report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    (args.out / "SHA256SUMS").write_text(
        f"{report['zip']['sha256']}  {zip_out.name}\n{report['dmg']['sha256']}  {dmg_out.name}\n",
        encoding="utf-8",
    )
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
