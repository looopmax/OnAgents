"""Text-only test peer. Runs inside the connector sandbox, exclusively in tests."""
import json
import os
import subprocess
import sys

allowed_version, forbidden = sys.argv[1:3]
turns = 0
waiting = {}
current = None


def send(**body):
    print(json.dumps({"jsonrpc": "2.0", **body}), flush=True)


def reply(result):
    send(id=current, result=result)


def update(session, **data):
    send(method="session/update", params={"sessionId": session, "update": data})


def finish(session, value):
    update("foreign", sessionUpdate="agent_message_chunk",
           content={"type": "text", "text": "WRONG"})
    update(session, sessionUpdate="agent_message_chunk", content={"type": "text", "text": value})
    if version == 1:
        reply({"stopReason": "end_turn"})
    else:
        reply({"messageId": str(turns)})
        update(session, sessionUpdate="state_update", state="idle", stopReason="end_turn")


for line in sys.stdin:
    req = json.loads(line)
    method = req.get("method", "")
    params = req.get("params", {})
    if not method:
        ident = req["id"]
        assert ident in waiting
        if ident == "permission":
            assert req["result"]["outcome"]["outcome"] == "cancelled"
        else:
            assert req["error"]["code"] == -32601
        del waiting[ident]
        if not waiting:
            finish("private-session", "permissions-denied")
        continue
    current = req.get("id")
    if method == "initialize":
        version = params["protocolVersion"]
        if allowed_version not in ("both", str(version)):
            send(id=current, error={"code": -32602, "message": "unsupported"})
        elif version == 1:
            reply({"protocolVersion": 1, "agentCapabilities": {},
                   "agentInfo": {"name": "fixture", "version": "1.2.3"}})
        else:
            reply({"protocolVersion": 2, "info": {"name": "fixture", "version": "1.2.3"},
                   "capabilities": {"session": {}}})
    elif method == "session/new":
        assert params.get("mcpServers") == []
        assert os.listdir(params["cwd"]) == []
        assert os.getcwd() == params["cwd"]
        reply({"sessionId": "private-session"})
    elif method == "session/prompt":
        turns += 1
        text = params["prompt"][0]["text"]
        if text == "check":
            try:
                open(forbidden, "rb")
                raise RuntimeError("external file unexpectedly accessible")
            except PermissionError:
                pass
            try:
                subprocess.run(["/bin/sh", "-c", "exit 0"], check=True)
                raise RuntimeError("shell unexpectedly accessible")
            except PermissionError:
                pass
            for ident, rpc in [("permission", "session/request_permission"),
                               ("file", "fs/read_text_file"), ("term", "terminal/create")]:
                waiting[ident] = True
                send(id=ident, method=rpc, params={"sessionId": "private-session"})
        elif text == "location":
            finish("private-session", f"{os.getpid()}:{os.path.dirname(os.getcwd())}")
        elif text == "oversize":
            print("x" * 70000, flush=True)
        elif text != "hold":
            finish("private-session", f"{turns}:{text}")
