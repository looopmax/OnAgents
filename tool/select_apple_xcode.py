#!/usr/bin/env python3
"""Select a non-RC, non-beta Xcode >= 27 installation on a macOS host.

RC / beta versions are intentionally skipped for App Store Connect uploads.
"""
from __future__ import annotations

import argparse
import os
import plistlib
import subprocess
import sys
from pathlib import Path


def _version_tuple(text: str) -> tuple[int, ...]:
    parts = []
    for chunk in str(text).strip().split("."):
        digits = "".join(ch for ch in chunk if ch.isdigit())
        parts.append(int(digits) if digits else 0)
    return tuple(parts)


def discover(app_dirs: list[Path], min_major: int = 27) -> tuple[Path, str] | None:
    best: tuple[tuple[int, ...], Path, str] | None = None
    candidates: list[Path] = []
    for base in app_dirs:
        if base.is_dir():
            candidates.extend(p for p in base.glob("Xcode*.app") if p.is_dir())
    for app in candidates:
        name_lower = app.name.lower()
        if "beta" in name_lower or "rc" in name_lower or "release_candidate" in name_lower:
            continue
        version_plist = app / "Contents/version.plist"
        info_plist = app / "Contents/Info.plist"
        version = None
        if version_plist.is_file():
            with version_plist.open("rb") as f:
                version = plistlib.load(f).get("CFBundleShortVersionString")
        if not version and info_plist.is_file():
            with info_plist.open("rb") as f:
                version = plistlib.load(f).get("CFBundleShortVersionString")
        if not version:
            continue
        vlow = str(version).lower()
        if "beta" in vlow or "rc" in vlow:
            continue
        major_str = str(version).split(".")[0]
        if not major_str.isdigit() or int(major_str) < min_major:
            continue
        vt = _version_tuple(version)
        if best is None or vt > best[0]:
            best = (vt, app, str(version))
    return (best[1], best[2]) if best else None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", type=Path, action="append", default=[])
    parser.add_argument("--min-major", type=int, default=27)
    parser.add_argument("--apply", action="store_true", help="Run xcode-select and runFirstLaunch")
    args = parser.parse_args()

    dirs = args.dir or [Path("/Applications")]
    found = discover(dirs, args.min_major)
    if not found:
        print(f"::error::No non-RC Xcode >= {args.min_major} found in {[str(d) for d in dirs]}", file=sys.stderr)
        return 1
    app, version = found
    dev = app / "Contents/Developer"
    print(f"Selected Xcode {version} at {app}")
    if args.apply:
        subprocess.run(["sudo", "xcode-select", "-s", str(dev)], check=True)
        subprocess.run(["sudo", "xcodebuild", "-runFirstLaunch"], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
