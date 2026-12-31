"""Manage signed Mac releases in private slots. The active application is current.app."""
import argparse
from contextlib import ExitStack
import hashlib
import json
import os
from pathlib import Path
import platform
import pwd
import re
import secrets
import shutil
import stat
import tempfile
import time

from macos_package import (bundle, canonical, digest, key_id, metadata, policy, release, require,
                           run, verify)
from macos_release_health import held, runtime_locks, trial

SLOT = r"[a-f0-9]{32}"


def exclusive(path, data):
    with path.open("xb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def sync_dir(path):
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def private_dir(path):
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    st = path.lstat()
    require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid() and not st.st_mode & 0o077,
            "Installation must be private and owned by the current user.")


def accept_policy(root, anchor, raw, channel):
    body = verify(raw, anchor, "mac-policy-1", channel)
    require(type(body["epoch"]) is int and body["epoch"] > 0 and isinstance(body["keys"], dict)
            and 1 <= len(body["keys"]) <= 16 and all(key_id(p.encode()) == k for k, p in body["keys"].items()),
            "Invalid key policy.")
    state = {"root": key_id(anchor), "channel": channel, "epoch": body["epoch"],
             "policy": hashlib.sha256(canonical(body)).hexdigest()}
    path = root / "trust.json"
    if path.exists():
        saved = json.loads(metadata(path))
        require(saved["root"] == state["root"] and saved["channel"] == channel
                and (state == saved or body["epoch"] > saved["epoch"]), "Root, channel or policy replay rejected.")
        if state == saved:
            return body
    else:
        require(not os.path.lexists(root / "current.app") and not any((root / "slots").iterdir()),
                "Existing installation has no trust history.")
    new = root / (".trust-" + secrets.token_hex(8))
    exclusive(new, canonical(state))
    os.replace(new, path)
    sync_dir(root)
    return body


def authorized(raw, trust):
    key = json.loads(raw)["body"]["key"]
    require(key in trust["keys"], "Unknown or retired release key.")
    body = verify(raw, trust["keys"][key].encode(), "mac-release-1", trust["channel"])
    require(type(body["schema"]) is int and 0 < body["schema"] < 10000, "Invalid schema.")
    return body


def history(root):
    pointer = root / "current.app"
    if not os.path.lexists(pointer):
        require(not any((root / "slots").glob("*/state.json")), "Missing release pointer.")
        return None, 0, None
    require(pointer.is_symlink(), "Refusing to replace an unmanaged application.")
    found = re.fullmatch(rf"slots/({SLOT})/OnAgents\.app", os.readlink(pointer))
    require(found, "Invalid active release pointer.")
    slot = root / "slots" / found[1]
    require(stat.S_ISDIR(slot.lstat().st_mode), "Invalid active release directory.")
    state = json.loads(metadata(slot / "state.json"))
    previous, highest = state["previous"], state["highest"]
    require(type(highest) is int and highest > 0 and
            (previous is None or re.fullmatch(SLOT, previous)), "Invalid update history.")
    return found[1], highest, previous


def check_app(app, body, trust):
    require(bundle(app, trust["channel"], trust["team"]) == body["package"],
            "Bundle differs from its signed release statement.")


