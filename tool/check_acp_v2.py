#!/usr/bin/env python3
"""Official SDK v2 Preview stable features, isolated stdio Host and loopback SSE.

python3 tool/check_acp_v2.py [HOST] [--sdk-dir /path/to/node_modules]
Uses the same pinned client and inference assertions as tool/check_acp.py.
"""
import argparse
import os
from pathlib import Path
import selectors
import signal
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
from check_acp import ROOT, TESTS, VERSION, PACKAGE, InferenceFixture, exercise, require, sdk_modules


def busy_close(client: subprocess.Popen, model: InferenceFixture) -> None:
    # Block on the first model request until session/close has returned.
    with selectors.DefaultSelector() as events:
        events.register(client.stdout, selectors.EVENT_READ)
        require(bool(events.select(40)) and client.stdout.readline() == "inference\n",
                "Prompt was not accepted before completion")
        limit = time.monotonic() + 20
        while model.count("ACP") == 0:
            require(time.monotonic() < limit, "Held inference did not start")
            time.sleep(0.025)
        client.stdin.write("inference\n")
        # Last barrier. Release the SDK client's readline loop before waiting
        # for the client and child Harness to exit on their own.
        client.stdin.close()
        require(bool(events.select(15)) and client.stdout.readline() == "PASS\n",
                "Closing a running session did not cancel before replying")
    require(client.wait(timeout=10) == 0, "SDK close client failed")
    require(model.count("ACP") == 1, "Unexpected requests during close")
    prompt = "\n".join(model.last_texts("ACP"))
    require("oa-close-only" in prompt and "oa-first-only" not in prompt,
            "A fresh process inherited a prior message")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    target = ROOT / "target"
    if sys.platform == "darwin":
        target /= "aarch64-apple-darwin"
    parser.add_argument("host", type=Path, nargs="?", default=target / "debug/onagents-host")
    parser.add_argument("--sdk-dir", type=Path)
    args = parser.parse_args()
    host = args.host.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="oa-acp2-") as tmp:
        home = Path(tmp).resolve()
        env = {
            "PATH": os.environ["PATH"], "HOME": str(home), "TMPDIR": str(home),
            "XDG_DATA_HOME": str(home / ".local/share"),
            "NO_PROXY": "localhost,127.0.0.1", "no_proxy": "localhost,127.0.0.1",
        }
        modules = sdk_modules(args.sdk_dir, home, env)
        workspace = home / "project"
        workspace.mkdir()
        reference = workspace / "oa-reference.txt"
        reference.write_text("oa-private-canary", encoding="utf-8")
        for mode in ("lifecycle", "busy-close"):
            with InferenceFixture() as model:
                model.configure(home, "ACP")
                model.hold_next = mode == "busy-close"
                with subprocess.Popen(
                    ["bun", str(TESTS / "acp_v2_client.mjs"), str(modules), str(host), mode],
                    env=env, cwd=workspace, start_new_session=True,
                    text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                ) as client:
                    try:
                        if mode == "busy-close":
                            busy_close(client, model)
                        else:
                            exercise(client, model, reference)
                    finally:
                        model.release.set()
                        if client.poll() is None:
                            os.killpg(client.pid, signal.SIGKILL)
                            client.wait(timeout=5)
        require(list(workspace.iterdir()) == [reference] and
                reference.read_text(encoding="utf-8") == "oa-private-canary",
                "Workspace was changed")
        storage = home / ".local/share/onagents"
        require(not any(storage.glob("*.sqlite3*")) and not any(storage.glob("*.sock")),
                "ACP created a persistent workspace or IPC socket")
    print(f"PASS  {PACKAGE}@{VERSION} experimental/v2 Preview: two sessions, ordered output, "
          "resource link, idempotency, cancellation, replay and close")


if __name__ == "__main__":
    main()
