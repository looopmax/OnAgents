#!/usr/bin/env python3
"""Exercise real local IPC, one-use approvals and a live provider change.

Run after flutter pub get in tests/integration. The sole argument is the
Linux or macOS Host binary. No real account, network service or keys needed.
"""
from __future__ import annotations

import argparse
from contextlib import nullcontext
import json
import sys
from pathlib import Path
import subprocess
import tempfile
import time

from check_workspace_upgrade import directory, env_for, launch, require
from inference_fixture import InferenceFixture


def run(binary: Path, home: Path, *, app=None, endpoint=None, unapproved=None) -> None:
    with InferenceFixture() as outside, InferenceFixture() as approved:
        root = directory(home)
        outside.configure(home, "after").rename(root / "after.json")
        approved.configure(home, "active").rename(root / "active.json")
        outside.configure(home, "before")
        approved.hold_next = True
        (root / "private-file.txt").write_text(
            "not-selected-1\n蓝色座位共六排，每排七席。\nnot-selected-3\n", encoding="utf-8")
        # A sandbox-inheriting helper must be started by its parent app.
        # Do not start a second process or terminate the caller's app here.
        owned = launch(binary.resolve(strict=True), home) if app is None else nullcontext(app)
        args = ["dart", "--packages=.dart_tool/package_config.json", "tool_smoke.dart",
                str(root), str(endpoint or root / "host.sock"), outside.url]
        if unapproved is not None:
            args.append(str(unapproved))
        with owned as host, subprocess.Popen(
            args,
            cwd=Path(__file__).resolve().parent, env=env_for(home),
            stdin=subprocess.DEVNULL, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        ) as client:
            try:
                end = time.monotonic() + 65
                released = False
                while client.poll() is None:
                    require(host.poll() is None, "Host exited before client")
                    require(time.monotonic() < end, "IPC smoke timed out")
                    if not released and (root / "resume").exists() and approved.count("active"):
                        require(approved.count("active") == 1, "unexpected concurrent access")
                        require(outside.count("after") == 0, "new credential used for an old grant")
                        approved.release.set()
                        released = True
                    time.sleep(0.025)
                _, error = client.communicate(timeout=5)
                require(client.returncode == 0, "IPC tool driver failed: " + error[:750])
                require(released, "provider swap was never observed")
            finally:
                approved.release.set()
                if client.poll() is None:
                    client.kill()
                    client.wait(timeout=5)

        # The refusal is issued before switching providers. Check that endpoint
        # over the entire run so a delayed request cannot escape the assertion.
        require(outside.count("before") == 0, "decline or stale grant reached original provider")
        require(approved.count("active") == 4, "expected three tool requests and a draft")
        require(outside.count("after") == 1, "subsequent generation not routed to new provider")
        prompts = ["\n".join(approved.texts_at("active", i)) for i in range(1, 5)]
        require(all("not-selected-" not in text and "private-file.txt" not in text
                    for text in prompts), "unselected source material in prompt")
        require(["蓝色座位" in text for text in prompts] == [False, False, True, True],
                "lines returned outside the approved tool exchange")
        require('"matches":[2]' in prompts[1] and '"value":42' in prompts[3],
                "tool feedback did not reach the model")
        after = "\n".join(outside.last_texts("after"))
        require(all(word not in after for word in ("蓝色座位", "not-selected-", "OA_TOOL", "核算蓝区座位")),
                "the next provider received private context")
        print("PASS  decline made zero model calls; same-command replay was idempotent; second approval rejected")
        print("PASS  stale approvals rejected, one grant, three tools, four pinned model calls")
        print("PASS  no raw file paths, unrelated lines or control frames sent to the next provider")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("--serve", action="store_true", help="provide a disposable Host for Flutter")
    args = parser.parse_args()
    # macOS shortens long socket paths. Use a short, canonical fixture root
    # so the approved input file never traverses the /tmp symlink.
    with tempfile.TemporaryDirectory(prefix="oa-tools-", dir="/private/tmp" if sys.platform == "darwin" else None) as tmp:
        home = Path(tmp).resolve()
        if not args.serve:
            run(args.host, home)
        else:
            root = directory(home)
            with InferenceFixture() as server:
                server.configure(home, "active")
                sample = home / "剧场座位表.md"
                sample.write_text("剧场平面说明\n蓝色座位共六排，每排七席。\n绿色区域暂未开放。\n", encoding="utf-8")
                with launch(args.host.resolve(strict=True), home):
                    print(json.dumps({"socket": str(root / "host.sock"), "sample": str(sample)}), flush=True)
                    sys.stdin.readline()
                    require(server.count("active") == 4, "unexpected call count")
