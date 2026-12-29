"""Exercise a packaged client on a private X11 display with a window manager.

Run as a test user with no other OnAgents client. Needs xdotool, Xvfb, a
window manager, protoc and a private D-Bus session. See docs/harness.md.
"""

import argparse
import os
from pathlib import Path
import re
import shutil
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


def exchange(home, expected_pid, fields="operation: SYNC"):
    schema = Path(__file__).resolve().parents[1] / "protocols"
    raw = subprocess.run(
        ["protoc", "-I", str(schema), "--encode=onagents.local.v3.Command", "local.proto"],
        input=f"version: 3 {fields}".encode(), capture_output=True, check=True, timeout=5,
    ).stdout
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(3)
        client.connect(str(home / ".local/share/onagents/host.sock"))
        pid, uid, _ = struct.unpack("3i", client.getsockopt(
            socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i")
        ))
        assert (pid, uid) == (expected_pid, os.geteuid())
        client.sendall(struct.pack("!I", len(raw)) + raw)
        with client.makefile("rb") as reply:
            size, = struct.unpack("!I", reply.read(4))
            assert 3 < size <= 1024 * 1024
            body = reply.read(size)
            assert len(body) == size
    result = subprocess.run(
        ["protoc", "-I", str(schema), "--decode=onagents.local.v3.Reply", "local.proto"],
        input=body, capture_output=True, check=True, timeout=5,
    ).stdout.decode()
    assert result.startswith("version: 3\nsnapshot {"), result[:300]
    return result


def device_id(home, pid):
    # Disk and memory fields can change while the window is frozen.
    match = re.search(r'\bdevice \{\s*id: "([^"]+)"', exchange(home, pid))
    assert match
    return match.group(1)


def wait_for_draft(home, pid):
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline:
        snapshot = exchange(home, pid)
        if "stage: REVIEW" in snapshot:
            assert 'attempts: 1' in snapshot and snapshot.count("drafts {") == 1
            assert re.search(r'drafts \{\s*version: 1\s*text: "[^"]+', snapshot)
            return
        assert "stage: RUNNING" in snapshot, snapshot[:400]
        time.sleep(0.4)
    raise RuntimeError("No draft after client interruption")


def check(bundle, home, use_bus):
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "storage"))
    no_bus = "unix:path=" + str(home / "no-bus")
    if not use_bus:
        env["DBUS_SESSION_BUS_ADDRESS"] = no_bus
    clients = []
    model = os.environ.get("ONAGENTS_TEST_MODEL")
    if model:
        data = home / "storage/onagents"
        data.mkdir(mode=0o700, parents=True)
        (data / "model-provider.json").write_text('{"mode":"local_gguf"}', encoding="utf-8")
        destination = data / "Qwen3-1.7B-Q4_K_M.gguf"
        try:
            os.link(model, destination)
        except OSError:
            shutil.copyfile(model, destination)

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
        assert pid != warm.pid
        before = device_id(home, pid)
        if model:
            exchange(home, pid, 'operation: SAVE_MEMBER command_id: "isolation-member" '
                     'member { name: "Pine" instructions: "Use one short sentence." }')
            start = exchange(home, pid, 'operation: START command_id: "isolation-run" '
                             'text: "Write a short greeting about the morning sun."')
            assert "stage: RUNNING" in start and "attempts: 1" in start
        os.kill(warm.pid, signal.SIGSTOP)
        wait_for(lambda: "T (stopped)" in Path(f"/proc/{warm.pid}/status").read_text(),
                 "Client did not freeze")
        assert device_id(home, pid) == before
        if model and use_bus:
            wait_for_draft(home, pid)
            assert "T (stopped)" in Path(f"/proc/{warm.pid}/status").read_text()
            print("PASS  Inference finished while the UI process was frozen", flush=True)
        warm.kill()
        warm.wait(timeout=5)
        assert device_id(home, pid) == before
        if model and not use_bus:
            wait_for_draft(home, pid)
            print("PASS  Inference finished without a live client", flush=True)
        reconnected = launch()
        wait_for(visible, "Client did not reconnect after SIGKILL")
        assert active() is reconnected and device_id(home, pid) == before
        if model:
            wait_for_draft(home, pid)
        reconnected.kill()
        reconnected.wait(timeout=5)
        terminate_harness(signal.SIGKILL)
        recovered = launch()
        next_pid = wait_for(lambda: harness_pid(home), "Stale socket blocked recovery")
        wait_for(visible, "Failed to recover client after crash")
        assert next_pid != pid and active() is recovered
        assert device_id(home, next_pid) == before
        if model:
            wait_for_draft(home, next_pid)
        print("PASS", "D-Bus" if use_bus else "no bus",
              "cold race, minimize, activation, frozen/killed client, reconnect, Host recovery")
    finally:
        for p in clients:
            if p.poll() is None:
                # SIGTERM cannot wake a client stopped by the freeze check.
                p.kill()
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
