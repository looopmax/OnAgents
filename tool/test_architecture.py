"""Negative fixtures for architectural boundaries. No checkout is modified."""

import json
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

import check_architecture as rules


class Boundaries(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = rules.ROOT
        self.root = Path(tmp.name)
        self.enterContext(patch.object(rules, "ROOT", self.root))

    def test_workspace_member_must_have_a_dependency_policy(self):
        manifest = self.root / "crates/unclassified/Cargo.toml"
        data = {"packages": [{"name": "extra", "manifest_path": str(manifest)}]}
        with patch.object(rules, "cargo", return_value=json.dumps(data)):
            with self.assertRaisesRegex(SystemExit, "unclassified Rust components"):
                rules.rust(None)

    def test_new_package_cannot_be_omitted(self):
        package = self.root / "packages/unclassified"
        package.mkdir(parents=True)
        (package / "pubspec.yaml").touch()
        with self.assertRaisesRegex(SystemExit, "unclassified Dart components"):
            rules.dart()

    def test_chat_must_not_call_a_native_channel(self):
        chat = self.root / "packages/chat"
        (chat / "lib").mkdir(parents=True)
        (chat / ".dart_tool").mkdir()
        graph = {"roots": ["onagents_chat"], "packages": [{"name": "onagents_chat"}]}
        (chat / ".dart_tool/package_graph.json").write_text(json.dumps(graph))
        (chat / "lib/card.dart").write_text(
            "const direct = MethodChannel('dev.looopmax.onagents/harness.v1');")
        with patch.object(rules, "DART", {"packages/chat": set()}):
            with self.assertRaisesRegex(SystemExit, "construct native channels"):
                rules.dart()

    def android_sources(self):
        path = Path("apps/client/android/app/src/main")
        main = self.root / path
        main.mkdir(parents=True)
        shutil.copy(self.repo / path / "AndroidManifest.xml", main)
        shutil.copytree(self.repo / path / "kotlin", main / "kotlin")
        return main

    def test_reject_multiple_tasks(self):
        manifest = self.android_sources() / "AndroidManifest.xml"
        manifest.write_text(manifest.read_text().replace('"singleTask"', '"standard"'))
        with self.assertRaisesRegex(SystemExit, "reuse the existing client"):
            rules.android()

    def test_client_cannot_create_the_service_endpoint_directly(self):
        main = self.android_sources()
        caller = next(main.rglob("MainActivity.kt"))
        caller.write_text("fun bypass(context: Context) = HarnessEndpoint(context)")
        with self.assertRaisesRegex(SystemExit, "service-side HarnessEndpoint"):
            rules.android()


if __name__ == "__main__":
    unittest.main()
