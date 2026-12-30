#!/usr/bin/env python3
"""Run python3 -B tool/check_macos_recovery.py /path/to/release/onagents-host /path/to/known.gguf.

A private macOS socket, workspace, one Host and one adjacent inference child.
No service manager, account, UI automation, shared home or model download.
"""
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
INTEGRATION = ROOT / "tests/integration"


def wait(label, probe, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(0.05)
    raise TimeoutError(label)


def worker_pid(host, exe, model):
    # pgrep is limited to our own still-unreaped child's immediate children.
    if host.poll() is not None:
        raise RuntimeError("private Host unexpectedly stopped")
    ids = subprocess.run(
        ["/usr/bin/pgrep", "-P", str(host.pid)], capture_output=True, text=True
    ).stdout.splitlines()
    for pid in ids:
        identity = (
            subprocess.run(
                ["/bin/ps", "-ww", "-p", pid, "-o", "ppid=,command="],
                capture_output=True,
                text=True,
            )
            .stdout.strip()
            .split(maxsplit=1)
        )
        if (
            len(identity) == 2
            and int(identity[0]) == host.pid
            and identity[1] == f"{exe} --inference-worker {model}"
            and host.poll() is None
        ):
            return int(pid)
    return None


def main(binary, source):
    if sys.platform != "darwin":
        raise RuntimeError("Requires a macOS desktop Host")
    with tempfile.TemporaryDirectory(prefix="oa-recover-", dir="/private/tmp") as tmp:
        home = Path(tmp)
        data = home / ".local/share/onagents"
        data.mkdir(parents=True, mode=0o700)
        exe = home / "onagents-host"
        shutil.copy2(binary, exe)
        model = data / source.name
        # Copy-on-write clone: a fixture rename or deletion cannot affect the source.
        subprocess.run(["cp", "-c", source, model], check=True)
        (data / "model-provider.json").write_text('{"mode":"local_gguf"}')
        (data / "model-provider.json").chmod(0o600)
        env = {
            "HOME": tmp,
            "TMPDIR": tmp,
            "XDG_DATA_HOME": str(data.parent),
            "PATH": "/usr/bin:/bin",
            "LANG": "en_US.UTF-8",
        }
        endpoint = data / "host.sock"

        def start():
            host = subprocess.Popen(
                [exe],
                env=env,
                cwd=home,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                wait("new socket", lambda: endpoint.is_socket() and host.poll() is None)
                print("Host started", host.pid, flush=True)
                return host
            except BaseException:
                if host.poll() is None:
                    host.kill()
                host.wait(timeout=5)
                raise

        def contender():
            status = subprocess.run(
                [exe], env=env, cwd=home, stdin=subprocess.DEVNULL, capture_output=True, timeout=8
            )
            if status.returncode != 0 or host.poll() is not None:
                raise RuntimeError("competing Host failed to yield")
            print("PASS  duplicate launch exited, existing service kept lock", flush=True)

        def assert_idle():
            if worker_pid(host, exe, model):
                raise RuntimeError("unexpected background inference")

        def wait_worker():
            return wait("real GGUF worker", lambda: worker_pid(host, exe, model))

        host = start()
        try:
            client = subprocess.Popen(
                [
                    shutil.which("dart"),
                    "--packages=.dart_tool/package_config.json",
                    "macos_recovery.dart",
                    tmp,
                ],
                cwd=INTEGRATION,
                env=env,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                bufsize=0,
            )
            try:
                with selectors.DefaultSelector() as monitor:
                    monitor.register(client.stdout, selectors.EVENT_READ)
                    while True:
                        if not monitor.select(185):
                            raise TimeoutError("client stopped reporting")
                        line = client.stdout.readline().decode("utf-8")
                        if not line:
                            break
                        print(line.strip(), flush=True)
                        if not line.startswith("STEP "):
                            continue
                        step = line.strip().split()[1]
                        if step == "kill-worker":
                            pid = wait_worker()
                            if worker_pid(host, exe, model) != pid:
                                raise RuntimeError("child identity changed")
                            os.kill(pid, signal.SIGKILL)
                            print("Injected SIGKILL into owned inference child", pid, flush=True)
                        elif step == "same-host":
                            assert_idle()
                            contender()
                        elif step == "restart-host":
                            pid = wait_worker()
                            print(
                                "SIGKILL private Host",
                                host.pid,
                                "during inference",
                                pid,
                                flush=True,
                            )
                            previous = endpoint.stat().st_ino
                            host.kill()
                            if host.wait(timeout=10) != -signal.SIGKILL:
                                raise RuntimeError("Host interruption did not occur")
                            host = start()
                            wait(
                                "stale socket replacement",
                                lambda: endpoint.exists() and endpoint.stat().st_ino != previous,
                            )
                            contender()
                        elif step == "restart-clean":
                            if host.wait(timeout=10) != 0:
                                raise RuntimeError("graceful shutdown failed")
                            host = start()
                            contender()
                            assert_idle()
                        else:
                            raise RuntimeError("unknown test step")
                        client.stdin.write((step + "\n").encode())
                        client.stdin.flush()
                if client.wait(timeout=10) != 0 or host.wait(timeout=10) != 0:
                    raise RuntimeError("test client or Host did not stop cleanly")
            finally:
                if client.poll() is None:
                    client.kill()
                    client.wait()
        finally:
            if host.poll() is None:
                host.terminate()
                try:
                    host.wait(timeout=6)
                except subprocess.TimeoutExpired:
                    host.kill()
                    host.wait(timeout=5)


if __name__ == "__main__":
    main(*[Path(item).resolve(strict=True) for item in sys.argv[1:]])
