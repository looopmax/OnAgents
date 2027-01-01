"""Isolated desktop Host processes for the real Dart IPC smoke driver."""
from base64 import b64encode
import contextlib
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from account_audit import AccountAudit
import sqlite3
from contextlib import closing
from account_fixture import ANON_KEY, AccountFixture
from inference_fixture import InferenceFixture


class IrohHooks:
    """File markers shared only by the loopback build and its isolated driver."""

    def __init__(self, directory):
        self.root = Path(directory)
        self.root.mkdir(exist_ok=True, mode=0o700)
        self.seen = set(self.root.glob("sealed-*.bin"))
        self.frames = 0
        self.duplicates = 0
        self.clear("partition", "drop-receipt", "dropped-id", "retried-receipt",
                   "duplicate", "duplicated")

    def clear(self, *names):
        for name in names:
            (self.root / name).unlink(missing_ok=True)

    def control(self, request):
        action = request["action"]
        if action == "resume_partition":
            if request["enabled"]:
                (self.root / "partition").touch()
            else:
                self.clear("partition")
        elif action == "interrupt_next_receipt":
            self.clear("drop-receipt", "dropped-id", "retried-receipt")
            (self.root / "drop-receipt").touch()
        elif action == "delivery_interrupted":
            return (self.root / "dropped-id").exists()
        elif action == "delivery_recovered":
            return (self.root / "retried-receipt").exists()
        elif action == "duplicate_live":
            self.count_duplicates()
            (self.root / "duplicate").touch()
        else:
            return None
        return True

    def count_duplicates(self):
        if (self.root / "duplicated").exists():
            self.duplicates += 1
            self.clear("duplicated")

    def report(self, audit):
        self.count_duplicates()
        for path in self.root.glob("sealed-*.bin"):
            if path in self.seen:
                continue
            # Reuse the existing envelope and plaintext checks for raw iroh frames.
            sealed = b64encode(path.read_bytes()).decode("ascii")
            audit.observe("WS", "/iroh", {
                "topic": "iroh", "event": "broadcast", "ref": "0",
                "payload": {"type": "broadcast", "event": "oa", "payload": {"sealed": sealed}},
            })
            self.seen.add(path)
            self.frames += 1
        return dict(audit.report(), frames=self.frames, duplicates=self.duplicates)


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
    directory = os.environ.get("OA_IROH_TEST_DIR")
    iroh = IrohHooks(directory) if directory else None
    fixture = AccountFixture
    if os.environ.get("ONAGENTS_TEST_POSTGREST") == "1":
        from postgrest_fixture import PostgrestFixture
        fixture = PostgrestFixture
    audit = AccountAudit()
    if os.environ.get("ONAGENTS_TEST_ARCHIVES") == "1":
        for marker in ("合成成果第1版","合成成果第2版","不得导出的私密指令","未发送的私稿", "01"*32, "02"*32):
            audit.protect("private archive", marker)
    for category, marker in (
        ("agent instructions", "仅供本机使用的指令"),
        ("hidden name", "未公开的名称"),
        ("unsaved edit", "过期名称"),
        ("model name", "fixture-model"),
        ("private message", "松果"),
        ("group message", "蓝鹭"),
        ("group draft", "本机草稿"),
        ("mobile draft", "未发送的草稿"),
        ("mobile message", "检查这个测试句子"),
        ("mobile resend", "我会停止这次生成再重发一次"),
        ("mobile foreground", "切回应用后核对这次回复"),
        ("mobile goal", "核对活动安排并汇总"),
        ("mobile ACP query", "onagents-harness"),
        ("mobile group", "跨端协作"),
        ("private passphrase", "蓝松"),
        ("private follow-up", "刚才的代号是什么"),
        ("group reply", "请仅回复“收到”"),
        ("group member instructions", "只用一句中文回答"),
        ("offline draft", "暂时断网，等我确认后再发"),
        ("unsynced task", "禁止上传的任务"),
        ("shared task", "只同步这项新任务"),
        ("continuation", "只在设备间接续"),
        ("shared task after cleanup", "清理后明确同意的新任务"),
        ("private task instructions", "只在本机生效的任务指令"),
    ):
        audit.protect(category, marker)
    setup_started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="oa-cluster-") as tmp, \
            fixture(audit) as fx, InferenceFixture() as ai, contextlib.ExitStack() as children:
        single = os.environ.get("ONAGENTS_TEST_SINGLE_DESKTOP") == "1"
        homes = {name: Path(tmp) / name for name in (("B",) if single else ("A", "B", "C"))}
        sessions, sockets, processes = {}, {}, {}
        # Only isolated test installations, never the desktop's real HOME.
        for device, variable in (("B", "ONAGENTS_TEST_ACP_FIXTURE"), ("A", "ONAGENTS_TEST_KIMI")):
            exe = os.environ.get(variable)
            if exe and device in homes:
                link = homes[device] / ".kimi-code/bin/kimi"
                link.parent.mkdir(parents=True, mode=0o700)
                link.symlink_to(Path(exe).resolve(strict=True))
        if os.environ.get("ONAGENTS_TEST_ACP_FIXTURE"):
            audit.protect("adapter prompt", "private-marker")
        audit.protect("local path", tmp)
        audit.protect("provider endpoint", ai.url)

        def configure(name):
            config = ai.configure(homes[name], name)
            audit.protect("provider credential", json.loads(config.read_text())["api_key"])

        model = os.environ.get("ONAGENTS_TEST_GGUF")
        # Only the group UI scenario executes a full goal on both Hosts.
        # Keep ordinary DM tests honest: sender A starts without any model.
        members = ("A", "B") if os.environ.get("ONAGENTS_TEST_GROUP_MEMBERS") == "1" else ("B",)
        for name in members:
            if name not in homes:
                continue
            if model:
                destination = homes[name] / ".local/share/onagents"
                destination.mkdir(parents=True, mode=0o700)
                if os.environ.get("ONAGENTS_TEST_MODEL_SWITCH") == "1":
                    # Exercise the Host's real resume, validation and activation
                    # path without contacting the model registry or editing the input.
                    partial = destination / "download.partial"
                    shutil.copyfile(model, partial)
                    partial.chmod(0o600)
                    if partial.stat().st_size != 1_107_409_472:
                        raise ValueError("The test requires the complete bundled GGUF")
                    configure(name)
                    continue
                shutil.copyfile(model, destination / "Qwen3-1.7B-Q4_K_M.gguf")
                provider = destination / "model-provider.json"
                provider.write_text(json.dumps({"mode": "local_gguf"}))
                provider.chmod(0o600)
            else:
                configure(name)

        def start(name):
            started = time.monotonic()
            home = homes[name]
            if name not in sessions:
                account = "other" if name == "C" else "shared"
                path = fx.sign_in(home, account)
                sessions[name] = json.loads(path.read_text())
            child = subprocess.Popen(
                [os.environ.get("ONAGENTS_TEST_PEER_HOST", binary) if name == "B" else binary],
                env={**{k: v for k, v in os.environ.items() if k in (
                        "PATH", "LANG", "LD_LIBRARY_PATH", "RUST_BACKTRACE", "TMPDIR", "OA_IROH_TEST_DIR")},
                     "HOME": str(home),
                               "XDG_DATA_HOME": str(home / ".local/share"),
                               "NO_PROXY": "127.0.0.1,localhost", "no_proxy": "127.0.0.1,localhost"},
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            )
            children.callback(stop, child)
            processes[name] = child
            socket = home / ".local/share/onagents/host.sock"
            until = time.monotonic() + 12
            while not socket.is_socket():
                if child.poll() is not None or time.monotonic() > until:
                    raise RuntimeError("Failed to start Host " + name)
                time.sleep(.05)
            sockets[name] = str(socket)
            if os.environ.get("CI"):
                elapsed = time.monotonic() - started
                print(f"[cluster] Host {name} ready in {elapsed:.2f}s", file=sys.stderr, flush=True)
        if os.environ.get("CI"):
            elapsed = time.monotonic() - setup_started
            print(f"[cluster] fixtures ready in {elapsed:.2f}s", file=sys.stderr, flush=True)
        for name in homes:
            start(name)
        owners = {name: s["user_id"] for name, s in sessions.items()}
        if not single:
            for field in ("access_token", "refresh_token"):
                assert sessions["A"][field] != sessions["B"][field]
            assert owners["A"] == owners["B"] != owners["C"]
        print(json.dumps({"sockets": sockets, "owners": owners}), flush=True)
        for line in sys.stdin:
            request = json.loads(line)
            action = request["action"]
            if iroh and (handled := iroh.control(request)) is not None:
                result = handled
            elif action == "archive_reconnect" and os.environ.get("ONAGENTS_TEST_ARCHIVES") == "1":
                # Exercise the live Edge and PostgREST with both original JWTs.
                result={}
                for name in ("A","B"):
                    headers={"Authorization":"Bearer "+sessions[name]["access_token"],"Content-Type":"application/json"}
                    status, payload=fx.request(fx._edge,"POST","/functions/v1/coordinator",headers,b'{"action":"net.whoami"}')
                    _, visible=fx.request(fx._rest,"GET","/devices?revoked_at=is.null&select=id",headers,None)
                    result[name]={"edge":status,"directory":len(visible)}
                result["reregistration_rejected"]=fx.revocation_observed.wait(8)
            elif action == "archive_seed" and os.environ.get("ONAGENTS_TEST_ARCHIVES") == "1":
                db = homes["A"] / ".local/share/onagents/conversations.sqlite3"
                with closing(sqlite3.connect(db, timeout=4)) as conn:
                    for n in [1,2]:
                        seq = conn.execute("insert into chat_messages(owner,thread,created,author,name,body) values(?,?,?,?,?,?)",
                          (owners["A"],"group/archive",100+n,"writer","主编",f"合成成果第{n}版")).lastrowid
                        conn.execute("insert into goal_links values(?,?,?,?,?)",(owners["A"],"group/archive",seq,"artifact",n))
                    conn.commit()
                result=True
            elif action == "controller":
                owner = "other" if request.get("other") else "shared"
                profile = fx.sign_in(Path(tmp) / "controller" / owner, owner)
                if owner == "shared":
                    credentials = json.loads(profile.read_text())
                    assert credentials["user_id"] == owners["B"]
                    for field in ("access_token", "refresh_token"):
                        assert credentials[field] != sessions["B"][field]
                result = str(profile)
            elif action == "switch":
                fx.sign_in(homes["B"], "other" if request["other"] else "shared")
                result = True
            elif action == "fixture-local-default":
                path = homes["B"] / ".local/share/onagents/model-provider.json"
                config = json.loads(path.read_text())
                config["mode"] = "local_gguf"
                path.write_text(json.dumps(config))
                result = True
            elif action == "change-fixture-model":
                path = homes["A"] / ".local/share/onagents/model-provider.json"
                cfg = json.loads(path.read_text())
                cfg["model"] = "fixture-new-model"
                path.write_text(json.dumps(cfg))
                result = True
            elif action == "configure":
                configure(request["host"])
                result = True
            elif action == "safari":
                if "A" not in sessions:
                    sessions["A"] = json.loads(fx.sign_in(Path(tmp) / "safari-owner", "shared").read_text())
                    owners["A"] = sessions["A"]["user_id"]
                safari_url = fx.start_safari(request["cert"], request["key"], "shared",
                                             interrupt_first=request.get("interrupt_first", False))
                result = {"url": fx.url, "safari": safari_url,
                          "owner": owners["A"], "publishable": ANON_KEY}
            elif action == "safari_status":
                result = fx.safari_status()
            elif action == "hold":
                ai.release.clear()
                ai.hold_next = True
                result = True
            elif action == "release":
                ai.release.set()
                result = True
            elif action in ("restart", "offline", "online"):
                name = request["host"]
                if action != "online":
                    processes[name].kill()
                    processes[name].wait(timeout=5)
                    Path(sockets[name]).unlink(missing_ok=True)
                if action != "offline":
                    if processes[name].poll() is None:
                        raise RuntimeError("Host is already online")
                    start(name)
                result = True
            elif action == "expire_desktop" and request["host"] in ("A", "B"):
                name = request["host"]
                if processes[name].poll() is None:
                    raise RuntimeError("Stop the isolated test Host before expiring its session")
                path = homes[name] / ".local/share/onagents/supabase-account.json"
                profile = json.loads(path.read_text())
                profile["expires_at"] = int(time.time()) - 10
                path.write_text(json.dumps(profile))
                result = True
            elif action == "desktop_refreshed":
                name = request["host"]
                path = homes[name] / ".local/share/onagents/supabase-account.json"
                profile = json.loads(path.read_text())
                result = profile["user_id"] == owners[name] and profile["expires_at"] > time.time() + 1800
            elif action == "sample" and os.environ.get("ONAGENTS_TEST_SOAK") == "1":
                from host_metrics import sample
                result = {key: sample(child, homes[key]) for key, child in processes.items()}
                result["renewed"] = fx.renewal_count()
            elif action == "seed_legacy":
                result = fx.seed_legacy(request["device"])
            elif action == "completed_phone_turn":
                db = homes["B"] / ".local/share/onagents/conversations.sqlite3"
                with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
                    result = conn.execute(
                        "select count(*) from chat_incoming where request=? and peer=? "
                        "and state='done' and answer=?",
                        (request["turn"], request["phone"], request["answer"]),
                    ).fetchone()[0]
            elif action == "chat_queue":
                db = homes[request["host"]] / ".local/share/onagents/conversations.sqlite3"
                with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
                    result = conn.execute("select count(*) from chat_outbox where kind='agent-chat-v1'").fetchone()[0]
            elif action == "account_audit":
                if iroh:
                    result = iroh.report(audit)
                else:
                    result = dict(audit.report(), frames=fx.live.frames, duplicates=fx.live.duplicates)
                result["rows"] = fx.task_rows()
            elif action == "directory_offline":
                fx.directory_offline = request["offline"]
                result = True
            elif action == "inferences":
                result = ai.count(request.get("host", "B"))
            elif action == "texts":
                result = ai.last_texts(request.get("host", "B"))
            elif action == "inference-at":
                result = ai.texts_at(request.get("host", "B"), request["request"])
            elif action in ("create-review-file", "replace-review-file"):
                path = homes["A"] / "review-evidence.txt"
                audit.protect("file content", request["contents"].splitlines()[0])
                path.write_text(request["contents"], encoding="utf-8")
                result = str(path)
            elif action == "revocation_observed":
                result = fx.revocation_observed.is_set()
            elif action == "revoke":
                result = fx.revoke("shared", request["device"])
            elif action == "interrupt_next_receipt":
                cut_when = None
                if request.get("phone_only") and "phone" in request:
                    target_db = homes["B"] / ".local/share/onagents/conversations.sqlite3"
                    phone_id = request["phone"]

                    def last_turn():
                        with closing(sqlite3.connect(target_db.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
                            return conn.execute("select coalesce(max(rowid),0) from chat_incoming where peer=?",
                                                (phone_id,)).fetchone()[0]

                    cursor = last_turn()

                    def cut_when():
                        return last_turn() > cursor

                fx.live.interrupt(phone_only=request.get("phone_only", False), cut_when=cut_when)
                result = True
            elif action == "disable_live_relay":
                # Keep the local test directory available but drop all WebSocket
                # clients, including both desktops, and reject later joins.
                with fx.live.lock:
                    fx.live.halted = True
                fx.live.close()
                result = True
            elif action == "reconnect_phone":
                fx.live.reconnect_phone()
                result = True
            elif action == "delivery_interrupted":
                result = fx.live.disconnected
            elif action == "delivery_recovered":
                result = fx.live.recovered
            elif action == "resume_partition":
                with fx.live.lock:
                    fx.live.partitioned = bool(request["enabled"])
                result = True
            elif action == "duplicate_live":
                fx.live.duplicate_next()
                result = True
            elif action == "task_rows":
                result = fx.task_rows()
            else:
                raise ValueError("Unknown fixture command")
            print(json.dumps(result), flush=True)


if __name__ == "__main__":
    main()
