"""Exercise a packaged client on a private X11 display with a window manager.

Run as a test user with no other OnAgents client. Needs xdotool, Xvfb, a
window manager and a private D-Bus session. See docs/harness.md.
"""

import argparse
import os
from pathlib import Path
import signal
import socket
import struct
import subprocess
import tempfile
import time


def wait_for(probe, reason):
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        value = probe()
        if value:
            return value
        time.sleep(0.06)
    raise RuntimeError(reason)


def xdo(*args):
    result = subprocess.run(["xdotool", *args], capture_output=True,
                            text=True, timeout=8)
    if result.returncode and args[0] != "search":
        raise RuntimeError(result.stderr)
    return result.stdout.splitlines()


def harness_pid(home):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(2)
        try:
            client.connect(str(home / ".local/share/onagents/host.sock"))
        except (FileNotFoundError, ConnectionRefusedError):
            return None
        pid, uid, _ = struct.unpack("3i", client.getsockopt(
            socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i")
        ))
        assert uid == os.geteuid()
        return pid


def check(bundle, home, use_bus):
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "storage"))
    no_bus = "unix:path=" + str(home / "no-bus")
    if not use_bus:
        env["DBUS_SESSION_BUS_ADDRESS"] = no_bus
    clients = []

    def launch(**overrides):
        process = subprocess.Popen([bundle / "onagents"], cwd=bundle,
                                   env={**env, **overrides})
        clients.append(process)
        return process

    def visible():
        return xdo("search", "--onlyvisible", "--name", "^OnAgents$")

    def active():
        live = [p for p in clients if p.poll() is None]
        return live[0] if len(live) == 1 else None

    def terminate_harness(sig):
        pid = harness_pid(home)
        if pid:
            assert Path(f"/proc/{pid}/exe").resolve() == bundle / "onagents-host"
            os.kill(pid, sig)
            wait_for(lambda: not harness_pid(home), "Harness did not stop")

    try:
        for _ in range(8):
            launch()
        pid = wait_for(lambda: harness_pid(home), "Client did not start Harness")
        owner = wait_for(active, "Expected one remaining client")
        window, = wait_for(visible, "Missing main window")
        assert xdo("getwindowpid", window) == [str(owner.pid)]
        assert all(p.poll() == 0 for p in clients if p != owner)
        alternate = home / "alternate"
        for address in (env["DBUS_SESSION_BUS_ADDRESS"],
                        no_bus if use_bus else os.environ["DBUS_SESSION_BUS_ADDRESS"]):
            xdo("windowminimize", "--sync", window)
            wait_for(lambda: not visible(), "Expected minimized window")
            other = launch(XDG_DATA_HOME=str(alternate), DBUS_SESSION_BUS_ADDRESS=address)
            assert other.wait(timeout=12) == 0
            wait_for(lambda: visible() == [window], "Failed to restore original window")
            assert active() is owner and harness_pid(home) == pid
            assert not (alternate / "onagents").exists()
        xdo("windowactivate", "--sync", window, "key", "alt+F4")
        assert owner.wait(timeout=10) == 0
        assert harness_pid(home) == pid
        warm = launch()
        wait_for(visible, "Warm reopen failed")
        assert active() is warm and harness_pid(home) == pid
        warm.kill()
        warm.wait(timeout=5)
        terminate_harness(signal.SIGKILL)
        recovered = launch()
        next_pid = wait_for(lambda: harness_pid(home), "Stale socket blocked recovery")
        wait_for(visible, "Failed to recover client after crash")
        assert next_pid != pid and active() is recovered
        print("PASS", "D-Bus" if use_bus else "no bus",
              "cold race, minimize, cross-bus activation, warm start, crash recovery")
    finally:
        for p in clients:
            if p.poll() is None:
                p.terminate()
                p.wait(timeout=10)
        terminate_harness(signal.SIGTERM)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    args = parser.parse_args()
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        parser.error("Run inside dbus-run-session on an isolated X11 display.")
    name = f"@dev.looopmax.onagents.client.{os.geteuid()}"
    if name in Path("/proc/net/unix").read_text() or xdo("search", "--name", "^OnAgents$"):
        parser.error("An existing client is running. Use a separate test account.")
    for use_bus in (True, False):
        with tempfile.TemporaryDirectory(prefix="oa-launch-") as directory:
            check(args.bundle.resolve(), Path(directory), use_bus)


if __name__ == "__main__":
    main()
