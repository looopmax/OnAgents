"""Exercise two prebuilt .app copies with throwaway identities and isolated homes."""
import argparse
from contextlib import contextmanager
import ctypes
import json
import multiprocessing
import os
from pathlib import Path
import plistlib
import secrets
import signal
import sys
import subprocess
import tempfile
import time
from unittest.mock import patch

from macos_package import (OPENSSL, bundle, canonical, metadata, policy, release, require, run,
                           signed)
from macos_release_health import command, environment, held, host, runtime_locks, stop_owned
from release_macos import activate


def window_ids(pid):
    """Inspect only layer-zero window numbers belonging to the exact test process."""
    cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    ptr = ctypes.c_void_p
    cg.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
    cg.CGWindowListCopyWindowInfo.restype = ptr
    cf.CFPropertyListCreateData.argtypes = [ptr, ptr, ctypes.c_long, ctypes.c_ulong, ptr]
    cf.CFPropertyListCreateData.restype = ptr
    cf.CFDataGetBytePtr.argtypes, cf.CFDataGetBytePtr.restype = [ptr], ptr
    cf.CFDataGetLength.argtypes, cf.CFDataGetLength.restype = [ptr], ctypes.c_long
    cf.CFRelease.argtypes = [ptr]
    windows = cg.CGWindowListCopyWindowInfo(0, 0)
    require(windows, "This GUI test requires a logged-in macOS desktop.")
    try:
        data = cf.CFPropertyListCreateData(None, windows, 200, 0, None)
        require(data, "Unable to inspect window ownership.")
        try:
            rows = plistlib.loads(ctypes.string_at(cf.CFDataGetBytePtr(data), cf.CFDataGetLength(data)))
            return [r["kCGWindowNumber"] for r in rows if r["kCGWindowOwnerPID"] == pid and r["kCGWindowLayer"] == 0]
        finally:
            cf.CFRelease(data)
    finally:
        cf.CFRelease(windows)


