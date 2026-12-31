"""Disposable independent Hosts and paced SSE replies for stream_pressure.dart."""
from contextlib import ExitStack
from http.server import BaseHTTPRequestHandler
import json
from pathlib import Path
import sys
import tempfile
from threading import Event, Lock, Thread
import time

from account_fixture import AccountFixture
from check_workspace_upgrade import directory, launch
from host_metrics import sample
from loopback_server import LoopbackServer


def run(binary: Path, rounds: int, lanes: int) -> None:
    release = Event()
    lock = Lock()
    active = peak = 0
    calls = [0] * lanes

    class Reply(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_POST(self):
            nonlocal active, peak
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            lane = int(self.headers["Authorization"].removeprefix("Bearer fixture-"))
            with lock:
                active += 1
                peak = max(active, peak)
                calls[lane] += 1
                turn = calls[lane]
            try:
                if not body["stream"] or f"probe-{lane}-{turn}!" not in body["messages"][-1]["content"]:
                    self.send_error(400)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                for part in range(8):
                    delta = {"content": f"{lane}:{turn}:{part}·"}
                    data = json.dumps({"choices": [{"index": 0, "delta": delta}]})
                    self.wfile.write(f"data: {data}\n\n".encode())
                    self.wfile.flush()
                    if turn == rounds // 2 and part == 3 and not release.wait(20):
                        return
                    time.sleep(.025)
                self.wfile.write(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
            finally:
                with lock:
                    active -= 1

    with tempfile.TemporaryDirectory(prefix="oa-str-", dir="/tmp") as tmp, AccountFixture() as auth, \
            LoopbackServer(Reply) as server, ExitStack() as hosts:
        server.daemon_threads = True
        Thread(target=server.serve_forever, daemon=True).start()
        homes = [Path(tmp) / str(i) for i in range(lanes)]
        url = f"http://127.0.0.1:{server.server_port}/v1"
        clients = []
        for i, home in enumerate(homes):
            user = json.loads(auth.sign_in(home, f"lane-{i}").read_text())["user_id"]
            config = directory(home) / "model-provider.json"
            config.write_text(json.dumps({
                "mode": "openai", "base_url": url, "api_key": f"fixture-{i}",
                "model": "fixture-model", "temperature": .7, "max_tokens": 1024,
                "timeout_secs": 60,
            }))
            config.chmod(0o600)
            clients.append({"owner": user, "socket": str(directory(home) / "host.sock")})

        def start():
            return [hosts.enter_context(launch(binary, home)) for home in homes]

        processes = start()
        print(json.dumps({"clients": clients, "url": url}), flush=True)
        try:
            for line in sys.stdin:
                action = json.loads(line)["action"]
                if action == "restart":
                    hosts.close()
                    processes = start()
                elif action == "release":
                    release.set()
                elif action != "sample":
                    raise ValueError("unknown fixture action")
                points = [sample(p, h) for p, h in zip(processes, homes)] if action == "sample" else []
                with lock:
                    print(json.dumps({"points": points, "calls": calls, "peak": peak}), flush=True)
        finally:
            release.set()
            server.shutdown()


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve(strict=True), int(sys.argv[2]), int(sys.argv[3]))
