"""Build Linux .deb and .rpm packages from an OnAgents bundle directory."""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
import gzip
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DESKTOP_ID = "io.github.looopmax.onagents"
DESKTOP_REL = f"usr/share/applications/{DESKTOP_ID}.desktop"
ICON_REL = f"usr/share/icons/hicolor/512x512/apps/{DESKTOP_ID}.png"
APP_INSTALL = "usr/lib/onagents"
BIN_LINK = "usr/bin/onagents"

VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")

DEFAULT_DESKTOP = (
    "[Desktop Entry]\n"
    "Name=OnAgents\n"
    "Exec=onagents\n"
    f"Icon={DESKTOP_ID}\n"
    "Type=Application\n"
    "Categories=Utility;Network;\n"
    "Terminal=false\n"
)


@dataclass
class Payload:
    dirs: set[str] = field(default_factory=set)
    files: dict[str, tuple[int, bytes]] = field(default_factory=dict)
    links: dict[str, str] = field(default_factory=dict)


def _add_dirs(payload: Payload, rel: str) -> None:
    parts = Path(rel).parts
    for i in range(1, len(parts)):
        payload.dirs.add("/".join(parts[:i]))


def _file_mode(rel: str, source: Path) -> int:
    name = Path(rel).name
    if rel in (f"{APP_INSTALL}/onagents", f"{APP_INSTALL}/onagents-host"):
        return 0o755
    if rel.startswith(f"{APP_INSTALL}/lib/") and ".so" in name:
        return 0o755
    if source.stat().st_mode & 0o111:
        return 0o755
    try:
        with source.open("rb") as handle:
            if handle.read(4) == b"\x7fELF":
                return 0o755
    except OSError:
        pass
    return 0o644


