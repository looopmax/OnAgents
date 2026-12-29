"""Check the isolated project and HAP safeguards without an OHOS SDK."""

import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from build_ohos import APP, prepare, verify, version


class OhosBuildTest(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.stage = Path(folder.name)
        self.hap = self.stage / "app.hap"

    def test_deveco_profile_is_isolated(self):
        lock = (APP / "pubspec.lock").read_bytes()
        app = prepare(self.stage, True)
        self.assertEqual(lock, (APP / "pubspec.lock").read_bytes())
        self.assertIn('version: "0.7.10"', (app / "pubspec.lock").read_text())
        original = json.loads((APP / "ohos/build-profile.json5").read_text())
        self.assertEqual("OpenHarmony", original["app"]["products"][0]["runtimeOS"])
        config = json.loads((app / "ohos/build-profile.json5").read_text())
        self.assertEqual([], config["app"]["signingConfigs"])
        profile = config["app"]["products"][0]
        self.assertNotIn("compileSdkVersion", profile)
        self.assertEqual("HarmonyOS", profile["runtimeOS"])
        self.assertEqual("5.0.5(17)", profile["compatibleSdkVersion"])
        entry = json.loads((app / "ohos/entry/build-profile.json5").read_text())
        self.assertEqual("HarmonyOS", entry["targets"][0]["runtimeOS"])
        module = json.loads((app / "ohos/entry/src/main/module.json5").read_text())
        self.assertEqual(["phone", "tablet"], module["module"]["deviceTypes"])
        self.assertFalse((app / "ohos/local.properties").exists())
        self.assertFalse((app / "ohos/entry/libs").exists())

    def package(self, *, debug=False, key=False, extra=False, arm=True, singleton=True):
        meta = json.loads((APP / "ohos/AppScope/app.json5").read_text())
        self.assertEqual(version(), (meta["app"]["versionName"], meta["app"]["versionCode"]))
        meta["app"].update(debug=debug, compileSdkType="OpenHarmony", buildMode="release",
                           minAPIVersion=17, targetAPIVersion=26)
        meta.update(json.loads((APP / "ohos/entry/src/main/module.json5").read_text()))
        if extra:
            meta["module"]["requestPermissions"].append({"name": "ohos.permission.MICROPHONE"})
        if not singleton:
            meta["module"]["abilities"][0]["launchType"] = "standard"
        with zipfile.ZipFile(self.hap, "w") as out:
            out.writestr("module.json", json.dumps(meta))
            out.writestr("ets/modules.abc", "test")
            out.writestr("resources/rawfile/flutter_assets/AssetManifest.bin", "test")
            for lib in ("libapp", "libflutter", "libonagents_harness"):
                header = b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00\xb7\x00"
                if lib == "libonagents_harness" and not arm:
                    header = header[:18] + b"\x3e\x00"
                out.writestr(f"libs/arm64-v8a/{lib}.so", header)
            if key:
                out.writestr("resources/rawfile/temp.p12", "invalid")

    def test_identity_permissions_and_architecture(self):
        self.package()
        verify(self.hap, False)
        with self.assertRaises(ValueError):
            verify(self.hap, True)
        for option in (dict(arm=False), dict(debug=True), dict(singleton=False),
                       dict(key=True), dict(extra=True)):
            with self.subTest(**option), self.assertRaises(ValueError):
                self.package(**option)
                verify(self.hap, False)


if __name__ == "__main__":
    unittest.main()
