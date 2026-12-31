#!/usr/bin/env python3
"""Guard Apple builds against uploading builds made with an outdated Xcode / iOS SDK.

Modes:
  --env          Check the active xcodebuild / xcrun toolchain (Xcode >= 27, iOS SDK >= 27).
  --archive PATH Check an archived .app's Info.plist DTSDKName / DTXcode before export.
"""
from __future__ import annotations

import argparse
import plistlib
import re
import subprocess
import sys
import zipfile
from pathlib import Path

MIN_XCODE_MAJOR = 27
MIN_IOS_SDK_MAJOR = 27


def parse_major(value: str) -> int:
    match = re.match(r"^(\d+)(?:\.(\d+))?", str(value).strip())
    if not match:
        raise ValueError(f"Cannot parse version: {value!r}")
    return int(match.group(1))


def xcode_build_number_from_dtxcode(value: str) -> int:
    # Info.plist DTXcode is e.g. "2740" for Xcode 27.4, "2701" for 27.1; bare "27" handled too.
    v = str(value).strip()
    if not re.fullmatch(r"\d{2,4}", v):
        raise ValueError(f"Invalid DTXcode: {value!r}")
    if len(v) <= 2:
        return int(v) * 100
    major = int(v[:-2])
    minor = int(v[-2:])
    return major * 100 + minor


def validate_versions(xcode_version: str, sdk_version: str) -> None:
    if parse_major(xcode_version) < MIN_XCODE_MAJOR:
        raise ValueError(
            f"Xcode {xcode_version} is too old: App Store Connect requires Xcode {MIN_XCODE_MAJOR}+ from April 2027 (build with Xcode 27 or newer)."
        )
    if parse_major(sdk_version) < MIN_IOS_SDK_MAJOR:
        raise ValueError(
            f"iOS SDK {sdk_version} is too old (report 90725): App Store Connect requires iOS {MIN_IOS_SDK_MAJOR} SDK or newer from April 2027."
        )


def check_archive(archive_path: Path) -> None:
    apps = list(archive_path.glob("Products/Applications/*.app"))
    if len(apps) != 1:
        raise ValueError(f"Expected exactly one .app inside {archive_path}, found {len(apps)}")
    info_path = apps[0] / "Info.plist"
    with info_path.open("rb") as f:
        info = plistlib.load(f)
    sdk_name = str(info.get("DTSDKName", ""))
    dtxcode = str(info.get("DTXcode", ""))
    dtplatform = str(info.get("DTPlatformName", ""))
    match = re.fullmatch(r"iphoneos(\d+(?:\.\d+)?)", sdk_name)
    if not match or dtplatform != "iphoneos":
        raise ValueError(f"Archived app was not built for an iOS device SDK: DTSDKName={sdk_name!r}")
    sdk_version = match.group(1)
    major_xcode = int(dtxcode[:2]) if len(dtxcode) >= 3 else int(dtxcode)
    if major_xcode < MIN_XCODE_MAJOR or parse_major(sdk_version) < MIN_IOS_SDK_MAJOR:
        raise ValueError(
            f"Archive rejected (App Store 90725 guard): built with Xcode {dtxcode}, SDK {sdk_name}. "
            f"Rebuild with Xcode {MIN_XCODE_MAJOR}+ / iOS {MIN_IOS_SDK_MAJOR} SDK+."
        )
    print(f"Archive SDK guard passed: DTSDKName={sdk_name}, DTXcode={dtxcode}")


def check_ipa(ipa_path: Path) -> None:
    with zipfile.ZipFile(ipa_path) as zf:
        names = [
            n for n in zf.namelist()
            if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)
        ]
        if len(names) != 1:
            raise ValueError(f"Expected one Payload/*.app/Info.plist in {ipa_path}, found {len(names)}")
        raw = zf.read(names[0])
    info = plistlib.loads(raw)
    _verify_info(info, label=f"IPA {names[0]}")


def _verify_info(info: dict, label: str) -> None:
    sdk_name = str(info.get("DTSDKName", ""))
    dtxcode = str(info.get("DTXcode", ""))
    dtplatform = str(info.get("DTPlatformName", ""))
    match = re.fullmatch(r"iphoneos(\d+(?:\.\d+)?)", sdk_name)
    if not match or dtplatform != "iphoneos":
        raise ValueError(f"{label} was not built for an iOS device SDK: DTSDKName={sdk_name!r}")
    sdk_version = match.group(1)
    major_xcode = int(dtxcode[:2]) if len(dtxcode) >= 3 else int(dtxcode)
    if major_xcode < MIN_XCODE_MAJOR or parse_major(sdk_version) < MIN_IOS_SDK_MAJOR:
        raise ValueError(
            f"{label} rejected (App Store 90725 guard): built with Xcode {dtxcode}, SDK {sdk_name}. "
            f"Rebuild with Xcode {MIN_XCODE_MAJOR}+ / iOS {MIN_IOS_SDK_MAJOR} SDK+."
        )
    print(f"{label} SDK guard passed: DTSDKName={sdk_name}, DTXcode={dtxcode}")


def check_env() -> None:
    out = subprocess.check_output(["xcodebuild", "-version"], text=True)
    first = out.splitlines()[0].strip()
    xcode_version = first.replace("Xcode", "").strip()
    sdk_version = subprocess.check_output(
        ["xcrun", "--sdk", "iphoneos", "--show-sdk-version"], text=True
    ).strip()
    dev_dir = subprocess.check_output(["xcode-select", "-p"], text=True).strip()
    validate_versions(xcode_version, sdk_version)
    print(f"Toolchain SDK guard passed: {first}, iOS SDK {sdk_version}, DEVELOPER_DIR={dev_dir}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env", action="store_true")
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--ipa", type=Path)
    args = parser.parse_args()
    try:
        if args.ipa:
            check_ipa(args.ipa)
        elif args.archive:
            check_archive(args.archive)
        elif args.env:
            check_env()
        else:
            parser.error("Supply --ipa, --archive or --env")
    except (ValueError, OSError, KeyError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
