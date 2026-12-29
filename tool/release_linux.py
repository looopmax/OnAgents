"""Sign, verify, install or roll back a local OnAgents Linux bundle."""

import argparse
from contextlib import contextmanager
import fcntl
import os
from pathlib import Path
import platform
import re
import secrets
import shutil
import socket
import stat
import struct
import subprocess
import tarfile
import tempfile
import time

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

from linux_package import APP, canonical, parse, public_key, require, sign, validate, verify

SLOT = r"[a-f0-9]{32}"


def metadata(path: Path) -> bytes:
    require(stat.S_ISREG(path.lstat().st_mode), "Expected a regular metadata file.")
    with path.open("rb") as src:
        return src.read(8193)


def private_dir(path: Path) -> None:
    path.mkdir(parents=True, mode=0o700, exist_ok=True)
    st = path.lstat()
    require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid() and not st.st_mode & 0o077,
            "Installation and runtime directories must be private and owned by this user.")


def sync_dir(path: Path) -> None:
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def write_new(path: Path, data: bytes) -> None:
    with path.open("xb") as dest:
        dest.write(data)
        dest.flush()
        os.fsync(dest.fileno())


@contextmanager
def quiescent():
    """Reserve the exact two singleton endpoints. Never stop either process."""
    home = Path.home()
    require(home.is_absolute(), "HOME must be an absolute path.")
    runtime = home / ".local/share/onagents"
    private_dir(runtime)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        try:
            client.bind(f"\0{APP}.client.{os.geteuid()}")
        except OSError as exc:
            raise ValueError("Close the OnAgents window before changing versions.") from exc
        fd = os.open(runtime / "host.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "r+b") as host:
            st = os.fstat(fd)
            require(stat.S_ISREG(st.st_mode) and st.st_uid == os.geteuid(), "Invalid Host lock.")
            try:
                fcntl.flock(host, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as exc:
                raise ValueError("Stop the local Harness before changing versions.") from exc
            yield


def health(app: Path) -> None:
    """Exercise a candidate using a fresh home and no account or deployment secrets."""
    for name in ("onagents", "onagents-host", "lib/libapp.so", "lib/libflutter_linux_gtk.so"):
        with (app / name).open("rb") as source:
            header = source.read(20)
        require(header[:6] == b"\x7fELF\x02\x01" and header[18:20] == b"\x3e\x00",
                "Expected x86-64 Linux programs and shared libraries.")
    with tempfile.TemporaryDirectory(prefix="oa-health-", dir="/tmp") as home:
        env = {"HOME": home, "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}
        proc = subprocess.Popen(
            [app / "onagents-host"], cwd=app, env=env, stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        try:
            until = time.monotonic() + 15
            path = f"{home}/.local/share/onagents/host.sock"
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as peer:
                peer.settimeout(3)
                while proc.poll() is None and time.monotonic() < until:
                    try:
                        peer.connect(path)
                        break
                    except (FileNotFoundError, ConnectionRefusedError):
                        time.sleep(0.05)
                else:
                    raise ValueError("Candidate Harness did not start.")
                pid, uid, _ = struct.unpack("3i", peer.getsockopt(
                    socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i")))
                require((pid, uid) == (proc.pid, os.geteuid()), "Unexpected candidate process.")
                # protocols/local.proto: version 3, SYNC (default operation).
                peer.sendall(b"\x00\x00\x00\x02\x08\x03")
                with peer.makefile("rb") as response:
                    length = response.read(4)
                    require(len(length) == 4, "Missing Harness response.")
                    size, = struct.unpack("!I", length)
                    require(3 < size <= 1048576, "Invalid Harness response length.")
                    reply = response.read(size)
                    require(len(reply) == size and reply.startswith(b"\x08\x03\x1a"),
                            "Candidate did not return a v3 snapshot.")
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=4)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=4)


def active(root: Path, key: Ed25519PublicKey, channel: str) -> tuple[str | None, int, str | None]:
    current = root / "current"
    if not current.is_symlink():
        require(not current.exists(), "Refusing to replace an unmanaged installation.")
        # Losing the pointer must not silently reset the upgrade floor.
        require(not any((slot / "state.json").is_file() for slot in (root / "slots").iterdir()),
                "Missing active release pointer. Check the installation history before continuing.")
        return None, 0, None
    match = re.fullmatch(rf"slots/({SLOT})/OnAgents", os.readlink(current))
    require(match, "Invalid active release pointer.")
    name = match[1]
    slot = root / "slots" / name
    require(stat.S_ISDIR(slot.lstat().st_mode), "Invalid active release directory.")
    signed = validate(metadata(slot / "manifest.json"), key, channel, historical=True)
    state = parse(metadata(slot / "state.json"))
    floor = state.get("highest")
    previous = state.get("previous")
    require(type(floor) is int and floor >= signed["package"]["build"] and
            (previous is None or (isinstance(previous, str) and re.fullmatch(SLOT, previous))),
            "Invalid local update history.")
    return name, floor, previous


def stage(slot: Path, source: Path, manifest: bytes, body: dict) -> None:
    require(stat.S_ISREG(source.lstat().st_mode), "Expected a regular release archive.")
    archive = slot / "package.tar.gz"
    with source.open("rb") as original, archive.open("xb") as copy:
        require(os.fstat(original.fileno()).st_size == body["size"], "Unexpected archive size.")
        left = body["size"]
        while left:
            block = original.read(min(1024 * 1024, left))
            require(block, "Truncated archive.")
            left -= len(block)
            copy.write(block)
        require(not original.read(1), "Archive changed during staging.")
        copy.flush()
        os.fsync(copy.fileno())
    # Verify the private copy, then extract from that same descriptor.
    verify(archive, body, slot)
    write_new(slot / "manifest.json", manifest)
    health(slot / "OnAgents")


def activate(root: Path, key: Ed25519PublicKey, channel: str,
             package: Path | None = None, manifest: Path | None = None) -> dict:
    """Atomically switch the binary, rollback pointer and high-water mark together."""
    require(platform.system() == "Linux" and platform.machine() == "x86_64",
            "Only Linux x86-64 installations are supported.")
    require((package is None) == (manifest is None), "Provide both release files.")
    root = root.absolute()
    slots = root / "slots"
    private_dir(root)
    private_dir(slots)
    rollback = package is None
    with quiescent():
        current, floor, previous = active(root, key, channel)
        if rollback:
            require(previous is not None, "No previous release available.")
            prior = slots / previous
            require(stat.S_ISDIR(prior.lstat().st_mode), "Invalid rollback directory.")
            package, manifest = prior / "package.tar.gz", prior / "manifest.json"
        raw = metadata(manifest)
        body = validate(raw, key, channel)
        build = body["package"]["build"]
        require(build < floor if rollback else build > floor,
                "Build number does not satisfy the local update policy.")
        name = secrets.token_hex(16)
        slot = slots / name
        slot.mkdir(mode=0o700)
        link = root / (".current-" + name)
        target = f"slots/{name}/OnAgents"
        switching = False
        try:
            stage(slot, package, raw, body)
            state = {"highest": max(build, floor), "previous": None if rollback else current}
            write_new(slot / "state.json", canonical(state))
            for directory, _, _ in os.walk(slot, topdown=False):
                sync_dir(Path(directory))
            sync_dir(slots)
            link.symlink_to(target)
            switching = True
            os.replace(link, root / "current")
            sync_dir(root)
        finally:
            # A signal can arrive just after rename(2) succeeds. The new live
            # slot must survive even if Python never sees the return value.
            if not switching or link.is_symlink():
                link.unlink(missing_ok=True)
                shutil.rmtree(slot)
    return body["package"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for action in ("sign", "verify", "install", "rollback"):
        cmd = sub.add_parser(action)
        cmd.add_argument("--channel", choices=("preview", "stable"), required=True)
        if action == "sign":
            cmd.add_argument("--private-key", type=Path, required=True)
            cmd.add_argument("--days", type=int, default=14)
        else:
            cmd.add_argument("--public-key", type=Path, required=True)
        if action in {"install", "rollback"}:
            cmd.add_argument("--root", type=Path, default=Path.home() / ".local/opt/onagents")
        if action != "rollback":
            cmd.add_argument("--manifest", type=Path, required=True)
            cmd.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    os.umask(0o077)
    try:
        if args.action == "sign":
            path = args.private_key.resolve(strict=True)
            require(not path.is_relative_to(Path(__file__).resolve().parents[1]) and
                    path.stat().st_uid == os.geteuid() and not path.stat().st_mode & 0o077,
                    "Keep the private key outside the repository and restrict access to the owner.")
            password = os.environ.pop("ONAGENTS_RELEASE_PASSPHRASE", "")
            require(password or args.channel == "preview", "Use an encrypted stable signing key.")
            key = serialization.load_pem_private_key(metadata(path), password.encode() or None)
            require(isinstance(key, Ed25519PrivateKey), "Use an Ed25519 private key.")
            raw = sign(args.package, key, args.channel, args.days)
            info = validate(raw, key.public_key(), args.channel)
            verify(args.package, info)
            write_new(args.manifest, raw)
            receipt = info["package"]
        else:
            trusted = public_key(args.public_key)
            if args.action == "verify":
                info = validate(metadata(args.manifest), trusted, args.channel)
                verify(args.package, info)
                receipt = info["package"]
            elif args.action == "install":
                receipt = activate(args.root, trusted, args.channel, args.package, args.manifest)
            else:
                receipt = activate(args.root, trusted, args.channel)
        print(f"PASS  {args.action} {args.channel} {receipt['version']}+{receipt['build']} {receipt['target']}")
    except (OSError, ValueError, TypeError, tarfile.TarError, EOFError, subprocess.SubprocessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
