"""Build the self-contained application bundle for Linux x86-64.

Flutter's normal build stays client-only. This developer script adds the
independent Host and notices, and deliberately does not package model weights.
"""

import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tarfile
import tempfile

from client_config import client_version, validate_config


ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "apps/client"
HOST = ROOT / "apps/host"
BUNDLE = CLIENT / "build/linux/x64/release/bundle"
DIST = ROOT / "dist"
FEATURES = ["--locked", "--features", "inference"]


def notices(packages: list[dict], output: Path) -> None:
    output.mkdir(exist_ok=True)
    sdk = Path(shutil.which("flutter")).resolve().parents[1]
    engine = sdk / "bin/cache/artifacts/engine/linux-x64-release"
    shutil.copyfile(engine / "LICENSE.flutter_gtk.md", output / "Flutter-gtk.md")
    with gzip.open(BUNDLE / "data/flutter_assets/NOTICES.Z") as source:
        (output / "Flutter-assets.txt").write_bytes(source.read())
    shutil.copyfile(CLIENT / "assets/licenses/Apache-2.0.txt", output / "Apache-2.0.txt")
    with (output / "Rust-dependencies.txt").open("w", encoding="utf-8") as out:
        for item in sorted(packages, key=lambda p: p["name"]):
            if item["source"] is None:
                continue
            directory = Path(item["manifest_path"]).parent
            print("\n" + "=" * 72, file=out)
            print(item["name"], item["version"], item["license"], file=out)
            print(item["repository"] or "", file=out)
            if item["name"] == "libdbus-sys":
                # The embedded C library has a separate license from its Rust bindings.
                shutil.copyfile(directory / "vendor/dbus/COPYING", output / "libdbus.txt")
                print("libdbus source: https://crates.io/crates/libdbus-sys/" + item["version"],
                      file=out)
            if item["name"] == "llama-cpp-sys-2":
                shutil.copyfile(directory / "llama.cpp/LICENSE", output / "llama.cpp.txt")
            for path in sorted(directory.iterdir()):
                if path.is_file() and path.name.lower().startswith(
                    ("license", "licence", "copying", "notice", "unlicense")
                ):
                    print(path.read_text(encoding="utf-8", errors="replace"), file=out)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gles", type=Path, help="Optional Debian libGLESv2.so.2")
    parser.add_argument("--gles-license", type=Path, help="Matching copyright file")
    parser.add_argument("--auth-config", type=Path, help="Only the public URL and publishable key for GitHub login")
    args = parser.parse_args()
    if bool(args.gles) != bool(args.gles_license):
        parser.error("Supply both --gles and --gles-license, or neither.")
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("The desktop package currently targets Linux x86-64.")
    flutter_build = ["flutter", "build", "linux", "--release", "--no-pub"]
    if args.auth_config:
        try:
            config = validate_config(args.auth_config)
        except ValueError as error:
            parser.error(str(error))
        flutter_build.append(f"--dart-define-from-file={config}")

    subprocess.run(["cargo", "build", "--release", *FEATURES], cwd=HOST, check=True)
    subprocess.run(["cargo", "build", "--locked", "--release", "-p", "onagents-updater"], cwd=ROOT, check=True)
    metadata = json.loads(subprocess.check_output(
        ["cargo", "metadata", "--format-version", "1", "--filter-platform",
         "x86_64-unknown-linux-gnu", *FEATURES], cwd=HOST
    ))
    subprocess.run(["flutter", "pub", "get", "--enforce-lockfile"], cwd=CLIENT, check=True)
    subprocess.run(flutter_build, cwd=CLIENT, check=True)
    host = Path(metadata["target_directory"]) / "release/onagents-host"
    shutil.copyfile(host, BUNDLE / "onagents-host")
    (BUNDLE / "onagents-host").chmod(0o755)
    target_root = Path(metadata["target_directory"])
    updater = target_root / "release/onagents-updater"
    shutil.copyfile(updater, BUNDLE / "onagents-updater")
    (BUNDLE / "onagents-updater").chmod(0o755)
    notices(metadata["packages"], BUNDLE / "licenses")
    if args.gles:
        shutil.copyfile(args.gles, BUNDLE / "lib/libGLESv2.so.2")
        shutil.copyfile(args.gles_license, BUNDLE / "licenses/libgles2.txt")

    version, build = client_version()
    # The signed update manifest is bound to this identity and schema.
    receipt = {
        "application": "dev.looopmax.onagents", "target": "linux-x64",
        "version": version, "build": build, "workspace": 8,
        # The client bundles public GitHub login configuration even without --auth-config.
        "login": True,
    }
    (BUNDLE / "data/release.json").write_text(
        json.dumps(receipt, sort_keys=True) + "\n", encoding="utf-8"
    )
    DIST.mkdir(exist_ok=True)
    archive = DIST / f"OnAgents-{version}-linux-x64.tar.gz"

    def clean(info: tarfile.TarInfo) -> tarfile.TarInfo:
        info.uid = info.gid = 0
        info.uname = info.gname = ""
        info.mode = 0o755 if info.isdir() or info.mode & 0o111 else 0o644
        return info

    with tempfile.TemporaryDirectory(dir=DIST) as stage:
        temp = Path(stage) / archive.name
        with tarfile.open(temp, "w:gz") as tar:
            tar.add(BUNDLE, arcname="OnAgents", filter=clean)
        os.replace(temp, archive)
    with archive.open("rb") as data:
        checksum = hashlib.file_digest(data, "sha256").hexdigest()
    print(f"{checksum}  {archive.name}")


if __name__ == "__main__":
    main()
