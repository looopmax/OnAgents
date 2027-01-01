#!/usr/bin/env python3
"""Exercise a real pre-upgrade Host, interrupted migration and offline restore.

Run from tests/integration after flutter pub get. Only the two binary paths
are inputs. Every identity, account, workspace and API lives in this fixture.
"""
from __future__ import annotations

import argparse
from contextlib import closing, contextmanager
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile
import time

from account_fixture import AccountFixture
from inference_fixture import InferenceFixture


def require(condition, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def directory(home: Path) -> Path:
    return home / ".local" / "share" / "onagents"


def env_for(home: Path) -> dict:
    env = {key: value for key, value in os.environ.items()
           if key in ("PATH", "LD_LIBRARY_PATH", "LANG", "PUB_CACHE", "RUST_BACKTRACE", "TMPDIR",
                      "OA_IROH_TEST_DIR")}
    env.update(HOME=str(home), XDG_DATA_HOME=str(home / ".local" / "share"),
               NO_PROXY="127.0.0.1,localhost", no_proxy="127.0.0.1,localhost")
    return env


def db_version(file: Path, immutable=False) -> int:
    uri = file.as_uri() + "?mode=ro" + ("&immutable=1" if immutable else "")
    with closing(sqlite3.connect(uri, uri=True, timeout=1)) as db:
        require(db.execute("PRAGMA quick_check").fetchall() == [("ok",)], "integrity check failed")
        return db.execute("PRAGMA user_version").fetchone()[0]


@contextmanager
def launch(binary: Path, home: Path):
    socket = directory(home) / "host.sock"
    require(not socket.exists(), "stale fixture socket")
    with subprocess.Popen([binary], env=env_for(home), stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
        try:
            yield proc
        finally:
            if proc.poll() is None:
                proc.kill()  # Leave committed WAL pages, including after seeding.
            proc.wait(timeout=15)
            for name in ("host.sock", "sync.sock"):
                (socket.parent / name).unlink(missing_ok=True)


def snapshot(binary: Path, home: Path, user: str, seed=False) -> dict:
    socket = directory(home) / "host.sock"
    with launch(binary, home) as proc:
        deadline = time.monotonic() + 25
        while not socket.is_socket():
            require(proc.poll() is None and time.monotonic() < deadline, "Host startup failed")
            time.sleep(.04)
        client = subprocess.run(["dart", "--packages=.dart_tool/package_config.json", "upgrade_workbench.dart",
                                 str(socket), user, "seed" if seed else "read"],
                                cwd=Path(__file__).resolve().parent, capture_output=True,
                                text=True, timeout=180, env=env_for(home))
        if client.returncode:
            raise RuntimeError("IPC driver failed: " + client.stderr[:900])
        return json.loads(client.stdout.split("SNAPSHOT ")[-1])


def compare(reference: dict, actual: dict, *, upgraded=False) -> None:
    if upgraded:
        require(actual["device_only"] and not actual["enabled"], "legacy consent survived")
        require(actual["consent"] and actual["consent"] != reference["consent"],
                "new consent was not bound to this installation")
        # Only these three values are expected to change across v8.
        reference = {**reference, "consent": actual["consent"], "enabled": False, "device_only": True}
    different = [name for name in reference if reference[name] != actual.get(name)]
    require(not different, "changed fields: " + ", ".join(different))


def interrupt(binary: Path, home: Path, version: int) -> Path:
    root = directory(home)
    path = root / "workspace.sqlite3"
    # No application writer is running. Hold an empty SQLite write transaction
    # so the new Host can back up committed WAL state, but cannot alter it.
    with closing(sqlite3.connect(path.as_uri() + "?mode=rw", uri=True)) as blocker:
        blocker.execute("begin immediate")
        with launch(binary, home) as child:
            deadline = time.monotonic() + 12
            while child.poll() is None and time.monotonic() < deadline:
                candidates = list(root.glob(f"workspace.v{version}-*.sqlite3"))
                if len(candidates) == 1 and candidates[0].stat().st_size:
                    try:
                        if db_version(candidates[0], immutable=True) == version:
                            break
                    except (sqlite3.Error, RuntimeError):
                        pass  # The VACUUM may still be writing.
                time.sleep(.01)
            else:
                raise RuntimeError("failed to pause at migration boundary")
            require(not (root / "host.sock").exists(), "advertised before migration")
            child.kill()
            child.wait(timeout=10)
        blocker.rollback()
    require(db_version(path) == version, "schema changed before commit")
    backup = candidates[0]
    require(db_version(backup, immutable=True) == version, "backup is not self-contained")
    require(backup.stat().st_mode & 0o077 == 0, "backup is readable by other users")
    return backup


def run(previous: Path, current: Path):
    with tempfile.TemporaryDirectory(prefix="oa-upgrade-") as tmp, AccountFixture() as account, InferenceFixture() as model:
        root = Path(tmp)
        original = root / "before"
        config = account.sign_in(original, "shared")
        model.configure(original, "device")
        user = json.loads(config.read_text())["user_id"]
        baseline = snapshot(previous, original, user, seed=True)
        count = model.count("device")
        require(count >= 5, "insufficient fixture work")
        # Never copy a running workspace. A cold snapshot includes all WAL
        # files, device keys and the separate conversation and trust stores.
        current_home = root / "upgrade"
        shutil.copytree(original, current_home)
        db = directory(current_home) / "workspace.sqlite3"
        version = db_version(db)
        require(version in (5, 6, 7), "pass the +20, +21 or +25 pre-upgrade Host")
        require((version >= 6) == baseline["enabled"] and not baseline["device_only"], "missing source consent")
        print(f"PASS  v{version} workspace after SIGKILL, agent visibility, task, draft and two editions", flush=True)
        backup = interrupt(current, current_home, version)
        print("PASS  interrupted after consistent backup, source schema untouched", flush=True)
        upgraded = snapshot(current, current_home, user)
        compare(baseline, upgraded, upgraded=True)
        require(db_version(db) == 8, "new schema missing")
        require(len(list(db.parent.glob(f"workspace.v{version}-*.sqlite3"))) == 2,
                "retry replaced a backup")
        with launch(previous, current_home) as older:
            require(older.wait(timeout=20) != 0, "incompatible Host opened upgraded data")
        compare(upgraded, snapshot(current, current_home, user))
        print("PASS  migration, refusal of incompatible rollback, and second crash recovery", flush=True)

        restored = root / "restore"
        shutil.copytree(original, restored)
        restored_db = directory(restored) / "workspace.sqlite3"
        for suffix in ("-wal", "-shm", "-journal"):
            Path(str(restored_db) + suffix).unlink(missing_ok=True)
        shutil.copy2(backup, restored_db)
        compare(baseline, snapshot(previous, restored, user))
        compare(baseline, snapshot(current, restored, user), upgraded=True)
        require(model.count("device") == count, "restart replayed a model call")
        print(f"PASS  cold restore on v{version}, re-upgrade, legacy sharing cleared, device and content retained, no duplicate inference", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="path to a +20 or +21 Linux onagents-host")
    parser.add_argument("current", type=Path, help="path to the v7 Linux onagents-host")
    options = parser.parse_args()
    run(options.previous.resolve(strict=True), options.current.resolve(strict=True))
