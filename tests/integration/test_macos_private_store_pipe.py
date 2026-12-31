"""Exercise the real Dart privateStore transport against a disposable pipe peer.

From tests/integration on macOS, with the repository's Dart SDK on PATH, run

    python3 -B -m unittest -v test_macos_private_store_pipe.py

Alternatively set DART_VM to the SDK's bin/dartvm. Only the stock Dart VM and
the production private_store.dart source are copied. There is no app bundle,
real Host, login, credential store, code signing or Keychain operation here.
This measures IPC framing and client error handling only. The matching Rust
dispatch test uses an in-memory Vault in desktop/credentials.rs.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


# privateStore launches a sibling of Platform.resolvedExecutable. Use a
# private VM copy so this test never installs anything beside the SDK.
CLIENT = """
import 'private_store.dart';

Future<void> main() async {
  for (final op in ['read_provider', 'read_session']) {
    if (await privateStore(op) != null) throw StateError('expected absent record');
  }
  for (final op in ['read_provider', 'read_session']) {
    try {
      await privateStore(op);
      throw StateError('expected an unavailable store');
    } on PrivateStoreUnavailable catch (e) {
      if (e.toString().contains('FIXTURE_PRIVATE')) throw StateError('raw error');
    }
  }
}
"""

# The peer only accepts the two null reads. Record operation names after
# validating input, never the request body. No real service is involved.
PEER = r'''#!/usr/bin/python3 -I
import json
import os
from pathlib import Path
import stat
import sys

root = Path(__file__).resolve().parent
if Path.cwd() != root or sys.argv[1:] != ["--private-store"]:
    sys.exit(10)
if not all(stat.S_ISFIFO(os.fstat(fd).st_mode) for fd in (0, 1)):
    sys.exit(11)
log = root / "calls"
n = len(log.read_text().splitlines()) if log.exists() else 0
if n >= 4:
    sys.exit(12)
op = ("read_provider", "read_session")[n % 2]
if sys.stdin.buffer.read(128) != json.dumps({op: None}, separators=(",", ":")).encode():
    sys.exit(13)
with log.open("a") as f:
    f.write(op + "\n")
if n == 2:
    print("FIXTURE_PRIVATE", file=sys.stderr)
    print('{"error":"FIXTURE_PRIVATE"}')
    sys.exit(14)
print("FIXTURE_PRIVATE" if n == 3 else "null", end="")
'''


@unittest.skipUnless(sys.platform == "darwin", "macOS local pipe fixture")
class PrivateStorePipe(unittest.TestCase):
    def test_two_absent_reads_and_closed_failure_paths(self):
        vm = os.environ.get("DART_VM") or shutil.which("dartvm")
        dart = shutil.which("dart")
        if not vm and dart:
            # Flutter exposes a bin/dart launcher, whereas a standalone SDK
            # keeps dartvm beside the real Dart executable.
            binary = Path(dart).resolve()
            candidates = (binary.with_name("dartvm"),
                          binary.parent / "cache/dart-sdk/bin/dartvm")
            vm = next((item for item in candidates if item.is_file()), None)
        if not vm or Path(vm).name != "dartvm" or not Path(vm).is_file():
            self.skipTest("SDK bin/dartvm required")
        root = Path(__file__).resolve().parents[2]
        source = root / "packages/platform/lib/src/private_store.dart"
        with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="oa-pipe-") as raw:
            work = Path(raw)
            runtime = work / "dartvm"
            shutil.copyfile(vm, runtime)
            runtime.chmod(0o700)
            shutil.copyfile(source, work / "private_store.dart")
            (work / "client.dart").write_text(CLIENT)
            peer = work / "onagents-host"
            peer.write_text(PEER)
            peer.chmod(0o700)
            env = {
                "HOME": raw, "TMPDIR": raw, "XDG_DATA_HOME": raw,
                "PATH": "/usr/bin:/bin", "DART_SUPPRESS_ANALYTICS": "true",
            }
            result = subprocess.run(
                [runtime, "client.dart"], cwd=work, env=env,
                stdin=subprocess.DEVNULL, capture_output=True, timeout=75,
            )
            self.assertEqual(result.returncode, 0, "isolated Dart pipe probe failed")
            self.assertEqual(result.stdout, b"")
            self.assertEqual(result.stderr, b"")
            self.assertEqual((work / "calls").read_text().splitlines(),
                             ["read_provider", "read_session"] * 2)


if __name__ == "__main__":
    unittest.main()
