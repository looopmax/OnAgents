"""Tests for tool/package_linux_formats.py. Runs with plain system python3."""

from __future__ import annotations

import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

TOOL_DIR = Path(__file__).resolve().parent
ROOT = TOOL_DIR.parent
SCRIPT = TOOL_DIR / "package_linux_formats.py"

sys.path.insert(0, str(TOOL_DIR))
import package_linux_formats as plf  # noqa: E402


def parse_ar(raw: bytes) -> list[tuple[str, bytes]]:
    if not raw.startswith(b"!<arch>\n"):
        raise AssertionError("Missing ar global magic")
    pos = 8
    members = []
    while pos < len(raw):
        if pos + 60 > len(raw):
            raise AssertionError(f"Truncated ar header at {pos}")
        header = raw[pos:pos + 60]
        if len(header) != 60 or header[58:60] != b"`\n":
            raise AssertionError("Invalid 60-byte ar header terminator")
        name = header[0:16].decode("ascii")
        if not name.rstrip().endswith("/"):
            raise AssertionError(f"ar member name lacks trailing slash: {name!r}")
        size_text = header[48:58].decode("ascii").strip()
        if not size_text.isdigit():
            raise AssertionError("Invalid ar member size field")
        size = int(size_text)
        pos += 60
        if pos + size > len(raw):
            raise AssertionError("ar member content exceeds archive length")
        content = raw[pos:pos + size]
        pos += size
        if size % 2 == 1:
            if pos >= len(raw) or raw[pos:pos + 1] != b"\x0a":
                raise AssertionError("Odd-sized ar member not padded with newline")
            pos += 1
        members.append((name.rstrip()[:-1], content))
    if pos != len(raw):
        raise AssertionError("Trailing bytes after ar members")
    return members


def make_bundle(base: Path) -> Path:
    bundle = base / "OnAgents"
    (bundle / "lib").mkdir(parents=True)
    (bundle / "data").mkdir()
    (bundle / "licenses").mkdir()
    (bundle / "onagents").write_bytes(b"#!/bin/sh\necho onagents\n")
    (bundle / "onagents").chmod(0o644)  # packager must enforce 0755
    (bundle / "onagents-host").write_bytes(b"\x7fELF fake host binary")
    (bundle / "onagents-host").chmod(0o755)
    (bundle / "lib/libapp.so").write_bytes(b"\x7fELF fake shared lib")
    (bundle / "lib/libapp.so").chmod(0o644)
    (bundle / "data/icudtl.dat").write_bytes(b"icu-data" * 50)
    (bundle / "data/icudtl.dat").chmod(0o644)
    (bundle / "licenses/Apache-2.0.txt").write_text("Apache License 2.0\n")
    receipt = {
        "application": "dev.looopmax.onagents",
        "target": "linux-x64",
        "version": "0.6.0",
        "build": 27,
        "workspace": 8,
        "login": True,
    }
    (bundle / "data/release.json").write_text(json.dumps(receipt))
    (bundle / "onagents.png").write_bytes(b"\x89PNG\r\n\x1a\nfakepng")
    return bundle


