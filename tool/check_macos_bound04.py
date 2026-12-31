#!/usr/bin/env python3
"""Explicit, local-only BOUND-04 probe with two sandboxed macOS Hosts.

The single opt-in flag is --run. No app, login, system network, or source model
is changed. Requires the pre-provisioned Qwen GGUF and offline Cargo packages.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[1]
INTEGRATION = ROOT / "tests" / "integration"
MODEL = ROOT / "dist/models/Qwen3-1.7B-Q4_K_M.gguf"
MODEL_SIZE = 1_107_409_472
MODEL_SHA256 = "b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897"
PROFILE = '''(version 1)
(allow default)
(deny network-outbound)
(allow network-outbound (remote ip "localhost:*"))
'''


def require(ok: bool, message: str) -> None:
    if not ok:
        raise RuntimeError(message)


def verify_model(path: Path) -> None:
    require(path.is_file(), f"GGUF not found: {path}")
    require(path.stat().st_size == MODEL_SIZE, "GGUF size does not match the pinned model")
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(8 * 1024 * 1024), b""):
            digest.update(block)
    require(digest.hexdigest() == MODEL_SHA256, "GGUF checksum does not match the pinned model")


def sandbox_probe(profile: Path) -> None:
    sandbox_exec = shutil.which("sandbox-exec")
    require(sandbox_exec is not None, "sandbox-exec is unavailable on PATH")
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        port = listener.getsockname()[1]
        server = threading.Thread(
            target=lambda: listener.accept()[0].close(), daemon=True
        )
        server.start()
        local = subprocess.run(
            [
                sandbox_exec, "-f", str(profile), sys.executable,
                "-c", f'import socket; socket.create_connection(("127.0.0.1", {port}), timeout=2).close()',
            ],
            check=False,
            capture_output=True,
            text=True,
        )
        require(local.returncode == 0, "sandbox unexpectedly blocked loopback")
        server.join(timeout=2)
    external = subprocess.run(
        [
            sandbox_exec, "-f", str(profile), sys.executable, "-c",
            'import socket\ntry:\n socket.create_connection(("1.1.1.1",443), timeout=1)\nexcept PermissionError:\n print("DENIED")\nelse:\n raise SystemExit("external network unexpectedly available")',
        ],
        check=False,
        capture_output=True,
        text=True,
    )
    require(external.returncode == 0 and "DENIED" in external.stdout, "sandbox did not deny external networking")
    print("PASS sandbox: loopback permitted, external IP denied")


def build_workers() -> tuple[Path, Path]:
    env = dict(os.environ)
    env["CMAKE_BUILD_PARALLEL_LEVEL"] = "2"
    env["CARGO_BUILD_JOBS"] = "2"
    env["CARGO_NET_OFFLINE"] = "true"
    def compile_host(kind: str) -> Path:
        # Cargo may use a custom target directory or a target triple. Only
        # launch the artifact emitted by this exact build, never a stale bin.
        command = [
            "cargo", kind, "--locked", "--offline", "-p", "onagents-host",
            "--features", "inference", "--bin", "onagents-host",
            "--message-format=json-render-diagnostics",
        ]
        if kind == "test":
            command.append("--no-run")
        result = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True)
        if result.returncode:
            sys.stderr.write(result.stderr)
            raise RuntimeError(f"offline Host {kind} build failed")
        for line in result.stdout.splitlines():
            if not line.startswith("{"):
                continue
            event = json.loads(line)
            if (event.get("reason") == "compiler-artifact"
                    and event["target"]["name"] == "onagents-host"
                    and event["profile"]["test"] == (kind == "test")
                    and event.get("executable")):
                binary = Path(event["executable"])
                require(binary.is_file(), f"missing Host {kind} executable")
                return binary
        raise RuntimeError(f"Cargo did not report a Host {kind} executable")

    pair = compile_host("test"), compile_host("build")
    print("PASS inference-enabled test Host and native worker built (CMake parallelism 2)")
    return pair


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", action="store_true", help="explicitly run the isolated local test")
    parser.add_argument(
        "--model",
        type=Path,
        default=MODEL,
        help="read-only pinned Qwen GGUF (default: dist/models/Qwen3-1.7B-Q4_K_M.gguf)",
    )
    parser.add_argument(
        "--log",
        type=Path,
        default=ROOT / "dist/evidence/bound04-local.log",
        help="sanitized test log destination",
    )
    args = parser.parse_args()
    require(args.run, "This test is opt-in. Re-run with --run.")
    require(sys.platform == "darwin", "This test requires macOS sandbox-exec.")
    require(shutil.which("sandbox-exec") is not None, "sandbox-exec is unavailable on PATH")
    require(shutil.which("cmake") is not None, "CMake is unavailable on PATH")
    evidence = args.log if args.log.is_absolute() else ROOT / args.log
    require(not evidence.is_symlink(), "The log may not be a symlink.")
    require(not evidence.exists() or not evidence.samefile(args.model),
            "Choose a different file for the log and the model.")
    verify_model(args.model)
    worker, inference_bin = build_workers()
    # macOS's default per-user TMPDIR can make the Host's Unix socket path
    # exceed Darwin's limit. /tmp is the standard short temporary-directory
    # alias; resolve it so Rust and Dart compare the same canonical root.
    with tempfile.TemporaryDirectory(
        prefix="oa-recovery-bound04-", dir="/tmp"
    ) as tmp:
        root = Path(tmp).resolve()
        profile = root / "loopback-only.sb"
        profile.write_text(PROFILE)
        profile.chmod(0o600)
        sandbox_probe(profile)
        manager_data = root / "manager/.local/share/onagents"
        manager_data.mkdir(mode=0o700, parents=True)
        local_model = manager_data / "Qwen3-1.7B-Q4_K_M.gguf"
        cp = shutil.which("cp")
        require(cp is not None, "cp is unavailable on PATH")
        subprocess.run([cp, "-c", str(args.model), str(local_model)], check=True)
        local_model.chmod(0o400)
        (manager_data / "model-provider.json").write_text('{"mode":"local_gguf"}')
        (manager_data / "model-provider.json").chmod(0o600)
        require(local_model.stat().st_size == MODEL_SIZE, "APFS model clone is incomplete")
        print("PASS source GGUF verified; Host receives a private APFS clone")
        package = INTEGRATION / ".dart_tool/package_config.json"
        require(package.is_file(), "Run flutter pub get --offline in tests/integration first")
        env = dict(os.environ)
        env["TMPDIR"] = str(root)
        env["DART_SUPPRESS_ANALYTICS"] = "true"
        dart = shutil.which("dart")
        require(dart is not None, "Dart SDK is not on PATH")
        result = subprocess.run(
            [
                dart,
                f"--packages={package}",
                str(INTEGRATION / "bound04_loopback.dart"),
                str(worker),
                str(inference_bin),
                str(root),
                str(profile),
            ],
            cwd=INTEGRATION,
            env=env,
            check=False,
            capture_output=True,
            text=True,
        )
        evidence.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=evidence.parent) as stage:
            log = Path(stage) / "probe.log"
            log.write_text(
                "BOUND-04 local-only Mac probe\n"
                "PASS sandbox: loopback allowed, external IP denied\n"
                "PASS pinned GGUF verified and cloned to a disposable Host\n"
                + result.stdout + result.stderr,
                encoding="utf-8",
            )
            log.replace(evidence)
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr)
        require(result.returncode == 0, "BOUND-04 loopback task flow failed")
    print("PASS BOUND-04 local-only Mac probe completed")
    print(f"LOG {evidence}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError) as error:
        print(f"BLOCKED/FAILED {error}", file=sys.stderr)
        raise SystemExit(1)
