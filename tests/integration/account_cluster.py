"""Private Linux Host processes for the real Dart IPC smoke driver."""
import contextlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from account_fixture import AccountFixture


def stop(child):
    if child.poll() is None:
        child.terminate()
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def main():
    binary = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="oa-cluster-") as tmp, \
            AccountFixture() as fx, contextlib.ExitStack() as children:
        homes = {name: Path(tmp) / name for name in ("A", "B", "C")}
        sessions, sockets = {}, {}
        for name, home in homes.items():
            account = "other" if name == "C" else "shared"
            path = fx.sign_in(home, account)
            sessions[name] = json.loads(path.read_text())
            child = subprocess.Popen(
                [binary], env={**os.environ, "HOME": str(home),
                               "XDG_DATA_HOME": str(home / ".local/share"),
                               "NO_PROXY": "127.0.0.1,localhost", "no_proxy": "127.0.0.1,localhost"},
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            )
            children.callback(stop, child)
            socket = path.parent / "host.sock"
            until = time.monotonic() + 12
            while not socket.is_socket():
                if child.poll() is not None or time.monotonic() > until:
                    raise RuntimeError("Failed to start Host " + name)
                time.sleep(.05)
            sockets[name] = str(socket)
        for field in ("access_token", "refresh_token"):
            assert sessions["A"][field] != sessions["B"][field]
        owners = {name: s["user_id"] for name, s in sessions.items()}
        assert owners["A"] == owners["B"] != owners["C"]
        print(json.dumps({"sockets": sockets, "owners": owners}), flush=True)
        for line in sys.stdin:
            request = json.loads(line)
            action = request["action"]
            if action == "switch":
                fx.sign_in(homes["B"], "other" if request["other"] else "shared")
                result = True
            elif action == "revoke":
                result = fx.revoke("shared", request["device"])
            elif action == "replay":
                result = fx.replay_last("shared", request["kind"])
            elif action == "count":
                result = fx.relay_count("shared", request["kind"])
            else:
                raise ValueError("Unknown fixture command")
            print(json.dumps(result), flush=True)


if __name__ == "__main__":
    main()