class LinuxPackageTests(unittest.TestCase):
    def test_build_linux_login_receipt(self):
        source = (TOOL_DIR / "build_linux.py").read_text(encoding="utf-8")
        self.assertIn('"login": True', source)

    def test_deb_structure_and_external_tools(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            bundle = make_bundle(base)
            out_dir = base / "out"

            proc = subprocess.run(
                [sys.executable, str(SCRIPT),
                 "--bundle", str(bundle), "--version", "0.6.0", "--build", "27",
                 "--output-dir", str(out_dir), "--only", "deb"],
                capture_output=True, text=True,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)

            deb = out_dir / "OnAgents-0.6.0-linux-x64.deb"
            self.assertTrue(deb.is_file())

            members = parse_ar(deb.read_bytes())
            names = [name for name, _ in members]
            self.assertEqual(names, ["debian-binary", "control.tar.gz", "data.tar.gz"])
            self.assertEqual(members[0][1], b"2.0\n")

            with tarfile.open(fileobj=io.BytesIO(members[1][1]), mode="r:gz") as tar:
                control_member = tar.getmember("./control")
                self.assertEqual((control_member.uid, control_member.gid), (0, 0))
                control = tar.extractfile("./control").read().decode("utf-8")
                self.assertIn("Package: onagents\n", control)
                self.assertIn("Version: 0.6.0+27\n", control)
                self.assertIn("Architecture: amd64\n", control)
                self.assertIn("libdbus-1-3", control)
                self.assertIn("libgtk-3-0", control)
                size_line = [line for line in control.splitlines()
                             if line.startswith("Installed-Size:")][0]
                self.assertGreater(int(size_line.split()[1]), 0)

            with tarfile.open(fileobj=io.BytesIO(members[2][1]), mode="r:gz") as tar:
                tar_members = {m.name: m for m in tar.getmembers()}
                for m in tar.getmembers():
                    self.assertFalse(m.name.startswith("/"), m.name)
                    self.assertNotIn("..", m.name.split("/"), m.name)
                    self.assertEqual(m.uid, 0, m.name)
                    self.assertEqual(m.gid, 0, m.name)
                    self.assertTrue(m.name == "." or m.name.startswith("./"), m.name)

                exe = tar_members["./usr/lib/onagents/onagents"]
                self.assertEqual(exe.mode & 0o777, 0o755)
                host = tar_members["./usr/lib/onagents/onagents-host"]
                self.assertEqual(host.mode & 0o777, 0o755)
                so = tar_members["./usr/lib/onagents/lib/libapp.so"]
                self.assertEqual(so.mode & 0o777, 0o755)
                icu = tar_members["./usr/lib/onagents/data/icudtl.dat"]
                self.assertEqual(icu.mode & 0o777, 0o644)

                link = tar_members["./usr/bin/onagents"]
                self.assertTrue(link.issym())
                self.assertEqual(link.linkname, "/usr/lib/onagents/onagents")

                marker = tar.extractfile("./usr/lib/onagents/install-format").read()
                self.assertEqual(marker, b"deb\n")

                receipt = json.loads(
                    tar.extractfile("./usr/lib/onagents/data/release.json").read().decode()
                )
                self.assertEqual(receipt["version"], "0.6.0")
                self.assertEqual(receipt["build"], 27)
                self.assertIs(receipt["login"], True)

                desktop = tar.extractfile(
                    "./usr/share/applications/io.github.looopmax.onagents.desktop"
                ).read().decode()
                self.assertIn("Name=OnAgents", desktop)
                self.assertIn("Exec=onagents", desktop)
                self.assertIn("Icon=io.github.looopmax.onagents", desktop)
                self.assertIn("Categories=Utility;Network;", desktop)
                self.assertIn(
                    "./usr/share/icons/hicolor/512x512/apps/io.github.looopmax.onagents.png",
                    tar_members,
                )

            # External tool cross-verification
            ar = shutil.which("ar")
            if ar:
                ar_t = subprocess.run([ar, "t", str(deb)], capture_output=True, text=True)
                print(f"[external] {ar} t output:\n{ar_t.stdout.strip()}")
                if ar_t.returncode == 0:
                    self.assertIn("debian-binary", ar_t.stdout)
                    self.assertIn("control.tar.gz", ar_t.stdout)
                    self.assertIn("data.tar.gz", ar_t.stdout)
                else:
                    print(f"[external] ar t unsupported on this platform: {ar_t.stderr.strip()}")

            tar_bin = shutil.which("tar")
            self.assertIsNotNone(tar_bin)
            bsdtar_list = subprocess.run([tar_bin, "-tf", str(deb)],
                                         capture_output=True, text=True)
            print(f"[external] tar -tf {deb.name}:\n{bsdtar_list.stdout.strip()}")
            self.assertEqual(bsdtar_list.returncode, 0, bsdtar_list.stderr)

            # Extract control.tar.gz and data.tar.gz via external tar
            extract_dir = base / "extract"
            extract_dir.mkdir()
            ext_ctrl = subprocess.run(
                [tar_bin, "-xf", str(deb), "-C", str(extract_dir)],
                capture_output=True, text=True,
            )
            self.assertEqual(ext_ctrl.returncode, 0, ext_ctrl.stderr)
            ext_list = subprocess.run(
                [tar_bin, "-tf", str(extract_dir / "data.tar.gz")],
                capture_output=True, text=True,
            )
            self.assertEqual(ext_list.returncode, 0, ext_list.stderr)
            self.assertIn("./usr/lib/onagents/onagents", ext_list.stdout)

    def test_rpm_skip_and_require_flags(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            bundle = make_bundle(base)
            out_dir = base / "out"

            skip = subprocess.run(
                [sys.executable, str(SCRIPT),
                 "--bundle", str(bundle), "--version", "0.6.0", "--build", "27",
                 "--output-dir", str(out_dir)],
                capture_output=True, text=True,
            )
            if shutil.which("rpmbuild") is None:
                self.assertEqual(skip.returncode, 0, skip.stderr)
                self.assertIn("Skipping rpm", skip.stderr)
                req = subprocess.run(
                    [sys.executable, str(SCRIPT),
                     "--bundle", str(bundle), "--version", "0.6.0", "--build", "27",
                     "--output-dir", str(out_dir), "--require-rpm"],
                    capture_output=True, text=True,
                )
                self.assertEqual(req.returncode, 2, req.stderr)
            else:
                self.assertEqual(skip.returncode, 0, skip.stderr)
                rpm_path = out_dir / "OnAgents-0.6.0-linux-x64.rpm"
                self.assertTrue(rpm_path.is_file())
                spec_text = plf._spec_text("0.6.0", 27, base / "stage", True)
                self.assertIn("Release: 27\n", spec_text)
                self.assertIn("/usr/bin/onagents\n", spec_text)


if __name__ == "__main__":
    unittest.main(verbosity=2)