def activate(root, anchor, raw_policy, channel, app=None, raw=None, trust_only=False, isolated_home=None):
    require(platform.system() == "Darwin", "Only macOS is supported.")
    require((app is None) == (raw is None), "Supply the application and its signed manifest together.")
    root = root.absolute()
    # A shell HOME override cannot bypass locks held in the current macOS
    # account's actual sandbox container. Preview drills can opt into a
    # private temporary installation outside that account.
    home = Path(pwd.getpwuid(os.getuid()).pw_dir)
    if isolated_home is not None:
        home = isolated_home.resolve(strict=True)
        preview_root = root.resolve()
        temporary = Path("/private/tmp")
        require(channel == "preview" and temporary in home.parents and temporary in preview_root.parents
                and home.parent in preview_root.parents and home.parent != temporary,
                "Isolated home is limited to preview installations in the same private temporary directory.")
        private_dir(home.parent)
        private_dir(home)
    slots = root / "slots"
    private_dir(root)
    private_dir(slots)
    with ExitStack() as locks:
        locks.enter_context(held(root / "update.lock"))
        trust = accept_policy(root, anchor, raw_policy, channel)
        if trust_only:
            return {"epoch": trust["epoch"], "active_keys": sorted(trust["keys"])}
        current, floor, previous = history(root)
        locks_to_take = runtime_locks(home)
        # Let macOS provision a brand-new App Sandbox container. A first
        # install creates only a new managed slot. Later binary switches
        # must reserve both native singleton locks.
        if isolated_home is None and not (home / "Library/Containers/dev.looopmax.onagents/Data").is_dir():
            require(current is None, "Launch and then close the initial app to initialize its macOS container.")
            locks_to_take = locks_to_take[2:]
        for lock in locks_to_take:
            locks.enter_context(held(lock))
        rollback = app is None
        if rollback:
            require(previous is not None, "There is no previous release to roll back to.")
            source = slots / previous
            require(stat.S_ISDIR(source.lstat().st_mode), "Invalid rollback slot.")
            app, raw = source / "OnAgents.app", metadata(source / "release.json")
        body = authorized(raw, trust)
        build = body["package"]["build"]
        require(type(build) is int and (0 < build < floor if rollback else build > floor),
                "Build replay or invalid version order.")
        # Check entry types and confined symlink targets before asking ditto to copy.
        require(digest(app) == body["package"]["sha256"], "Application content digest mismatch.")
        name = secrets.token_hex(16)
        slot = slots / name
        slot.mkdir(mode=0o700)
        staged = slot / "OnAgents.app"
        link = root / (".current-" + name)
        switching = False
        try:
            run("/usr/bin/ditto", app, staged)
            check_app(staged, body, trust)
            with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="oa-release-") as scratch:
                home = Path(scratch)
                if current is not None:
                    old = slots / current
                    old_raw = metadata(old / "release.json")
                    historical = json.loads(old_raw)["body"]
                    require(body["schema"] >= historical["schema"],
                            "Target cannot read the current workspace schema.")
                    if rollback:
                        require(historical["schema"] == body["schema"],
                                "Workspace schema change prevents automatic rollback.")
                    # Never launch retired or expired code to test a forward upgrade.
                    if rollback or (historical["key"] in trust["keys"] and historical["expires"] > time.time()):
                        old_body = authorized(old_raw, trust)
                        check_app(old / "OnAgents.app", old_body, trust)
                        trial(old / "OnAgents.app", home, old_body["schema"])
                trial(staged, home, body["schema"])
            exclusive(slot / "release.json", raw)
            exclusive(slot / "state.json", canonical({"highest": max(build, floor), "previous": None if rollback else current}))
            # Flush the staged app before publishing the one atomic state pointer.
            for parent, _, files in os.walk(slot, topdown=False):
                for filename in files:
                    entry = Path(parent) / filename
                    if not entry.is_symlink():
                        with entry.open("rb") as handle:
                            os.fsync(handle.fileno())
                sync_dir(Path(parent))
            sync_dir(slots)
            link.symlink_to(f"slots/{name}/OnAgents.app")
            switching = True
            os.replace(link, root / "current.app")
            sync_dir(root)
        finally:
            if not switching or link.is_symlink():
                link.unlink(missing_ok=True)
                shutil.rmtree(slot)
        return body["package"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for action in ("policy", "sign", "trust", "install", "rollback"):
        cmd = commands.add_parser(action)
        cmd.add_argument("--channel", choices=("preview", "stable"), required=True)
        if action in ("policy", "sign"):
            cmd.add_argument("--private-key", type=Path, required=True)
            cmd.add_argument("--output", type=Path, required=True)
            cmd.add_argument("--team", default="")
            cmd.add_argument("--days", type=int, default=14)
        else:
            cmd.add_argument("--root", type=Path, required=True)
            cmd.add_argument("--isolated-home", type=Path, help="Private preview drill home under /private/tmp.")
            cmd.add_argument("--public-root", type=Path, required=True)
            cmd.add_argument("--policy", type=Path, required=True)
        if action == "policy":
            cmd.add_argument("--release-key", type=Path, action="append", required=True)
            cmd.add_argument("--epoch", type=int, required=True)
        if action == "sign":
            cmd.add_argument("--public-key", type=Path, required=True)
            cmd.add_argument("--schema", type=int, required=True)
        if action in ("sign", "install"):
            cmd.add_argument("--app", type=Path, required=True)
        if action == "install":
            cmd.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    os.umask(0o077)
    try:
        if args.action == "policy":
            exclusive(args.output, policy(args.private_key, args.channel, args.epoch,
                      [metadata(k) for k in args.release_key], args.team, args.days))
        elif args.action == "sign":
            exclusive(args.output, release(args.app, args.channel, args.private_key, metadata(args.public_key),
                                           args.schema, args.days, args.team))
        else:
            result = activate(args.root, metadata(args.public_root), metadata(args.policy), args.channel,
                              getattr(args, "app", None), metadata(args.manifest) if args.action == "install" else None,
                              trust_only=args.action == "trust", isolated_home=args.isolated_home)
            print(json.dumps(result, sort_keys=True))
    except (OSError, ValueError, TypeError, KeyError, RuntimeError) as exc:
        parser.exit(1, f"Release refused: {exc}\n")


if __name__ == "__main__":
    main()