def find_icon(bundle: Path) -> Path | None:
    candidates = [
        bundle / "onagents.png",
        bundle / "data" / "onagents.png",
        ROOT / "apps/client/linux/runner/onagents.png",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def desktop_bytes() -> bytes:
    static_desktop = ROOT / "packaging/linux" / f"{DESKTOP_ID}.desktop"
    if static_desktop.is_file():
        return static_desktop.read_bytes()
    return DEFAULT_DESKTOP.encode("utf-8")


def release_receipt(bundle: Path, version: str, build: int) -> bytes:
    expected = {
        "application": "dev.looopmax.onagents",
        "target": "linux-x64",
        "version": version,
        "build": build,
        "workspace": 8,
        "login": True,
    }
    existing_path = bundle / "data/release.json"
    if existing_path.is_file():
        try:
            existing = json.loads(existing_path.read_text(encoding="utf-8"))
        except ValueError:
            existing = None
        if isinstance(existing, dict) and all(existing.get(k) == v for k, v in expected.items()):
            return existing_path.read_bytes()
    return (json.dumps(expected, sort_keys=True) + "\n").encode("utf-8")


def collect_payload(bundle: Path, version: str, build: int, install_format: str) -> Payload:
    bundle = Path(bundle)
    if not (bundle / "onagents").is_file():
        raise ValueError(f"Bundle missing onagents executable: {bundle}")

    payload = Payload()
    payload.dirs.add(APP_INSTALL)
    for dirpath, dirnames, filenames in os.walk(bundle):
        dirnames.sort()
        filenames.sort()
        current = Path(dirpath)
        rel_dir = current.relative_to(bundle).as_posix()
        dest_dir = APP_INSTALL if rel_dir == "." else f"{APP_INSTALL}/{rel_dir}"
        payload.dirs.add(dest_dir)
        for name in filenames:
            src = current / name
            rel_file = f"{dest_dir}/{name}"
            if rel_file == f"{APP_INSTALL}/data/release.json":
                continue
            if src.is_symlink():
                _add_dirs(payload, rel_file)
                payload.links[rel_file] = os.readlink(src)
            elif src.is_file():
                _add_dirs(payload, rel_file)
                payload.files[rel_file] = (_file_mode(rel_file, src), src.read_bytes())

    _add_dirs(payload, f"{APP_INSTALL}/data/release.json")
    payload.files[f"{APP_INSTALL}/data/release.json"] = (
        0o644, release_receipt(bundle, version, build)
    )
    payload.files[f"{APP_INSTALL}/install-format"] = (0o644, f"{install_format}\n".encode("ascii"))

    payload.dirs.add("usr/bin")
    payload.links[BIN_LINK] = f"/{APP_INSTALL}/onagents"

    _add_dirs(payload, DESKTOP_REL)
    payload.files[DESKTOP_REL] = (0o644, desktop_bytes())

    icon = find_icon(bundle)
    if icon is not None:
        _add_dirs(payload, ICON_REL)
        payload.files[ICON_REL] = (0o644, icon.read_bytes())
    return payload


def _tar_info(name: str, mode: int) -> tarfile.TarInfo:
    info = tarfile.TarInfo(name)
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mode = mode
    info.mtime = 0
    return info


def _tar_bytes(payload: Payload) -> bytes:
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w") as tar:
            root_info = _tar_info("./", 0o755)
            root_info.type = tarfile.DIRTYPE
            tar.addfile(root_info)

            entries = []
            for d in payload.dirs:
                entries.append((0 if d == "." else 1, d, "dir"))
            for rel in payload.files:
                entries.append((2, rel, "file"))
            for rel in payload.links:
                entries.append((3, rel, "link"))
            entries.sort()

            seen = set()
            for _, rel, kind in entries:
                arcname = "./" if rel == "." else f"./{rel}"
                if arcname in seen:
                    continue
                seen.add(arcname)
                if kind == "dir":
                    info = _tar_info(arcname, 0o755)
                    info.type = tarfile.DIRTYPE
                    tar.addfile(info)
                elif kind == "link":
                    info = _tar_info(arcname, 0o777)
                    info.type = tarfile.SYMTYPE
                    info.linkname = payload.links[rel]
                    tar.addfile(info)
                else:
                    mode, data = payload.files[rel]
                    info = _tar_info(arcname, mode)
                    info.size = len(data)
                    tar.addfile(info, io.BytesIO(data))
    return buf.getvalue()


def _control_text(payload: Payload, version: str, build: int) -> bytes:
    total_bytes = sum(len(data) for _, data in payload.files.values())
    installed_kib = (total_bytes + 1023) // 1024
    text = (
        "Package: onagents\n"
        f"Version: {version}+{build}\n"
        "Section: utils\n"
        "Priority: optional\n"
        "Architecture: amd64\n"
        "Maintainer: OnAgents <shao.x@outlook.com>\n"
        "Depends: libc6, libgtk-3-0, libglib2.0-0, libegl1, libgles2, libdbus-1-3\n"
        f"Installed-Size: {installed_kib}\n"
        "Description: OnAgents desktop client and local harness\n"
        " OnAgents agent workspace.\n"
    )
    return text.encode("utf-8")


def _ar_member(name: str, content: bytes) -> bytes:
    name_field = f"{name}/".ljust(16).encode("ascii")
    header = (
        name_field
        + b"0".ljust(12)
        + b"0".ljust(6)
        + b"0".ljust(6)
        + f"{0o100644:o}".ljust(8).encode("ascii")
        + str(len(content)).ljust(10).encode("ascii")
        + b"`\n"
    )
    assert len(header) == 60
    padding = b"\n" if len(content) % 2 == 1 else b""
    return header + content + padding


def build_deb(bundle: Path, version: str, build: int, output_path: Path) -> Path:
    if not VERSION_RE.fullmatch(version):
        raise ValueError(f"Invalid version for deb: {version!r}")
    payload = collect_payload(bundle, version, build, "deb")
    data_tar = _tar_bytes(payload)

    control_buf = io.BytesIO()
    control_raw = _control_text(payload, version, build)
    with gzip.GzipFile(fileobj=control_buf, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w") as tar:
            root_info = _tar_info("./", 0o755)
            root_info.type = tarfile.DIRTYPE
            tar.addfile(root_info)
            info = _tar_info("./control", 0o644)
            info.size = len(control_raw)
            tar.addfile(info, io.BytesIO(control_raw))
    control_tar = control_buf.getvalue()

    archive = (
        b"!<arch>\n"
        + _ar_member("debian-binary", b"2.0\n")
        + _ar_member("control.tar.gz", control_tar)
        + _ar_member("data.tar.gz", data_tar)
    )
    output_path = Path(output_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    temp = output_path.with_name(f".{output_path.name}.tmp")
    temp.write_bytes(archive)
    os.replace(temp, output_path)
    return output_path


def materialize_payload(payload: Payload, root: Path) -> None:
    root = Path(root)
    for rel in sorted(payload.dirs):
        target = root / rel
        target.mkdir(parents=True, exist_ok=True)
        target.chmod(0o755)
    for rel, (mode, data) in sorted(payload.files.items()):
        target = root / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        target.chmod(mode)
    for rel, link_target in sorted(payload.links.items()):
        target = root / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() or target.is_symlink():
            target.unlink()
        os.symlink(link_target, target)


def _spec_text(version: str, build: int, stage_dir: Path, has_icon: bool) -> str:
    template_path = ROOT / "packaging/linux/onagents.spec.template"
    if template_path.is_file():
        template = template_path.read_text(encoding="utf-8")
        text = (template
                .replace("@VERSION@", version)
                .replace("@BUILD@", str(build))
                .replace("@STAGE_DIR@", str(stage_dir))
                .replace("@ICON_ENTRY@", ICON_REL if has_icon else ""))
    else:
        icon_line = f"/{ICON_REL}\n" if has_icon else ""
        text = (
            "Name: onagents\n"
            f"Version: {version}\n"
            f"Release: {build}\n"
            "Summary: OnAgents desktop client\n"
            "License: Apache-2.0\n"
            "BuildArch: x86_64\n"
            "AutoReqProv: no\n"
            "Requires: gtk3\n"
            "Requires: glib2\n\n"
            "%description\nOnAgents desktop client and local harness.\n\n"
            "%install\nrm -rf %{buildroot}\nmkdir -p %{buildroot}\n"
            f'cp -a "{stage_dir}"/usr %{{buildroot}}/\n\n'
            "%files\n"
            f"/{APP_INSTALL}\n"
            f"/{BIN_LINK}\n"
            f"/{DESKTOP_REL}\n"
            f"{icon_line}"
        )
    text = "\n".join(line for line in text.splitlines() if line.strip() != "") + "\n"
    return text


def build_rpm(bundle: Path, version: str, build: int, output_path: Path) -> Path | None:
    rpmbuild = shutil.which("rpmbuild")
    if rpmbuild is None:
        print("Skipping rpm: rpmbuild is not installed.", file=sys.stderr)
        return None
    if not VERSION_RE.fullmatch(version):
        raise ValueError(f"Invalid version for rpm: {version!r}")

    payload = collect_payload(bundle, version, build, "rpm")
    with tempfile.TemporaryDirectory(prefix="onagents-rpm-") as temp:
        base = Path(temp)
        topdir = base / "rpmbuild"
        for sub in ("BUILD", "BUILDROOT", "RPMS", "SOURCES", "SPECS", "SRPMS"):
            (topdir / sub).mkdir(parents=True, exist_ok=True)

        stage_dir = base / "stage"
        materialize_payload(payload, stage_dir)

        spec_path = topdir / "SPECS" / "onagents.spec"
        spec_path.write_text(
            _spec_text(version, build, stage_dir,
                       any(p.startswith("usr/share/icons/") for p in payload.files)),
            encoding="utf-8",
        )

        subprocess.run(
            [rpmbuild, "-bb", "--define", f"_topdir {topdir}", str(spec_path)],
            check=True,
        )
        produced = sorted((topdir / "RPMS").rglob("*.rpm"))
        if len(produced) != 1:
            raise RuntimeError(f"Expected exactly one rpm, found: {produced}")

        output_path = Path(output_path)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(produced[0], output_path)
        return output_path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, required=True, help="OnAgents bundle directory")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", type=int, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--only", choices=["deb"], default=None)
    parser.add_argument("--rpm", dest="require_rpm", action="store_true",
                        help="Require building the rpm (fail if rpmbuild is missing)")
    parser.add_argument("--require-rpm", dest="require_rpm", action="store_true",
                        help="Require building the rpm (fail if rpmbuild is missing)")
    args = parser.parse_args(argv)

    if not VERSION_RE.fullmatch(args.version):
        print(f"error: invalid version {args.version!r}", file=sys.stderr)
        return 2
    if args.build < 1:
        print("error: --build must be positive", file=sys.stderr)
        return 2

    args.output_dir.mkdir(parents=True, exist_ok=True)
    deb_path = args.output_dir / f"OnAgents-{args.version}-linux-x64.deb"
    rpm_path = args.output_dir / f"OnAgents-{args.version}-linux-x64.rpm"

    try:
        build_deb(args.bundle, args.version, args.build, deb_path)
        print(f"Built {deb_path}")

        if args.only != "deb":
            if shutil.which("rpmbuild") is None:
                if args.require_rpm:
                    print("error: rpmbuild is required but not installed.", file=sys.stderr)
                    return 2
                print("Skipping rpm: rpmbuild is not installed.", file=sys.stderr)
            else:
                built = build_rpm(args.bundle, args.version, args.build, rpm_path)
                if built is not None:
                    print(f"Built {built}")
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
