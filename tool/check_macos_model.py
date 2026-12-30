#!/usr/bin/env python3
"""Drive an inference-enabled Mac Host over its real IPC with isolated loopback services.

Usage: python3 -B tool/check_macos_model.py /path/to/onagents-host /path/to/model.gguf
Requires an existing tests/integration Dart package configuration.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from threading import Event, Thread

INTEGRATION = Path(__file__).resolve().parents[1] / "tests" / "integration"
sys.dont_write_bytecode = True
sys.path.insert(0, str(INTEGRATION))
from account_audit import AccountAudit
from account_fixture import AccountFixture
from check_workspace_upgrade import directory, env_for, launch, require
from inference_fixture import InferenceFixture


@contextmanager
def reject(status: int | None):
    """Observe rejection and trap any attempt to follow a redirect."""
    received = []
    finish = Event()

    class Endpoint(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_POST(self):
            if self.path != "/v1/chat/completions":
                received.append((self.path, ""))
                self.send_error(500)
                return
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            received.append((self.path, body["messages"][-1]["content"]))
            if status is None:
                # The selected service disconnects without any HTTP reply.
                return
            if status == 0:
                # Hold until the actual Host timeout has been observed.
                finish.wait(timeout=25)
                return
            self.send_response(status)
            if status == 307:
                self.send_header("Location", f"http://127.0.0.1:{self.server.server_port}/unexpected")
            payload = b'{"error":{"message":"oa-untrusted-error-detail"}}'
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        do_GET = do_POST

    with ThreadingHTTPServer(("127.0.0.1", 0), Endpoint) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}/v1", received
        finally:
            finish.set()
            server.shutdown()
            thread.join(timeout=2)


def verify(host: Path, model: Path, home: Path) -> None:
    issues = []
    audit = AccountAudit()
    for marker in ["oa-sensitive-source", "oa-private-", "oa-explicit-"]:
        audit.protect("synthetic chat or source", marker)
    with AccountFixture(audit) as account, InferenceFixture() as ai:
        owner = json.loads(account.sign_in(home, "model-test").read_text())["user_id"]
        provider = ai.configure(home, "loop")
        base = json.loads(provider.read_text())
        root = directory(home)
        local = root / "Qwen3-1.7B-Q4_K_M.gguf"
        # Never hard-link a caller's model: even chmod would affect the original.
        shutil.copyfile(model, local)
        local.chmod(0o400)
        env = env_for(home)
        env.update(TMPDIR=str(home), DART_SUPPRESS_ANALYTICS="true")
        consent = home / "review.json"

        def phase(name, *, url=ai.url, default="openai"):
            config = {**base, "mode": default, "base_url": url, "timeout_secs": 10}
            pending = provider.with_suffix(".next")
            pending.write_text(json.dumps(config))
            pending.chmod(0o600)
            pending.replace(provider)
            print(f"BEGIN {name} default={default}", flush=True)
            result = subprocess.run(
                ["dart", "--packages=.dart_tool/package_config.json", "macos_model_smoke.dart",
                 str(root / "host.sock"), owner, name, url, str(consent)],
                env=env, cwd=INTEGRATION, text=True, stdout=subprocess.PIPE, timeout=550,
            )
            print(result.stdout, end="", flush=True)
            require(result.returncode == 0, f"Dart IPC driver failed at {name}")
            for line in result.stdout.splitlines():
                if not line.startswith("{"):
                    continue
                row = json.loads(line)
                require(row["failure"] == name, "unexpected failure receipt")
                require("oa-untrusted-error-detail" not in row["message"],
                        "provider error detail entered the chat")
                cause, remedy = {
                    "limited": ("限流", "稍后"),
                    "unauthorized": ("鉴权", "密钥"),
                    "redirect": ("重定向", "地址"),
                    "offline": ("连接", "重试"),
                    "timeout": ("超时", "调整超时"),
                    "missing": ("本机", "安装"),
                    "missing-pinned": ("本机", "安装"),
                }[name]
                if not all(word in row["message"] for word in (cause, remedy)):
                    issues.append(name)
            if name not in ("local", "api"):
                require(any(line.startswith("{") for line in result.stdout.splitlines()),
                        f"{name} produced no failure receipt")

        with launch(host, home):
            phase("local", default="local_gguf")
            require(ai.count("loop") == 1, "GGUF leaked to configured API")
            phase("api")
            require(ai.count("loop") == 3, "default switch did not honor member pins")
            for number in (1, 2, 3):
                require(f"oa-explicit-{number}" in "\n".join(ai.texts_at("loop", number)),
                        f"wrong model request order at {number}")
            for name, status in [("limited", 429), ("unauthorized", 401), ("redirect", 307),
                                 ("offline", None), ("timeout", 0)]:
                with reject(status) as (url, received):
                    phase(name, url=url)
                    require(len(received) == 1 and received[0][0] == "/v1/chat/completions"
                            and f"oa-private-{name}" in received[0][1], f"wrong requests for {name}")
            require(ai.count("loop") == 3, "API failure fell back to another endpoint")

        # Restart the same isolated workspace without its copy of the model.
        local.rename(home / "uninstalled.gguf")
        with launch(host, home):
            phase("missing", default="local_gguf")
            require(ai.count("loop") == 3, "missing default GGUF fell back to API")
            phase("missing-pinned")
            require(ai.count("loop") == 4, "missing pinned GGUF fell back to API")
        for n in range(1, 5):
            content = "\n".join(ai.texts_at("loop", n))
            require("oa-private-" not in content and "oa-sensitive-source" not in content,
                    "unconfirmed local content entered compatible API")
        require(not audit.report()["violations"], "private data appeared in account calls")
        print("PASS  3 GGUF replies, 4 intentional API replies, no automatic fallback, no stale grant")
        print("PASS  no unauthorized model content in the account fixture or compatible API")
        require(not issues, f"Missing actionable failure details for {issues}")
        print("PASS  cause and recovery shown for all 7 unavailable model cases")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("gguf", type=Path)
    args = parser.parse_args()
    require(sys.platform == "darwin", "Run on macOS")
    with tempfile.TemporaryDirectory(prefix="oa-model-") as tmp:
        verify(args.host.resolve(strict=True), args.gguf.resolve(strict=True), Path(tmp))
