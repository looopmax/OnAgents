"""Package and verify the embeddable Rust workspace without any app sources."""

import argparse
import gzip
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tarfile
import tempfile
import tomllib

from check_architecture import PORTABLE

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"


def dependencies(lock: Path) -> set[tuple]:
    return {
        (p["name"], p["version"], p.get("source"), p.get("checksum"))
        for p in tomllib.loads(lock.read_text())["package"]
    }


def prepare(stage: Path, with_hosts: bool = False) -> str:
    manifest = (ROOT / "Cargo.toml").read_text()
    workspace = tomllib.loads(manifest)["workspace"]
    version = workspace["package"]["version"]
    members = {f"crates/{name}" for name in PORTABLE | {"storage", "mobile", "mail"}}
    members.add("tests/embedded")
    if with_hosts:
        members.add("crates/network")
    for folder in sorted(members):
        source = ROOT / folder
        for path in [source / "Cargo.toml", *source.rglob("*.rs")]:
            if "target" not in path.relative_to(source).parts:
                dest = stage / path.relative_to(ROOT)
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
    for path in [
        "protocols/hosts.proto", "protocols/agent_ui.proto", "protocols/local.proto", "tool/check_embedded_android.sh",
        "crates/mobile/include/onagents_mobile.h", "crates/mobile/include/module.modulemap",
        "crates/mobile/tests/abi.c", "crates/mobile/tests/abi.swift", "crates/mobile/tests/import.cc",
        "tool/check_mobile_abi.sh", "tool/check_mobile_swift.sh", "tool/check_mobile_targets.sh",
    ]:
        (stage / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / path, stage / path)
    shutil.copyfile(ROOT / "crates/README.md", stage / "README.md")

    # Keep the package metadata and dependency declarations from the real
    # workspace. A portable checkout must not refer to absent Cargo manifests.
    unused = {
        key for key, dep in workspace["dependencies"].items()
        if isinstance(dep, dict) and "path" in dep and dep["path"] not in members
    }
    shared = manifest[manifest.index("[workspace.package]"):]
    with (stage / "Cargo.toml").open("w") as out:
        print("[workspace]", file=out)
        print(f'resolver = "{workspace["resolver"]}"', file=out)
        print('members = ["crates/*", "tests/embedded"]\n', file=out)
        for line in shared.splitlines():
            if line.partition("=")[0].strip() not in unused:
                print(line, file=out)

    # Cargo prunes packages that only the desktop uses. Refuse to ship any
    # newly resolved external version or changed registry checksum.
    lock = stage / "Cargo.lock"
    shutil.copyfile(ROOT / "Cargo.lock", lock)
    subprocess.run(["cargo", "tree", "--workspace", "--depth", "0"], cwd=stage, check=True)
    if not dependencies(lock) <= dependencies(ROOT / "Cargo.lock"):
        raise RuntimeError("The standalone build would change locked dependencies.")
    return version


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--with-hosts", action="store_true",
                        help="Include and test the optional LAN/QUIC adapter")
    args = parser.parse_args()
    DIST.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DIST) as tmp:
        stage = Path(tmp) / "workspace"
        version = prepare(stage, args.with_hosts)
        # Keep the compiler output outside the source tree and the archive.
        env = {**os.environ, "CARGO_TARGET_DIR": str(Path(tmp) / "target")}
        packages = ["bridge", "cluster", "embedded", "mail", "mobile", "storage"]
        if args.with_hosts:
            packages.append("network")
        flags = [arg for pkg in packages for arg in ("-p", f"onagents-{pkg}")]
        subprocess.run(["cargo", "test", "--locked", *flags], cwd=stage, env=env, check=True)
        if platform.system() in {"Linux", "Darwin"}:
            subprocess.run(["bash", "tool/check_mobile_abi.sh"], cwd=stage, env=env, check=True)
        name = f"OnAgents-{version}-harness" + ("-hosts" if args.with_hosts else "")
        archive = Path(tmp) / f"{name}.tar.gz"
        with archive.open("wb") as raw, gzip.GzipFile(filename="", fileobj=raw, mode="wb",
                                                     mtime=0) as stream:
            with tarfile.open(mode="w", fileobj=stream) as tar:
                for path in sorted(stage.rglob("*")):
                    if path.is_file():
                        info = tarfile.TarInfo(f"{name}/{path.relative_to(stage).as_posix()}")
                        info.mode = 0o755 if path.suffix == ".sh" else 0o644
                        info.size = path.stat().st_size
                        with path.open("rb") as contents:
                            tar.addfile(info, contents)
        checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
        os.replace(archive, DIST / archive.name)
        print(f"{checksum}  {archive.name}")


if __name__ == "__main__":
    main()
