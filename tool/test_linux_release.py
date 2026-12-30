"""Failure tests for signed Linux updates. Use disposable identities and roots."""

from io import BytesIO
import os
from pathlib import Path
import socket
import tarfile
import tempfile
import unittest
from unittest.mock import patch

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

import linux_package as package
import release_linux as release


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.root = self.base / "installation"
        self.app = self.root / "current"
        self.private = Ed25519PrivateKey.generate()
        self.public = self.private.public_key()
        self.enterContext(patch.dict(os.environ, HOME=str(self.base)))
        # The production lock name could belong to a user working in another window.
        self.enterContext(patch.object(release, "APP", f"oa-test-{self.base.name}"))
        self.enterContext(patch("platform.machine", return_value="x86_64"))
        self.health = self.enterContext(patch.object(release, "health"))

    def bundle(self, build=1, *, extra=None, omit=None, **fields):
        identity = dict(application=package.APP, target=package.TARGET, build=build,
                        version="0.6.0", login=True, workspace=8)
        identity.update(fields)
        path = self.base / f"app-{build}.tar.gz"
        with tarfile.open(path, "w:gz") as out:
            for name in sorted(package.REQUIRED - {omit}):
                data = package.canonical(identity) if name == package.RECEIPT else str(build).encode()
                info = tarfile.TarInfo(name)
                info.size = len(data)
                info.mode = 0o755 if name in package.BINARIES else 0o644
                out.addfile(info, BytesIO(data))
            if extra is not None:
                out.addfile(extra, BytesIO(b"x" * extra.size))
        return path

    def signed(self, build=1):
        path = self.bundle(build)
        manifest = path.with_suffix(".json")
        manifest.write_bytes(package.sign(path, self.private, "preview", 1))
        return path, manifest

    def install(self, *files):
        return release.activate(self.root, self.public, "preview", *files)

    def assert_active(self, expected):
        self.assertEqual(str(expected), (self.app / "onagents-host").read_text())
        self.assertEqual(str(expected), (self.app / "onagents").read_text())

    def test_tamper_pinning_and_channel(self):
        archive, manifest = self.signed()
        raw = manifest.read_bytes()
        with self.assertRaisesRegex(ValueError, "untrusted"):
            package.validate(raw, Ed25519PrivateKey.generate().public_key(), "preview")
        with self.assertRaisesRegex(ValueError, "channel"):
            package.validate(raw, self.public, "stable")
        with self.assertRaisesRegex(ValueError, "signature"):
            package.validate(raw.replace(b'"build":1', b'"build":2'), self.public, "preview")
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            package.validate(raw.replace(b'"build":1', b'"build":1,"build":1'), self.public, "preview")
        for corrupt in (archive.read_bytes()[:-1], b"x" * archive.stat().st_size):
            archive.write_bytes(corrupt)
            with self.assertRaises(ValueError):
                self.install(archive, manifest)
        self.health.assert_not_called()
        self.assertFalse(self.app.is_symlink())
        self.assertEqual([], list((self.root / "slots").iterdir()))

    def test_expired_and_not_yet_valid(self):
        with patch("time.time", return_value=1000):
            one = self.signed()
            self.install(*one)
        with patch("time.time", return_value=600), self.assertRaisesRegex(ValueError, "future"):
            package.validate(one[1].read_bytes(), self.public, "preview")
        with patch("time.time", return_value=1000 + 86400):
            with self.assertRaisesRegex(ValueError, "Expired"):
                package.validate(one[1].read_bytes(), self.public, "preview")
            self.install(*self.signed(2))  # current expiry cannot block a security update
            with self.assertRaisesRegex(ValueError, "Expired"):
                self.install()
            self.assert_active(2)

    def test_v5_to_v7_are_valid_history_but_cannot_replace_a_v8_release(self):
        history = []
        for version in (5, 6, 7):
            with patch.object(package, "CURRENT_WORKSPACE", version):
                archive = self.bundle(15 + version, workspace=version)
                manifest = archive.with_suffix(".json")
                manifest.write_bytes(package.sign(archive, self.private, "preview", 1))
                self.install(archive, manifest)
                history.append((archive, manifest))
        self.install(*self.signed(26))
        for previous in history:
            with self.assertRaisesRegex(ValueError, "workspace schema"):
                self.install(*previous)
            self.assert_active(26)

    def test_reject_wrong_receipt(self):
        for kwargs in (
            dict(build=True), dict(build=0), dict(login=False), dict(application="unrelated"),
            dict(target="linux-arm64"), dict(workspace=5), dict(workspace=6), dict(workspace=7), dict(workspace=9), dict(version="0.1"),
            dict(extra_field=1), dict(omit="OnAgents/onagents-host"),
        ):
            with self.subTest(parameters=kwargs), self.assertRaises(ValueError):
                package.sign(self.bundle(**kwargs), self.private, "preview", 1)

    def test_foreign_cpu_rejected_before_modifying_installation(self):
        with patch("platform.machine", return_value="aarch64"), self.assertRaisesRegex(ValueError, "x86-64"):
            self.install(*self.signed())
        self.assertFalse(self.root.exists())
        self.health.assert_not_called()

    def test_reject_unsafe_archive(self):
        for name, kind in (
            ("../outside", tarfile.REGTYPE), ("/etc/x", tarfile.REGTYPE),
            ("OnAgents/../outside", tarfile.REGTYPE), ("OnAgents/./copy", tarfile.REGTYPE),
            ("OnAgents/onagents", tarfile.REGTYPE), ("OnAgents/link", tarfile.SYMTYPE),
            ("OnAgents/hardlink", tarfile.LNKTYPE), ("OnAgents/pipe", tarfile.FIFOTYPE),
        ):
            item = tarfile.TarInfo(name)
            item.type = kind
            item.linkname = "../../outside"
            with self.subTest(name=name), self.assertRaises(ValueError):
                package.sign(self.bundle(extra=item), self.private, "preview", 1)
        with patch.object(package, "MAX_EXPANDED", 2), self.assertRaisesRegex(ValueError, "large"):
            package.sign(self.bundle(), self.private, "preview", 1)
        self.assertFalse((self.base / "outside").exists())

    def test_rollback_reverifies_archive_and_keeps_floor(self):
        one = self.signed(1)
        two = self.signed(2)
        self.install(*one)
        old = self.app.resolve()
        self.install(*two)
        (old / "onagents").write_text("bad cache")
        self.assert_active(2)
        self.install()
        self.assert_active(1)
        for replay in (one, two, ()):
            with self.assertRaises(ValueError):
                self.install(*replay)
            self.assert_active(1)
        self.install(*self.signed(3))
        self.assert_active(3)

    def test_rollback_rejects_cached_archive_tampering(self):
        self.install(*self.signed(1))
        slot = self.app.resolve().parent
        self.install(*self.signed(2))
        (slot / "package.tar.gz").write_bytes(b"damaged")
        with self.assertRaises(ValueError):
            self.install()
        self.assert_active(2)

    def test_heartbeat_failure_and_interrupted_switch_preserve_current(self):
        self.install(*self.signed(1))
        two = self.signed(2)
        original = self.app.readlink()
        self.health.side_effect = ValueError("no snapshot")
        with self.assertRaisesRegex(ValueError, "snapshot"):
            self.install(*two)
        self.health.side_effect = None
        with patch("os.replace", side_effect=OSError("no space")), self.assertRaises(OSError):
            self.install(*two)
        self.assertEqual(self.app.readlink(), original)
        self.assert_active(1)
        self.assertEqual(len(list((self.root / "slots").iterdir())), 1)
        self.install(*two)
        self.assert_active(2)

    def test_busy_client_and_host_are_never_stopped(self):
        one = self.signed()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as primary:
            primary.bind(f"\0{release.APP}.client.{os.geteuid()}")
            with self.assertRaisesRegex(ValueError, "window"):
                self.install(*one)
        with (self.base / ".local/share/onagents/host.lock").open("w") as host:
            release.fcntl.flock(host, release.fcntl.LOCK_EX)
            with self.assertRaisesRegex(ValueError, "Harness"):
                self.install(*one)
        self.assertFalse(self.app.exists())
        self.install(*one)
        self.assert_active(1)

    def test_lost_pointer_must_not_reset_the_local_floor(self):
        self.install(*self.signed(2))
        slot = self.app.resolve()
        self.app.unlink()
        with self.assertRaisesRegex(ValueError, "Missing active"):
            self.install(*self.signed(1))
        self.assertFalse(self.app.is_symlink())
        self.assertTrue(slot.exists())

    def test_interruption_after_successful_rename_keeps_new_slot(self):
        self.install(*self.signed(1))
        replace = os.replace

        def switch_then_interrupt(source, target):
            replace(source, target)
            raise KeyboardInterrupt

        with patch("os.replace", side_effect=switch_then_interrupt), self.assertRaises(KeyboardInterrupt):
            self.install(*self.signed(2))
        self.assert_active(2)
        self.install()
        self.assert_active(1)

    def test_reject_symlink_or_foreign_installation(self):
        other = self.base / "unmanaged"
        other.mkdir()
        self.root.symlink_to(other)
        with self.assertRaises(ValueError):
            self.install(*self.signed())
        self.root.unlink()
        self.root.mkdir(mode=0o700)
        self.app.symlink_to(other)
        with self.assertRaises(ValueError):
            self.install(*self.signed())
        self.assertEqual(list(other.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
