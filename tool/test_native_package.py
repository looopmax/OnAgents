"""Candidate metadata and platform separation without signing credentials."""

from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import package_native as native


class Candidates(unittest.TestCase):
    def setUp(self):
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.sha = "a" * 40
        self.enterContext(patch.object(native, "source", return_value=self.sha))
        self.enterContext(patch.object(native, "version", return_value=("1.2.0", "42")))
        self.enterContext(redirect_stdout(io.StringIO()))

    def run_job(self, os_name, target, expected):
        with patch.object(native.platform, "system", return_value=os_name):
            self.assertEqual(native.package(target, self.folder), expected)
        return json.loads((self.folder / target / "report.json").read_text())

    def test_wrong_runner_never_claims_an_old_package(self):
        target = self.folder / "windows"
        target.mkdir()
        (target / "old.zip").write_bytes(b"old")
        with patch.object(native, "build_app") as called:
            data = self.run_job("Darwin", "windows", 2)
            called.assert_not_called()
        self.assertIsNone(data["artifact"])
        self.assertEqual(data["status"], "unavailable")
        self.assertEqual(data["commit"], self.sha)

    def test_failed_command_does_not_copy_private_error_or_leave_partial_output(self):
        with patch.object(native, "build_app", side_effect=OSError("/private/path?token=private")):
            data = self.run_job("Darwin", "macos", 1)
        self.assertEqual((data["stage"], data["artifact"]), ("compile", None))
        self.assertNotIn("private", str(data))
        self.assertEqual([f.name for f in (self.folder / "macos").iterdir()], ["report.json"])

    def test_rejects_stale_apple_version_wrong_platform_and_test_bundle(self):
        app = self.folder / "Runner.app"
        app.mkdir()
        info = dict(CFBundleIdentifier=native.BUNDLE_ID, CFBundleVersion="42",
                    CFBundleShortVersionString="1.2.0", CFBundleExecutable="Runner",
                    DTPlatformName="iphonesimulator")
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        for target, build, reason in [("ios-simulator", "41", "version"), ("ios", "42", "sdk")]:
            with self.assertRaisesRegex(native.BuildError, reason):
                native.apple_identity(app, target, "1.2.0", build)
        (app / "RunnerTests.xctest").mkdir()
        with self.assertRaisesRegex(native.BuildError, "entry"):
            native.apple_identity(app, "ios-simulator", "1.2.0", "42")

    def mock_windows(self):
        app = self.folder / "Release"
        (app / "data/flutter_assets").mkdir(parents=True)
        (app / "flutter_windows.dll").write_bytes(b"plugin")
        for entry in ("onagents.exe", "onagents-host.exe"):
            (app / entry).write_bytes(b"MZ" + bytes(58) + b"\x40\0\0\0PE\0\0\x64\x86")
        self.enterContext(patch.object(native, "build_app", return_value=app))
        return app

    def test_windows_archive_records_version_arch_commit_and_digest(self):
        self.mock_windows()
        data = self.run_job("Windows", "windows", 0)
        self.assertEqual((data["version"], data["build"], data["commit"]), ("1.2.0", 42, self.sha))
        self.assertEqual(data["architectures"], ["x86_64"])
        self.assertEqual(data["signing"], "unsigned")
        artifact = data["artifact"]
        archive = self.folder / "windows" / artifact["name"]
        self.assertEqual(native.sha256(archive), artifact["sha256"])
        with zipfile.ZipFile(archive) as bundle:
            self.assertIn("OnAgents/onagents-host.exe", bundle.namelist())
            self.assertIn("OnAgents/flutter_windows.dll", bundle.namelist())

    def test_mismatched_windows_harness_is_not_packaged(self):
        exe = self.mock_windows() / "onagents-host.exe"
        exe.write_bytes(exe.read_bytes()[:-2] + b"\x64\xaa")
        data = self.run_job("Windows", "windows", 1)
        self.assertEqual(data["reason"], "harness-architecture-mismatch")
        self.assertIsNone(data["artifact"])

    def test_changed_checkout_discards_the_result(self):
        self.mock_windows()
        with patch.object(native, "source", side_effect=[self.sha, "f" * 40]):
            data = self.run_job("Windows", "windows", 1)
        self.assertEqual(data["reason"], "source-changed")
        self.assertFalse(list((self.folder / "windows").glob("*.zip")))


if __name__ == "__main__":
    unittest.main()
