#!/usr/bin/env python3
"""Unit tests for tool/check_apple_sdk.py (90725 SDK guard)."""
import plistlib
import tempfile
import unittest
from pathlib import Path

from check_apple_sdk import check_archive, check_ipa, validate_versions, xcode_build_number_from_dtxcode
from select_apple_xcode import discover


class AppleSdkGuardTests(unittest.TestCase):
    def test_accepts_xcode_27_and_newer(self):
        validate_versions("27.1", "27.1")
        validate_versions("27.2", "27.2")
        validate_versions("28.0", "28.0")

    def test_rejects_xcode_26_and_ios_26_sdk(self):
        for xcode, sdk in (("26.5", "26.5"), ("27.0", "26.5"), ("26.4.1", "27.0")):
            with self.subTest(xcode=xcode, sdk=sdk), self.assertRaises(ValueError):
                validate_versions(xcode, sdk)

    def _make_archive(self, dtsdk="iphoneos27.2", dtxcode="2720"):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name) / "Runner.xcarchive"
        app = root / "Products/Applications/Runner.app"
        app.mkdir(parents=True)
        with (app / "Info.plist").open("wb") as f:
            plistlib.dump(
                {"DTSDKName": dtsdk, "DTXcode": dtxcode, "DTPlatformName": "iphoneos"},
                f,
            )
        return root

    def test_archive_guard_rejects_26_5_sdk(self):
        root = self._make_archive(dtsdk="iphoneos26.5", dtxcode="2650")
        with self.assertRaises(ValueError):
            check_archive(root)

    def test_archive_guard_accepts_27_sdk(self):
        root = self._make_archive(dtsdk="iphoneos27.2", dtxcode="2720")
        check_archive(root)
        root2 = self._make_archive(dtsdk="iphoneos27.0", dtxcode="2701")
        check_archive(root2)

    def test_archive_guard_rejects_simulator_sdk(self):
        root = self._make_archive(dtsdk="iphonesimulator27.2", dtxcode="2720")
        with self.assertRaises(ValueError):
            check_archive(root)

    def test_dtxcode_parse(self):
        self.assertEqual(xcode_build_number_from_dtxcode("2700"), 2700)
        self.assertEqual(xcode_build_number_from_dtxcode("2720"), 2720)
        self.assertEqual(xcode_build_number_from_dtxcode("27"), 2700)
        with self.assertRaises(ValueError):
            xcode_build_number_from_dtxcode("abc")

    def test_discover_skips_rc_and_beta_and_picks_newest_stable(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name, ver in [
                ("Xcode_27.3_Release_Candidate.app", "27.3"),
                ("Xcode_27.4-beta.app", "27.4"),
                ("Xcode_27.1.app", "27.1"),
                ("Xcode_27.2.app", "27.2"),
                ("Xcode_26.5.app", "26.5"),
            ]:
                d = root / name / "Contents"
                d.mkdir(parents=True)
                with (d / "version.plist").open("wb") as f:
                    plistlib.dump({"CFBundleShortVersionString": ver}, f)
            app, version = discover([root])
            self.assertEqual(app.name, "Xcode_27.2.app")
            self.assertEqual(version, "27.2")
        with tempfile.TemporaryDirectory() as empty:
            self.assertIsNone(discover([Path(empty)]))

    def test_ipa_guard(self):
        import io
        import zipfile
        for sdk, xcode, ok in (("iphoneos26.5", "2650", False), ("iphoneos27.2", "2720", True)):
            with self.subTest(sdk=sdk):
                with tempfile.TemporaryDirectory() as tmp:
                    ipa = Path(tmp) / "app.ipa"
                    buf = io.BytesIO()
                    plistlib.dump(
                        {"DTSDKName": sdk, "DTXcode": xcode, "DTPlatformName": "iphoneos"},
                        buf,
                    )
                    with zipfile.ZipFile(ipa, "w") as zf:
                        zf.writestr("Payload/Runner.app/Info.plist", buf.getvalue())
                    if ok:
                        check_ipa(ipa)
                    else:
                        with self.assertRaises(ValueError):
                            check_ipa(ipa)


if __name__ == "__main__":
    unittest.main()
