"""Build an unsigned or locally signed native candidate and write a provenance record.

Run python3 tool/package_native.py macos|ios|ios-simulator|windows from a clean
checkout. No release identity, notarization account or publishing token is used.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "apps/client"
SYSTEM = {"macos": "Darwin", "ios": "Darwin", "ios-simulator": "Darwin", "windows": "Windows"}
PLATFORM = {"macos": "macosx", "ios": "iphoneos", "ios-simulator": "iphonesimulator"}
BUNDLE_ID = "dev.looopmax.onagents"


class BuildError(Exception):
    """A controlled non-secret reason retained in the machine-readable report."""


def require(ok, reason):
    if not ok:
        raise BuildError(reason)


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def source():
    sha = output("git", "rev-parse", "HEAD")
    require(re.fullmatch(r"[a-f0-9]{40}", sha), "invalid-commit")
    require(not output("git", "status", "--porcelain"), "dirty-checkout")
    return sha


def version():
    text = (CLIENT / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"(?m)^version:\s*(\d+\.\d+\.\d+)\+([1-9]\d*)\s*$", text)
    require(match, "invalid-version")
    return match.groups()


def sha256(file):
    with file.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


def apple_identity(app, target, release, build):
    contents = app / "Contents" if target == "macos" else app
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == BUNDLE_ID, "unexpected-bundle")
    require(info.get("CFBundleShortVersionString") == release and
            str(info.get("CFBundleVersion")) == build, "unexpected-version")
    require(info.get("DTPlatformName") == PLATFORM[target], "wrong-sdk")
    exe = "OnAgents" if target == "macos" else "Runner"
    require(info.get("CFBundleExecutable") == exe and not any(app.rglob("*.xctest")),
            "unexpected-entry-point")
    bin_dir = contents / "MacOS" if target == "macos" else app
    architectures = sorted(output("lipo", "-archs", bin_dir / exe).split())
    require(architectures and set(architectures) <= {"arm64", "x86_64"}, "unknown-architecture")
    if target == "macos":
        other = sorted(output("lipo", "-archs", bin_dir / "onagents-host").split())
        require(other == architectures, "harness-architecture-mismatch")
    if target == "ios":
        require(architectures == ["arm64"], "wrong-device-slice")
    else:
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    return architectures


def windows_arch(file):
    with file.open("rb") as src:
        require(src.read(2) == b"MZ", "missing-pe-header")
        src.seek(0x3C)
        pos, = struct.unpack("<I", src.read(4))
        src.seek(pos)
        require(src.read(4) == b"PE\x00\x00", "invalid-pe")
        machine, = struct.unpack("<H", src.read(2))
    require(machine in (0x8664, 0xAA64), "unsupported-machine")
    return "x86_64" if machine == 0x8664 else "arm64"


def build_app(target, work):
    env = {key: val for key, val in os.environ.items()
           if not key.startswith(("ONAGENTS_", "SUPABASE_", "NOTARY_"))}
    from client_config import validate_config
    auth_config = validate_config(CLIENT / "production-auth.json")
    if target == "macos":
        env["ONAGENTS_AUTH_CONFIG"] = str(auth_config)
        # Match the native runner, avoiding a universal client with a single-slice helper.
        arch = platform.machine()
        require(arch in ("arm64", "x86_64"), "unsupported-runner")
        config = work / "target.xcconfig"
        config.write_text(f"ARCHS = {arch}\nONLY_ACTIVE_ARCH = YES\n", encoding="ascii")
        env.update(XCODE_XCCONFIG_FILE=str(config), HOST_FEATURES="inference")
        subprocess.run(["bash", "tool/build_macos.sh", "--release"], check=True, cwd=ROOT, env=env)
        return CLIENT / "build/macos/Build/Products/Release/OnAgents.app"
    flutter = shutil.which("flutter")
    require(flutter, "missing-flutter")
    subprocess.run([flutter, "pub", "get", "--enforce-lockfile"], check=True, cwd=CLIENT, env=env)
    args = {"ios": ["ios", "--release", "--no-codesign"],
            "ios-simulator": ["ios", "--debug", "--simulator"],
            "windows": ["windows", "--release"]}
    cmd = [flutter, "build", *args[target], "--no-pub", "--target=lib/main.dart"]
    cmd.append(f"--dart-define-from-file={auth_config}")
    try:
        subprocess.run(cmd, check=True, cwd=CLIENT, env=env)
    except subprocess.CalledProcessError:
        detail = subprocess.run(cmd + ["--verbose"], cwd=CLIENT, env=env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        lines = (detail.stdout or "").splitlines()
        hits = [line for line in lines if re.search(
            r"(?i)(fatal error|error\[|error:|panicked|failed to run custom build|undefined symbol|ld: )", line)]
        print("\n".join(hits[-120:] if hits else lines[-120:]), file=sys.stderr, flush=True)
        raise
    if target == "windows":
        subprocess.run(["cargo", "build", "--locked", "--release", "-p", "onagents-updater"],
                       check=True, cwd=ROOT, env={**env, "PATH": str(Path.home() / ".cargo/bin") + os.pathsep + env.get("PATH", "")})
        target_dir = Path(json.loads(output("cargo", "metadata", "--locked", "--no-deps", "--format-version", "1"))["target_directory"])
        release_dir = CLIENT / "build/windows/x64/runner/Release"
        shutil.copyfile(target_dir / "release/onagents-updater.exe", release_dir / "onagents-updater.exe")
        return release_dir
    return CLIENT / "build/ios" / PLATFORM[target] / "Runner.app"


def archive(app, target, release, build, dest):
    if target != "windows":
        arch = apple_identity(app, target, release, build)
        # ditto preserves framework links and executable modes.
        subprocess.run(["ditto", "-c", "-k", "--keepParent", "--norsrc", app, dest], check=True)
    else:
        arch = [windows_arch(app / "onagents.exe")]
        require(arch == [windows_arch(app / "onagents-host.exe")], "harness-architecture-mismatch")
        require((app / "flutter_windows.dll").is_file() and (app / "data/flutter_assets").is_dir(),
                "missing-flutter-assets")
        with zipfile.ZipFile(dest, "x", zipfile.ZIP_DEFLATED) as bundle:
            for f in sorted(app.rglob("*")):
                require(not f.is_symlink(), "unexpected-link")
                if f.is_file():
                    bundle.write(f, Path("OnAgents") / f.relative_to(app))
    with zipfile.ZipFile(dest) as check:
        require(check.testzip() is None and check.namelist(), "corrupt-archive")
    return arch


def package(target, root):
    out = root / target
    out.mkdir(parents=True, exist_ok=True)
    record = {"schema": 1, "target": target, "status": "failed", "artifact": None,
              "started": datetime.now(timezone.utc).isoformat(), "runner": platform.system()}
    stage = "preflight"
    try:
        release, build = version()
        record.update(version=release, build=int(build), commit=source())
        if platform.system() != SYSTEM[target]:
            record.update(status="unavailable", reason="requires-" + SYSTEM[target])
            return 2
        with tempfile.TemporaryDirectory(dir=out) as tmp:
            work = Path(tmp)
            stage = "compile"
            app = build_app(target, work)
            require(app.is_dir(), "missing-build-output")
            stage = "inspect"
            name = f"OnAgents-{release}+{build}-{target}-{record['commit'][:12]}.zip"
            dest = work / name
            arch = archive(app, target, release, build, dest)
            require(source() == record["commit"], "source-changed")
            signature = "ad-hoc" if target in ("macos", "ios-simulator") else "unsigned"
            result = {"name": name, "sha256": sha256(dest), "bytes": dest.stat().st_size}
            dest.replace(out / name)
            record.update(status="candidate", architectures=arch, signing=signature,
                          profile="debug" if target == "ios-simulator" else "release", artifact=result)
        return 0
    except (BuildError, OSError, ValueError, subprocess.CalledProcessError, struct.error,
            zipfile.BadZipFile, plistlib.InvalidFileException) as exc:
        record.update(stage=stage, reason=str(exc) if isinstance(exc, BuildError) else type(exc).__name__)
        return 1
    finally:
        record.update(finished=datetime.now(timezone.utc).isoformat())
        payload = json.dumps(record, indent=2) + "\n"
        with tempfile.NamedTemporaryFile(dir=out, mode="w", delete=False, encoding="ascii") as file:
            file.write(payload)
        Path(file.name).replace(out / "report.json")
        print(payload, end="")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=SYSTEM)
    sys.exit(package(parser.parse_args().target, ROOT / "dist/native"))
