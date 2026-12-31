"""Sign and verify Android split APKs separately from the Gradle build."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

from client_config import client_version

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = ROOT / "apps/client/build/app/outputs/flutter-apk"
# FlutterPluginConstants.ABI_VERSION in Flutter 3.41.
OFFSETS = {"armeabi-v7a": 1000, "arm64-v8a": 2000, "x86_64": 4000}
STORE = "ONAGENTS_ANDROID_STORE_PASSWORD"
KEY = "ONAGENTS_ANDROID_KEY_PASSWORD"


def fingerprint(text: str) -> str:
    pin = text.replace(":", "").lower()
    if not re.fullmatch(r"[0-9a-f]{64}", pin):
        raise ValueError("Supply the expected SHA-256 fingerprint of the signing certificate.")
    return pin


def android_tools() -> Path:
    if path := os.environ.get("ANDROID_BUILD_TOOLS"):
        return Path(path)
    home = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not home:
        raise ValueError("Set ANDROID_HOME to the Android SDK.")
    return Path(home) / "build-tools/36.0.0"


def check_certificate(report: str, expected: str) -> None:
    certs = re.findall(r"(?m)^Signer #\d+ certificate SHA-256 digest: (\w+)$", report)
    if len(certs) != 1 or fingerprint(certs[0]) != expected:
        raise ValueError("The APK signer does not match the single pinned release certificate.")
    if re.search(r"(?im)^Signer #\d+ certificate DN: .*CN\s*=\s*Android Debug\b", report):
        raise ValueError("The Android debug certificate is not a distribution key.")
    if not re.search(r"(?m)^Verified using v[23] scheme .*: true$", report):
        raise ValueError("A verified APK Signature Scheme v2 or v3 signature is required.")


def check_version(badging: str, arch: str) -> None:
    version, build = client_version()
    code = OFFSETS[arch] + build
    if not 0 < build < 1000 or not badging.startswith(
        f"package: name='dev.looopmax.onagents' versionCode='{code}' versionName='{version}' "
    ):
        raise ValueError(f"Unexpected application or build number for {arch}.")
    permissions = set(re.findall(r"(?m)^uses-permission[^:]*: name='([^']+)'", badging))
    if "android.permission.INTERNET" not in permissions or permissions - {
        "android.permission.INTERNET",
        "android.permission.REQUEST_INSTALL_PACKAGES",
        "dev.looopmax.onagents.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
    }:
        raise ValueError(f"Unexpected permissions in {arch}.")


def apk(folder: Path, arch: str) -> Path:
    return folder / f"app-{arch}-release.apk"


def check(folder: Path, pin: str, *, unsigned: bool = False) -> None:
    tools = android_tools()
    for abi in OFFSETS:
        path = apk(folder, abi)
        if not path.is_file() or path.is_symlink():
            raise ValueError(f"Missing regular APK file for {abi}.")
        with zipfile.ZipFile(path) as archive:
            names = archive.namelist()
            if len(names) != len(set(names)) or archive.testzip() is not None:
                raise ValueError("Duplicate or damaged APK entry.")
            if unsigned and any(re.match(r"META-INF/[^/]+\.(SF|RSA|DSA|EC)$", n, re.I) for n in names):
                raise ValueError("Refusing to sign an APK with an existing signature.")
        badging = subprocess.check_output([tools / "aapt", "dump", "badging", path], text=True)
        check_version(badging, abi)
        if not unsigned:
            report = subprocess.check_output(
                [tools / "apksigner", "verify", "--verbose", "--print-certs", path], text=True
            )
            check_certificate(report, pin)
    subprocess.run(
        [ROOT / "tool/check_android_apks.sh", *(["--unsigned"] if unsigned else [])],
        env={**os.environ, "ONAGENTS_APK_DIR": str(folder.resolve())}, check=True,
    )


def sign(source: Path, destination: Path, store: Path, alias: str, pin: str) -> None:
    secrets = {name: os.environ.pop(name) for name in (STORE, KEY) if name in os.environ}
    store = store.resolve(strict=True)
    if store.is_relative_to(ROOT) or not store.is_file() or store.stat().st_mode & 0o077:
        raise ValueError("Keep the keystore outside the repository and restrict it to the owner.")
    if not secrets.get(STORE) or not alias.strip():
        raise ValueError(f"Provide the alias and {STORE} only to the isolated signing step.")
    if destination.exists() or destination.is_symlink():
        raise ValueError("Choose a new output directory. Existing distributions are never overwritten.")
    env = {**os.environ, **secrets}
    cert = subprocess.check_output(
        ["keytool", "-exportcert", "-keystore", store, "-alias", alias, "-storepass:env", STORE],
        env=env,
    )
    if hashlib.sha256(cert).hexdigest() != pin:
        raise ValueError("Keystore certificate differs from the expected release fingerprint.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".sign-", dir=destination.parent) as tmp:
        staging = Path(tmp)
        signed = staging / "signed"
        signed.mkdir(mode=0o700)
        for arch in OFFSETS:
            shutil.copyfile(apk(source, arch), apk(staging, arch))
        check(staging, pin, unsigned=True)
        for arch in OFFSETS:
            subprocess.run([
                android_tools() / "apksigner", "sign", "--ks", store, "--ks-key-alias", alias,
                "--ks-pass", f"env:{STORE}", "--key-pass", f"env:{KEY if KEY in secrets else STORE}",
                "--v1-signing-enabled", "false", "--v2-signing-enabled", "true",
                "--v3-signing-enabled", "true", "--v4-signing-enabled", "false",
                "--out", apk(signed, arch), apk(staging, arch),
            ], env=env, check=True)
        check(signed, pin)
        signed.rename(destination)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--certificate-sha256", type=fingerprint, required=True)
    sub = parser.add_subparsers(dest="command", required=True)
    verify = sub.add_parser("check")
    verify.add_argument("folder", type=Path)
    signing = sub.add_parser("sign")
    signing.add_argument("--source", type=Path, default=DEFAULT)
    signing.add_argument("--out", type=Path, required=True)
    signing.add_argument("--keystore", type=Path, required=True)
    signing.add_argument("--alias", required=True)
    args = parser.parse_args()
    try:
        if args.command == "sign":
            sign(args.source, args.out, args.keystore, args.alias, args.certificate_sha256)
        else:
            check(args.folder, args.certificate_sha256)
    except (ValueError, OSError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    print("PASS  three split APKs match the pinned certificate, build number and permissions")


if __name__ == "__main__":
    main()
