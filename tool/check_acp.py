#!/usr/bin/env python3
"""Check the stdio Harness with the official stable ACP v1 client and loopback SSE.

python3 tool/check_acp.py [HOST] [--sdk-dir /path/to/node_modules]
Omit --sdk-dir to install the pinned SDK into a disposable directory with Bun.
Use --gguf PATH to test real offline inference on both versions separately.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import selectors
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests" / "integration"
sys.dont_write_bytecode = True
sys.path.insert(0, str(TESTS))
from inference_fixture import InferenceFixture

PACKAGE = "@agentclientprotocol/sdk"
VERSION = "2.16.1"


def require(ok: bool, message: str) -> None:
    if not ok:
        raise RuntimeError(message)


def sdk_modules(directory: Path | None, tmp: Path, env: dict[str, str]) -> Path:
    if directory is None:
        project = tmp / "client"
        project.mkdir()
        (project / "package.json").write_text('{"private":true}', encoding="utf-8")
        subprocess.run(
            ["bun", "add", "--ignore-scripts", "--exact", f"{PACKAGE}@{VERSION}"],
            check=True, cwd=project, env=env, stdin=subprocess.DEVNULL, timeout=120,
        )
        directory = project / "node_modules"
    for modules in (directory, directory / "node_modules"):
        manifest = modules / PACKAGE / "package.json"
        if manifest.is_file():
            package = json.loads(manifest.read_text(encoding="utf-8"))
            require(package["name"] == PACKAGE and package["version"] == VERSION,
                    f"Expected {PACKAGE}@{VERSION}")
            return modules.resolve()
    raise RuntimeError(f"Missing {PACKAGE} under --sdk-dir")


def exercise(client: subprocess.Popen, model: InferenceFixture, reference: Path) -> None:
    # Do not race cancellation against model startup or accidentally release
    # the held response before the original prompt resolves as cancelled.
    with selectors.DefaultSelector() as events:
        events.register(client.stdout, selectors.EVENT_READ)
        for stage, count in (("hold", 2), ("inference", 3), ("cancelled", 3), ("PASS", 4)):
            require(bool(events.select(45)), f"Timed out waiting for {stage}")
            require(client.stdout.readline() == stage + "\n", f"Client stopped before {stage}")
            if stage == "inference":
                limit = time.monotonic() + 20
                while model.count("ACP") < count:
                    require(time.monotonic() < limit, "Prompt never reached held inference")
                    time.sleep(0.025)
            require(model.count("ACP") == count, f"Unexpected model calls at {stage}")
            if stage == "hold":
                model.hold_next = True
            elif stage == "cancelled":
                model.release.set()
            elif stage == "PASS":
                break
            client.stdin.write(stage + "\n")
            client.stdin.flush()
    client.stdin.close()
    require(client.wait(timeout=10) == 0, "SDK client failed")
    for number, marker in enumerate(("oa-first-only", "oa-second-only", "oa-cancel-only", "oa-resumed"), 1):
        prompt = "\n".join(model.texts_at("ACP", number))
        require(marker in prompt, f"Missing prompt for turn {number}")
        if number == 1:
            require("引用示例" in prompt and reference.as_uri() in prompt, "Missing resource reference")
        forbidden = (("oa-first-only", "第 1 次回复", "引用示例", reference.as_uri())
                     if number == 2 else ("oa-second-only", "第 2 次回复"))
        require(all(word not in prompt for word in forbidden), "Cross-session model context")
        require("oa-private-canary" not in prompt, "Unexpected workspace file context")
        if number == 4:
            require("oa-first-only" in prompt and "第 1 次回复" in prompt, "Lost prior completed turn")
            require("oa-cancel-only" not in prompt, "Cancelled prompt leaked into history")


def busy_close(host: Path, cwd: Path, env: dict[str, str]) -> None:
    """EOF must terminate the Host even while the provider is not responding."""
    with InferenceFixture() as model:
        model.configure(Path(env["HOME"]), "busy")
        model.hold_next = True
        with subprocess.Popen([str(host), "--acp"], cwd=cwd, env=env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True) as process:
            try:
                def send(number: int, method: str, params: dict) -> None:
                    message = {"jsonrpc": "2.0", "id": number, "method": method, "params": params}
                    process.stdin.write(json.dumps(message) + "\n")
                    process.stdin.flush()

                send(1, "initialize", {"protocolVersion": 1, "clientCapabilities": {}})
                with selectors.DefaultSelector() as events:
                    events.register(process.stdout, selectors.EVENT_READ)
                    require(bool(events.select(20)), "Busy-close handshake timed out")
                    init = json.loads(process.stdout.readline())
                    require(init["result"]["protocolVersion"] == 1, "Invalid busy-close handshake")
                    send(2, "session/new", {"cwd": str(cwd), "mcpServers": []})
                    require(bool(events.select(20)), "Busy-close session timed out")
                    session = json.loads(process.stdout.readline())["result"]["sessionId"]
                send(3, "session/prompt", {"sessionId": session, "prompt": [
                    {"type": "text", "text": "oa-before-eof"}]})
                limit = time.monotonic() + 20
                while model.count("busy") == 0:
                    require(process.poll() is None and time.monotonic() < limit,
                            "No inference before EOF")
                    time.sleep(0.025)
                process.stdin.close()
                require(process.wait(timeout=10) == 0, "Host did not exit cleanly during inference")
                require("oa-first-only" not in "\n".join(model.last_texts("busy")),
                        "A new process inherited an earlier session")
            finally:
                model.release.set()
                if process.poll() is None:
                    process.kill()


def offline_inference(host: Path, weights: Path, modules: Path, workspace: Path,
                      env: dict[str, str]) -> None:
    """Use the shipping model loader in an isolated home without any HTTP provider."""
    data = Path(env["XDG_DATA_HOME"]) / "onagents"
    data.mkdir(parents=True, mode=0o700)
    shutil.copyfile(weights.resolve(strict=True), data / "Qwen3-1.7B-Q4_K_M.gguf")
    config = data / "model-provider.json"
    config.write_text(json.dumps({"mode": "local_gguf"}), encoding="utf-8")
    config.chmod(0o600)
    for version, filename, expected in (
        (1, "acp_client.mjs", "7 + 4 = 11"),
        (2, "acp_v2_client.mjs", "8 + 5 = 13"),
    ):
        with subprocess.Popen(
            ["bun", str(TESTS / filename), str(modules), str(host), "gguf"],
            env=env, cwd=workspace, start_new_session=True, stdin=subprocess.DEVNULL,
            text=True, stdout=subprocess.PIPE,
        ) as process:
            try:
                output, _ = process.communicate(timeout=180)
            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait(timeout=5)
            require(process.returncode == 0 and output.strip() == "PASS",
                    f"Offline ACP v{version} failed")
        require(not any(workspace.iterdir()), "Offline inference changed the workspace")
        print(f"PASS  {PACKAGE}@{VERSION} v{version} real GGUF, {expected}, end_turn")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    desktop = ROOT / "target" / "aarch64-apple-darwin" / "debug" / "onagents-host"
    default = desktop if sys.platform == "darwin" and desktop.is_file() else ROOT / "target" / "debug" / "onagents-host"
    parser.add_argument("host", type=Path, nargs="?", default=default)
    parser.add_argument("--sdk-dir", type=Path)
    parser.add_argument("--gguf", type=Path, help="Run v1 and v2 with local Qwen weights")
    args = parser.parse_args()
    host = args.host.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="oa-acp-") as tmp:
        home = Path(tmp).resolve()
        env = {
            "PATH": os.environ["PATH"], "HOME": tmp, "TMPDIR": tmp,
            "XDG_DATA_HOME": str(home / ".local/share"),
            "NO_PROXY": "localhost,127.0.0.1", "no_proxy": "localhost,127.0.0.1",
        }
        modules = sdk_modules(args.sdk_dir, home, env)
        workspace = home / "project"
        workspace.mkdir()
        if args.gguf:
            offline_inference(host, args.gguf, modules, workspace, env)
            return
        reference = workspace / "oa-reference.txt"
        reference.write_text("oa-private-canary", encoding="utf-8")
        with InferenceFixture() as model:
            model.configure(home, "ACP")
            with subprocess.Popen(
                ["bun", str(TESTS / "acp_client.mjs"), str(modules), str(host)],
                env=env, cwd=workspace, start_new_session=True,
                text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            ) as client:
                try:
                    exercise(client, model, reference)
                finally:
                    model.release.set()
                    if client.poll() is None:
                        os.killpg(client.pid, signal.SIGKILL)
                        client.wait(timeout=5)
        busy_close(host, workspace, env)
        require(list(workspace.iterdir()) == [reference] and
                reference.read_text(encoding="utf-8") == "oa-private-canary",
                "Workspace was changed")
        storage = home / ".local/share/onagents"
        require(not any(storage.glob("*.sqlite3*")) and not any(storage.glob("*.sock")),
                "ACP created a persistent workspace or IPC socket")
        print("PASS  fresh process context, unchanged workspace and clean EOF during held inference")
    print(f"PASS  {PACKAGE}@{VERSION} v1 handshake, isolated sessions, text updates, cancellation and reuse")


if __name__ == "__main__":
    main()
