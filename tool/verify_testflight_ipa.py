#!/usr/bin/env python3
"""Check the exact IPA to upload on macOS. Usage: verify_testflight_ipa.py IPA BUNDLE_ID BUILD."""

from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import zipfile


def require(ok, message):
    if not ok:
        raise SystemExit(f"Invalid TestFlight IPA: {message}")


def verify(ipa, bundle_id, build):
    with tempfile.TemporaryDirectory() as temp, zipfile.ZipFile(ipa) as archive:
        subprocess.run(["ditto", "-x", "-k", ipa, temp], check=True)
        apps = list(Path(temp).glob("Payload/*.app"))
        require(len(apps) == 1, "expected exactly one top-level app")
        app = apps[0]
        info = plistlib.loads((app / "Info.plist").read_bytes())
        require(info.get("CFBundleIdentifier") == bundle_id, "bundle ID mismatch")
        require(str(info.get("CFBundleVersion")) == build, "build number mismatch")
        require(info.get("DTPlatformName") == "iphoneos", "not an iOS device build")

        frameworks = app / "Frameworks"
        binaries = {app / info["CFBundleExecutable"], frameworks / "App.framework/App",
                    frameworks / "Flutter.framework/Flutter"}
        binaries.update(app.rglob("*.dylib"))
        for framework in app.rglob("*.framework"):
            binaries.add(framework / framework.stem)
        for binary in sorted(binaries):
            name = binary.relative_to(temp).as_posix()
            require(binary.is_file(), f"missing {name}")
            # Read ZIP modes directly so the runner's extraction umask cannot skew results.
            mode = archive.getinfo(name).external_attr >> 16
            require(mode & 0o555 == 0o555, f"{name} is not readable/executable ({mode & 0o777:o})")
            archs = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
            require(archs == ["arm64"], f"{name} has unexpected architectures {archs}")

        subprocess.run(["codesign", "--verify", "--deep", "--strict", "--verbose=2",
                        "-R=anchor apple generic", app], check=True)
        signed = plistlib.loads(subprocess.check_output(
            ["codesign", "-d", "--entitlements", "-", "--xml", app]))
        require(not signed.get("get-task-allow"), "debug entitlement enabled")
        require("Default" in signed.get("com.apple.developer.applesignin", []),
                "missing Sign in with Apple entitlement")
        app_id = signed.get("application-identifier", "")
        require(app_id.partition(".")[2] == bundle_id, "signed application identifier mismatch")
        print(f"Verified {bundle_id} build {build}, {len(binaries)} arm64 executables and signature")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    verify(*sys.argv[1:])