def preview_window(app):
    # Only this disposable test copy loses its sandbox identity. An outer
    # Seatbelt profile confines writes and disables IP and credential services.
    # No LaunchServices 'open', system login, real container or URL registration.
    with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="oa-window-") as tmp:
        home = Path(tmp)
        probe = home / "Window.app"
        run("/usr/bin/ditto", app, probe)
        path = probe / "Contents/Info.plist"
        info = plistlib.loads(metadata(path))
        info["CFBundleIdentifier"] = "local.onagents.release" + secrets.token_hex(8)
        info.pop("CFBundleURLTypes", None)
        path.write_bytes(plistlib.dumps(info))
        # The UI connects to the already-running standalone test Host. Removing
        # the packaged helper also prevents accidental private-store launches.
        (probe / "Contents/MacOS/onagents-host").unlink()
        run("/usr/bin/codesign", "-fs", "-", probe)
        with host(app, home):
            ui = subprocess.Popen(command(home, probe / "Contents/MacOS/OnAgents"), env=environment(home),
                                  cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                end = time.monotonic() + 15
                while ui.poll() is None and time.monotonic() < end:
                    ids = window_ids(ui.pid)
                    if len(ids) == 1:
                        print(f"PASS build {info['CFBundleVersion']} Flutter window {ids[0]} pid {ui.pid}", flush=True)
                        return
                    time.sleep(.15)
                raise ValueError(f"Isolated Flutter window did not appear (status {ui.poll()}).")
            finally:
                stop_owned(ui)


def keypair(tmp, name):
    key = tmp / (name + ".pem")
    run(OPENSSL, "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", key)
    key.chmod(0o600)
    return key, run(OPENSSL, "pkey", "-in", key, "-pubout")


@contextmanager
def rejected(label, match):
    try:
        yield
    except ValueError as error:
        require(match.lower() in str(error).lower(), f"{label}: unexpected rejection: {error}")
        print("PASS rejected", label, flush=True)
    else:
        raise ValueError(f"Unexpectedly accepted {label}.")


def crash_worker(root, anchor, trust, app, raw, home, ready):
    def pause_before_rename(source, dest):
        ready.send(True)
        os.kill(os.getpid(), signal.SIGSTOP)

    with ready, patch("release_macos.os.replace", pause_before_rename):
        activate(root, anchor.read_bytes(), trust.read_bytes(), "preview", app, raw.read_bytes(), isolated_home=home)


def crash_before_switch(root, anchor, trust, app, raw, home):
    # Exercise a process death after slot fsync and before the atomic rename.
    # Leave the real application and its owner processes outside this test.
    ctx = multiprocessing.get_context("spawn")
    reader, writer = ctx.Pipe(duplex=False)
    proc = ctx.Process(target=crash_worker, args=(root, anchor, trust, app, raw, home, writer))
    with reader, writer:
        proc.start()
        try:
            require(reader.poll(30) and reader.recv(), "Crash-test worker did not reach activation.")
            proc.kill()
            proc.join(timeout=5)
            require(proc.exitcode == -signal.SIGKILL, "Worker did not exit on SIGKILL.")
        finally:
            if proc.is_alive():
                proc.kill()
                proc.join(timeout=5)
            proc.close()


def exercise(old, new, old_schema, new_schema, gui):
    require(old.resolve() != new.resolve(), "Supply two distinct .app packages.")
    old_info, new_info = bundle(old, "preview"), bundle(new, "preview")
    require(old_info["build"] < new_info["build"], "Expected increasing bundle versions.")
    with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="oa-manage-") as tmp:
        area = Path(tmp)
        home, root = area / "home", area / "managed"
        home.mkdir(mode=0o700)
        anchor, pub = keypair(area, "root")
        first, pub1 = keypair(area, "release1")
        second, pub2 = keypair(area, "release2")
        trust = policy(anchor, "preview", 1, [pub1], "", 7)
        rotated = policy(anchor, "preview", 2, [pub2], "", 7)
        old_raw = release(old, "preview", first, pub1, old_schema, 7, "")
        new_raw = release(new, "preview", first, pub1, new_schema, 7, "")
        def action(app=None, raw=None, policy_raw=trust, dest=root):
            return activate(dest, pub, policy_raw, "preview", app, raw, isolated_home=home)
        with patch.dict(os.environ, {"HOME": str(home), "TMPDIR": str(area)}, clear=True):
            require(action(old, old_raw) == old_info, "First install failed.")
            active = root / "current.app"
            initial = os.readlink(active)
            if gui:
                preview_window(active.resolve())
            with rejected("version replay", "replay"):
                action(old, old_raw)
            wrong = json.loads(new_raw)
            wrong["body"]["package"]["build"] += 1
            with rejected("altered release signature", "openssl"):
                action(new, canonical(wrong))
            with rejected("wrong trust anchor", "openssl"):
                activate(root, pub2, trust, "preview", new, new_raw, isolated_home=home)
            with rejected("wrong distribution channel", "channel"):
                activate(root, pub, trust, "stable", new, new_raw)
            with rejected("ad-hoc signature on stable", "codesign"):
                bundle(new, "stable", "TEST123456")
            expired = json.loads(new_raw)["body"]
            expired["expires"] = 1
            with rejected("expired statement", "expired"):
                action(new, signed(expired, first))
            with rejected("wrong workspace schema", "schema"):
                action(new, signed(dict(json.loads(new_raw)["body"], schema=new_schema + 1), first))
            damaged = area / "Damaged.app"
            run("/usr/bin/ditto", new, damaged)
            contents = damaged / "Contents/MacOS/OnAgents"
            with contents.open("ab") as f:
                f.write(b"synthetic damage")
            with rejected("damaged package", "digest"):
                action(damaged, new_raw)
            with rejected("broken Apple code signature", "codesign"):
                bundle(damaged, "preview")
            badlink = damaged / "Contents/Resources/outside"
            badlink.symlink_to("/etc/passwd")
            with rejected("outside bundle link", "escapes"):
                action(damaged, new_raw)
            # Same file lock as the actual Flutter window.
            with held(runtime_locks(home)[0]), rejected("running window", "running"):
                action(new, new_raw)
            # A real isolated Host holds the stable runtime lock.
            with host(old, home), rejected("live Host", "running"):
                action(new, new_raw)
            require(os.readlink(active) == initial, "A refusal changed the active application.")
            public_file, policy_file, new_file = (area / "root.pub", area / "policy.json", area / "new.json")
            for path, data in [(public_file, pub), (policy_file, trust), (new_file, new_raw)]:
                path.write_bytes(data)
            crash_before_switch(root, public_file, policy_file, new, new_file, home)
            require(os.readlink(active) == initial, "Unexpected activation after updater termination.")
            print("PASS SIGKILL before pointer switch retained the old release", flush=True)
            # Install via the actual documented CLI after the interrupted transaction.
            result = run(sys.executable, Path(__file__).with_name("release_macos.py"), "install",
                         "--channel", "preview", "--public-root", public_file, "--policy", policy_file,
                         "--root", root, "--isolated-home", home, "--app", new, "--manifest", new_file)
            require(json.loads(result) == new_info, "CLI upgrade retry failed.")
            print(f"PASS upgrade {old_info['build']} to {new_info['build']}", flush=True)
            if gui:
                preview_window(active.resolve())
            with patch("release_macos.os.replace", side_effect=OSError("simulated interrupted rename")):
                try:
                    action()
                except OSError as err:
                    require("simulated" in str(err), "Unexpected failure during activation.")
                else:
                    raise ValueError("Expected the injected switch failure.")
            require(bundle(active.resolve(), "preview") == new_info, "Switch failure displaced the active version.")
            print("PASS interrupted activation retained the current release", flush=True)
            require(action() == old_info, "Offline rollback failed.")
            print(f"PASS offline rollback to {old_info['build']}", flush=True)
            if gui:
                preview_window(active.resolve())
            with rejected("build replay after rollback", "replay"):
                action(new, new_raw)
            with rejected("second rollback", "previous"):
                action()
            rotated_root = area / "rotated"
            action(old, old_raw, dest=rotated_root)
            with rejected("retired release key", "retired"):
                action(new, new_raw, rotated, rotated_root)
            with rejected("older root policy after failed package", "policy replay"):
                action(new, new_raw, trust, rotated_root)
            same_epoch = policy(anchor, "preview", 2, [pub1], "", 7)
            with rejected("same-epoch policy fork", "policy replay"):
                action(new, new_raw, same_epoch, rotated_root)
            new_signed = release(new, "preview", second, pub2, new_schema, 7, "")
            require(action(new, new_signed, rotated, rotated_root) == new_info, "New release key failed.")
            with rejected("offline rollback signed by retired key", "retired"):
                action(policy_raw=rotated, dest=rotated_root)
            print("PASS rotated key installed the new release", flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("old", type=Path)
    p.add_argument("new", type=Path)
    p.add_argument("--old-schema", type=int, required=True)
    p.add_argument("--new-schema", type=int, required=True)
    p.add_argument("--gui", action="store_true", help="Launch isolated real Flutter windows on this desktop.")
    args = p.parse_args()
    exercise(args.old.absolute(), args.new.absolute(), args.old_schema, args.new_schema, args.gui)
