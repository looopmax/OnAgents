"""Exercise packaging decisions on Unix without an Apple signing identity.

The compiler, lipo and codesign are test doubles. The actual build script,
argument validation, bundle layout and entitlement files are used as-is.
"""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNER = Path("apps/client/macos/Runner")
DRIVER = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
tool = Path(sys.argv[0]).name
args = sys.argv[1:]
root = Path(os.environ["HOME"])
with (root / "build.jsonl").open("a") as log:
    print(json.dumps([tool] + args), file=log)
if tool == "flutter" and args[0] == "build":
    mode = "Release" if "--release" in args else "Debug"
    assert "--" + mode.lower() in args and "--no-pub" in args
    bundle = Path("build/macos/Build/Products") / mode / "OnAgents.app/Contents"
    (bundle / "MacOS").mkdir(parents=True)
    (bundle / "MacOS/OnAgents").touch()
    (bundle / "Frameworks/App.framework").mkdir(parents=True)
elif tool == "cargo" and args[0] == "metadata":
    print(json.dumps({"target_directory": str(root / "rust out")}))
elif tool == "cargo":
    arch = args[args.index("--target") + 1]
    out = root / "rust out" / arch / ("release" if "--release" in args else "debug")
    out.mkdir(parents=True, exist_ok=True)
    (out / "onagents-host").write_text(arch)
    (out / "onagents-updater").write_text(arch)
elif tool == "lipo":
    if "-archs" in args:
        assert Path(args[-1]).is_file()
        print(os.environ["SLICES"])
    elif "-create" in args:
        pos = args.index("-output")
        Path(args[pos+1]).write_text(" ".join(Path(p).read_text() for p in args[1:pos]))
    else:
        assert args[1] == "-verify_arch"
        assert args[2:] == os.environ["SLICES"].split()
        for arch in args[2:]:
            assert arch.replace("arm64", "aarch64") + "-apple-darwin" in Path(args[0]).read_text()
elif tool == "codesign":
    assert Path(args[-1]).exists()
    if "--entitlements" in args:
        assert Path(args[args.index("--entitlements") + 1]).is_file()
'''


class MacBundle(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="oa mac ")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / RUNNER).mkdir(parents=True)
        (self.root / "tool").mkdir()
        for name in ("build_macos.sh", "client_config.py", "supabase_login.py"):
            shutil.copyfile(ROOT / "tool" / name, self.root / "tool" / name)
        for file in (ROOT / RUNNER).glob("*.entitlements"):
            shutil.copyfile(file, self.root / RUNNER / file.name)
        for tool in ("flutter", "cargo", "lipo", "codesign"):
            path = self.root / tool
            path.write_text(DRIVER)
            path.chmod(0o700)

    def build(self, *args, slices="arm64", fail=False, **extra):
        env = dict(PATH=f"{self.root}:{os.environ['PATH']}", HOME=str(self.root), SLICES=slices)
        result = subprocess.run(
            ["bash", "tool/build_macos.sh", *args], cwd=self.root,
            env={**env, **extra}, capture_output=True, text=True, timeout=25)
        self.assertEqual(result.returncode == 0, not fail, result.stderr)
        path = self.root / "build.jsonl"
        return [json.loads(row) for row in path.read_text().splitlines()] if path.exists() else []

    def test_debug_uses_host_slice_and_debug_profile(self):
        log = self.build()
        steps = [row for row in log if row[:2] == ["codesign", "--force"]]
        self.assertEqual(len(steps), 3)
        self.assertTrue(steps[0][-2].endswith("/Harness.entitlements"))
        self.assertTrue(steps[0][-1].endswith("/MacOS/onagents-host"))
        self.assertTrue(steps[1][-2].endswith("/Harness.entitlements"))
        self.assertTrue(steps[1][-1].endswith("/MacOS/onagents-updater"))
        self.assertTrue(steps[2][-2].endswith("/DebugProfile.entitlements"))
        self.assertTrue(steps[2][-1].endswith("/OnAgents.app"))
        self.assertIn(["--sign", "-"], [row[2:4] for row in steps])
        self.assertEqual(log[-1][1:-1], ["--verify", "--deep", "--strict"])

    def test_universal_release_signs_inside_out(self):
        config = self.root / "public config.json"
        config.write_text(json.dumps({"supabase_url": "https://example.invalid",
                                      "anon_key": "sb_publishable_test"}))
        log = self.build("--release", slices="x86_64 arm64", ONAGENTS_AUTH_CONFIG=str(config),
                         ONAGENTS_MACOS_SIGN_IDENTITY="Test identity", HOST_FEATURES="inference")
        self.assertIn(f"--dart-define-from-file={config.resolve()}", log[1])
        builds = [row for row in log if row[:2] == ["cargo", "build"]]
        self.assertEqual(len(builds), 4)
        for package in ("onagents-host", "onagents-updater"):
            pkg_builds = [row for row in builds if package in row]
            self.assertEqual(len(pkg_builds), 2)
            targets = [row[row.index("--target") + 1] for row in pkg_builds]
            self.assertEqual(sorted(targets), ["aarch64-apple-darwin", "x86_64-apple-darwin"])
            for build in pkg_builds:
                self.assertIn("--release", build)
                if package == "onagents-host":
                    self.assertIn("inference", build)
        steps = [row for row in log if row[:2] == ["codesign", "--force"]]
        self.assertEqual([Path(row[-1]).name for row in steps],
                         ["App.framework", "onagents-host", "onagents-updater", "OnAgents.app"])
        self.assertTrue(steps[1][-2].endswith("/Harness.entitlements"))
        self.assertTrue(steps[2][-2].endswith("/Harness.entitlements"))
        self.assertTrue(steps[-1][-2].endswith("/Release.entitlements"))
        for step in steps:
            self.assertIn("--timestamp", step)
            self.assertIn("runtime", step)
            self.assertIn("Test identity", step)

    def test_distribution_preconditions_and_unknown_slice(self):
        for args in ((), ("--release",)):
            self.assertFalse(self.build(*args, fail=True, ONAGENTS_MACOS_SIGN_IDENTITY="outside"))
        log = self.build(slices="unsupported", fail=True)
        self.assertFalse(any(row[0] == "codesign" for row in log))

    def test_sandbox_permissions_are_not_widened(self):
        def keys(name):
            values = plistlib.loads((ROOT / RUNNER / (name + ".entitlements")).read_bytes())
            self.assertTrue(all(value is True for value in values.values()))
            return {name.removeprefix("com.apple.security.") for name in values}
        app = {"app-sandbox", "network.client", "network.server", "files.user-selected.read-write"}
        self.assertEqual(keys("Release"), app)
        self.assertEqual(keys("DebugProfile"), app | {"cs.allow-jit"})
        self.assertEqual(keys("Harness"), {"app-sandbox", "inherit"})


if __name__ == "__main__":
    unittest.main()
