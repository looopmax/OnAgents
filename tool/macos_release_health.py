"""Probe signed release code using a new local-only home and synthetic records."""
from contextlib import contextmanager
import fcntl
import os
from pathlib import Path
import shutil
import socket
import sqlite3
import stat
import struct
import subprocess
import time

from macos_package import PRODUCT, require, run

# The standalone Host normally inherits its parent app's sandbox. For the probe
# only, give its copy an ad-hoc identity and an explicit, more restricted profile.
PROFILE = '''(version 1)
(allow default)
(deny file-read* (subpath "/Users"))
(deny file-write*)
(allow file-write* (subpath (param "SCRATCH")) (literal "/dev/null"))
(deny network-outbound (remote ip "*:*"))
(deny network-bind (local ip "*:*"))
(deny mach-lookup (global-name "com.apple.securityd") (global-name "com.apple.secd"))
'''


@contextmanager
def held(path):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "r+b") as file:
        st = os.fstat(file.fileno())
        require(stat.S_ISREG(st.st_mode) and st.st_uid == os.geteuid(), "Unexpected release lock.")
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ValueError("Close the running client and stop its Host before switching versions.") from exc
        yield


def runtime_locks(home):
    data = home / "Library/Containers" / PRODUCT / "Data"
    return [data / "Library/Application Support" / f"{PRODUCT}.client.lock",
            data / ".local/share/onagents/host.lock",
            home / ".local/share/onagents/host.lock"]


def stop_owned(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=4)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=4)


def command(home, binary):
    return ["/usr/bin/sandbox-exec", "-D", f"SCRATCH={home.resolve()}", "-p", PROFILE, binary]


def environment(home):
    return {"PATH": "/usr/bin:/bin", "HOME": str(home), "TMPDIR": str(home),
            "CFFIXED_USER_HOME": str(home), "LANG": "en_US.UTF-8"}


def exchange(peer, pid, command_bytes):
    # Darwin's SOL_LOCAL/LOCAL_PEERPID identifies the process we launched.
    require(peer.getsockopt(0, 2) == pid, "Unexpected Host process.")
    peer.sendall(struct.pack("!I", len(command_bytes)) + command_bytes)
    with peer.makefile("rb") as response:
        header = response.read(4)
        require(len(header) == 4, "No Host frame.")
        size, = struct.unpack("!I", header)
        require(3 < size <= 1048576, "Invalid Host frame.")
        reply = response.read(size)
        require(len(reply) == size and reply.startswith(b"\x08\x03\x1a"), "Missing v3 snapshot.")
        return reply


def endpoint(home):
    name = str(home / ".local/share/onagents/host.sock")
    return str(home / ".onagents/host") if len(os.fsencode(name)) > 103 else name


@contextmanager
def host(app, home):
    binary = home / "release-probe"
    shutil.copy2(app / "Contents/MacOS/onagents-host", binary)
    run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", "local.onagents.releaseprobe", binary)
    proc = subprocess.Popen(command(home, binary), env=environment(home), cwd=home,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        name = endpoint(home)
        deadline = time.monotonic() + 20
        with socket.socket(socket.AF_UNIX) as peer:
            peer.settimeout(3)
            while proc.poll() is None and time.monotonic() < deadline:
                try:
                    peer.connect(name)
                    break
                except (FileNotFoundError, ConnectionRefusedError):
                    time.sleep(.05)
            else:
                raise ValueError("Candidate Host did not start.")
            exchange(peer, proc.pid, b"\x08\x03")
        yield proc
    finally:
        stop_owned(proc)


def trial(app, home, schema):
    db = home / ".local/share/onagents/workspace.sqlite3"
    existed = db.is_file()
    with host(app, home) as running, socket.socket(socket.AF_UNIX) as peer:
        peer.settimeout(3)
        peer.connect(endpoint(home))
        # v3 SAVE_MEMBER with a synthetic member on first boot, then SYNC on
        # each subsequent boot. Neither command selects a model or runs a task.
        name = b"Mac release trial"
        member = b"\x0a" + bytes([len(name)]) + name + b"\x12\x07fixture"
        save = b"\x08\x03\x12\x0crelease-test\x18\x01\x3a" + bytes([len(member)]) + member
        reply = exchange(peer, running.pid, b"\x08\x03" if existed else save)
        require(name in reply, "Synthetic member did not survive the version change.")
    require(db.is_file(), "Missing probe workspace.")
    with sqlite3.connect(db) as connection:
        require(connection.execute("PRAGMA user_version").fetchone()[0] == schema, "Incompatible workspace schema.")
        require(connection.execute("PRAGMA quick_check").fetchone() == ("ok",), "Damaged probe workspace.")
