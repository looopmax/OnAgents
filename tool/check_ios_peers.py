#!/usr/bin/env python3
"""Run the native iOS / macOS Host smoke test, using loopback fixtures.

Run python3 tool/check_ios_peers.py after tool/check_macos_local.sh and the
normal iOS simulator build. Requires Flutter on PATH. No developer account or
personal simulator is used. The temporary device, CA and sessions are deleted.

Use --accessibility --model iPhone-16-Pro for the offline settings tree only.
Use --accessibility-audit for a separate enlarged dark, high-contrast system audit.
Neither mode changes VoiceOver settings.
"""
from __future__ import annotations

import argparse
import fcntl
from contextlib import closing, contextmanager
import json
import os
from pathlib import Path
import platform
import plistlib
import select
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
CLIENT = ROOT / "apps/client"
INTEGRATION = ROOT / "tests/integration"
BUNDLE = "dev.looopmax.onagents.uitest"
DERIVED = CLIENT / "build/peer-xcode"
APP = DERIVED / "Build/Products/Debug-iphonesimulator/Runner.app"
OUTPUT = ROOT / "dist/ios-peers"


def require(value, reason):
    if not value:
        raise RuntimeError(reason)


def run(*args, **options):
    return subprocess.run(args, check=True, **options)


def sim(*args, timeout=90):
    return run("xcrun", "simctl", *args, timeout=timeout, capture_output=True,
               text=True).stdout.strip()


def app_version(app):
    with (app / "Info.plist").open("rb") as handle:
        info = plistlib.load(handle)
    require(info["CFBundleIdentifier"] == BUNDLE, "Unexpected simulator bundle")
    return tuple(int(part) for part in info["CFBundleVersion"].split("."))


def build(number=None):
    # Use an independent DerivedData tree. Never change the default app's
    # Flutter target, bundle identifier, entitlements or project configuration.
    # Only Runner consumes ONAGENTS_IOS_BUNDLE_ID. A workspace-wide override
    # would rename plugin frameworks as well and prevent installation.
    with (OUTPUT / "build.log").open("w") as log:
        run("xcodebuild", "-workspace", "Runner.xcworkspace", "-scheme", "Runner",
            "-configuration", "Debug", "-sdk", "iphonesimulator",
            "-destination", "generic/platform=iOS Simulator", "-jobs", "2",
            "-derivedDataPath", DERIVED, f"ARCHS={platform.machine()}",
            # Use Runner's deployment floor even when a plugin defaults to 13.
            "ONLY_ACTIVE_ARCH=YES", "IPHONEOS_DEPLOYMENT_TARGET=15.0",
            "FLUTTER_TARGET=test_driver/ios_peers.dart",
            f"ONAGENTS_IOS_BUNDLE_ID={BUNDLE}",
            *([f"FLUTTER_BUILD_NUMBER={number}"] if number is not None else []), "build",
            cwd=CLIENT / "ios", stdout=log, stderr=subprocess.STDOUT, timeout=1200)
    run("codesign", "--verify", "--deep", "--strict", APP)
    if number is not None:
        require(app_version(APP) == (number,), "Simulator build number ignored")


@contextmanager
def simulator(model):
    runtimes = json.loads(sim("list", "runtimes", "--json"))["runtimes"]
    ios = [r for r in runtimes if r["isAvailable"] and r["name"].startswith("iOS ")]
    require(ios, "Install an iOS simulator runtime in Xcode first")
    latest = max(ios, key=lambda r: tuple(map(int, r["version"].split("."))))
    device = sim("create", "OnAgents temporary peer test",
                 f"com.apple.CoreSimulator.SimDeviceType.{model}", latest["identifier"])
    print("Testing", model, latest["name"], device, flush=True)
    try:
        sim("boot", device)
        sim("bootstatus", device, timeout=300)
        yield device
    finally:
        subprocess.run(["xcrun", "simctl", "shutdown", device], capture_output=True, timeout=90)
        sim("delete", device)


def temporary_tls(device, root):
    # Only trust this test CA in the new disposable simulator. Do not modify
    # the developer's certificates or relax verification in Safari or the app.
    # Do not inherit a Homebrew profile in the system LibreSSL binary.
    profile = root / "loopback.cnf"
    profile.write_text(
        "[req]\nprompt=no\ndistinguished_name=dn\n[dn]\nCN=127.0.0.1\n"
        "[root]\nbasicConstraints=critical,CA:TRUE,pathlen:0\n"
        "keyUsage=critical,keyCertSign,cRLSign\nsubjectKeyIdentifier=hash\n",
        encoding="ascii",
    )

    def openssl(*args):
        run("openssl", *args, cwd=root, env={**os.environ, "OPENSSL_CONF": str(profile)},
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=30)

    openssl("req", "-config", profile, "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256",
            "-days", "1", "-subj", "/CN=OnAgents Disposable Test CA", "-extensions", "root",
            "-out", "ca.pem", "-keyout", "ca.key")
    openssl("req", "-config", profile, "-new", "-newkey", "rsa:2048", "-nodes", "-sha256",
            "-out", "tls.csr", "-keyout", "tls.key")
    (root / "server.ext").write_text(
        "subjectAltName=IP:127.0.0.1\nextendedKeyUsage=serverAuth\n"
        "basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\n"
        "subjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid:always\n")
    openssl("x509", "-req", "-in", "tls.csr", "-CA", "ca.pem", "-CAkey", "ca.key",
            "-CAcreateserial", "-out", "tls.pem", "-days", "1", "-sha256", "-extfile", "server.ext")
    openssl("x509", "-in", "ca.pem", "-outform", "DER", "-out", "ca.cer")
    sim("keychain", device, "add-root-cert", root / "ca.cer")


@contextmanager
def cluster(host):
    env = {k: v for k, v in os.environ.items() if not k.startswith("ONAGENTS_TEST_")}
    env.update(ONAGENTS_TEST_GROUP_MEMBERS="1", TMPDIR="/private/tmp",
               NO_PROXY="127.0.0.1,localhost,::1", no_proxy="127.0.0.1,localhost,::1")
    with subprocess.Popen([sys.executable, "-B", "account_cluster.py", host],
                          cwd=INTEGRATION, env=env, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        def request(action=None, **params):
            if action:
                print(json.dumps(dict(action=action, **params)), file=proc.stdin, flush=True)
            require(select.select([proc.stdout], [], [], 70)[0], "macOS fixture timed out")
            line = proc.stdout.readline()
            require(line, "macOS fixture stopped unexpectedly")
            return json.loads(line)

        peers = request()

        def desktop(phase):
            run("dart", "--packages=.dart_tool/package_config.json", "ios_peers.dart", phase,
                cwd=INTEGRATION, env=env, input=json.dumps(peers), text=True, timeout=170)
        try:
            desktop("seed")
            yield request, desktop, peers
        finally:
            proc.stdin.close()
            try:
                proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                proc.terminate()
                raise


def wait_for(check, reason, timeout=45):
    limit = time.monotonic() + timeout
    while not check():
        require(time.monotonic() < limit, reason)
        time.sleep(0.25)


def writer_leases(data, *, held):
    # Probe only the existing fs2 sidecars. Never open, create or unlink a
    # database, or keep a lock across an application lifecycle transition.
    directory = data / "Library/Application Support/OnAgents"

    def matches():
        for name in ("workspace", "conversations"):
            with (directory / f"{name}.sqlite3.writer").open("rb") as fd:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    if not held:
                        return False
                else:
                    fcntl.flock(fd, fcntl.LOCK_UN)
                    if held:
                        return False
        return True

    wait_for(matches, "Unexpected desktop-accessible writer lease state", timeout=12)


def pending_turn(data):
    path = data / "Library/Application Support/OnAgents/conversations.sqlite3"
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
        pending = conn.execute("select w.request from chat_waiting w join chat_outbox o "
                               "on o.request=w.request and o.peer=w.peer and o.owner=w.owner "
                               "where o.kind='agent-chat-v1'").fetchall()
        require(len(pending) == 1, "expected exactly one unacknowledged request on disk")
        return pending[0][0]


def lease_ids(data):
    root = data / "Library/Application Support/OnAgents"
    return tuple((root / f"{name}.sqlite3.writer").stat().st_ino
                 for name in ("workspace", "conversations"))


def outgoing_drained(data):
    path = data / "Library/Application Support/OnAgents/conversations.sqlite3"
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True, timeout=3)) as conn:
        return not conn.execute("select exists(select 1 from chat_waiting) "
                                "or exists(select 1 from chat_outbox where kind='agent-chat-v1')").fetchone()[0]


def window_driver(root, device, *, log_name="ipad-window.log"):
    # xcodeproj is the Ruby library included with CocoaPods. Avoid adding
    # targets, signing settings or test schemes to the user's Runner project.
    folder = root / "window"
    folder.mkdir(exist_ok=True)
    shutil.copyfile(INTEGRATION / "ios_window.swift", folder / "ios_window.swift")
    run("ruby", INTEGRATION / "ios_window.rb", cwd=folder)
    command = ["xcodebuild", "-project", "Window.xcodeproj", "-scheme", "Window",
               "-configuration", "Debug", "-sdk", "iphonesimulator", "-destination",
               f"platform=iOS Simulator,id={device}", "-derivedDataPath", folder / "Derived",
               "-jobs", "2", "-parallel-testing-enabled", "NO"]
    log = OUTPUT / log_name
    with log.open("w") as output:
        run(*command, "build-for-testing", cwd=folder, stdout=output,
            stderr=subprocess.STDOUT, timeout=300)

    def gesture(case):
        with log.open("a") as output:
            run(*command, "test-without-building", f"-only-testing:Window/Window/{case}",
                cwd=folder, stdout=output, stderr=subprocess.STDOUT, timeout=95)

    return gesture


def exercise(device, root, host, previous=None, *, tablet=False, native_windows=False,
             nearby=False, remote_models=False, deny_notifications=False, attachments=False):
    automation = window_driver(root, device) if native_windows or deny_notifications else None
    gesture = automation if native_windows else None

    def install(app):
        try:
            sim("install", device, app)
        except subprocess.CalledProcessError as exc:
            raise RuntimeError(f"Simulator installation failed: {exc.stderr[:1100]}") from exc
        actual = Path(sim("get_app_container", device, BUNDLE, "app"))
        require(app_version(actual) == app_version(app), "Installed version mismatch")
        print("Installed simulator build", ".".join(map(str, app_version(actual))), flush=True)

    if previous:
        require(app_version(previous) < app_version(APP), "Expected higher build number")
        run("codesign", "--verify", "--deep", "--strict", previous)
    install(previous or APP)

    def screenshot(name):
        folder = OUTPUT / "ipad" if tablet else OUTPUT
        folder.mkdir(exist_ok=True)
        sim("io", device, "screenshot", folder / f"{name}.png")

    with cluster(host) as (request, desktop, peers):
        config = request("safari", cert=str(root / "tls.pem"), key=str(root / "tls.key"),
                         interrupt_first=True)
        require(config["owner"] == peers["owners"]["A"], "account fixture mismatch")
        expected = {
            "interrupt": ["authorizing"],
            "fresh": ["stale-callback", "denied", "directory", "private"],
            "restore": ["restored", "mention", "goal", "revision", "accepted",
                        "devices", "acp", "manager-denied", "manager-created", "manager-revoked",
                        "renamed", "both-names"],
            "rename-restored": ["hold-reply", "pending-reply", "resumed", "before-cancel",
                                "generating", "cancelled", "before-resend", "lost-receipt"],
            "delivered": ["redelivered", "persisted", "logout"],
            "signed-out": [],
        }
        if attachments:
            config["attachments"] = True
            where = expected["restore"].index("manager-denied")
            expected["restore"][where:where] = [
                "attachments-empty", "attachments-listed", "attachments-cancelled",
                "attachment-text", "attachment-text-cleared", "attachment-image",
                "attachments-revoked",
            ]
        if remote_models:
            config["remoteModels"] = True
            where = expected["restore"].index("manager-denied") + 1
            expected["restore"][where:where] = ["models-denied", "models-resources", "models-revoked"]
        if deny_notifications:
            config["denyNotifications"] = True
            where = expected["restore"].index("accepted") + 1
            expected["restore"][where:where] = ["notifications-default", "notifications-prompt", "notifications-denied"]
        if tablet:
            config["tablet"] = True
            expected["restore"][0:2] = ["restored", "narrow", "mention", "expanded"]
        if gesture:
            expected["restore"].insert(2, "navigation")
            config["nativeWindows"] = True
            expected["delivered"][1:1] = ["reading-full", "reading-narrow", "reading-back"]
        if nearby:
            require(request("disable_live_relay"), "missing offline fixture")
            config["nearby"] = True
            expected = {phase: expected[phase] for phase in ("interrupt", "fresh")}
        for phase, checkpoints in expected.items():
            if phase == "delivered":
                # The responder finishes while the sending app has no process.
                request("release")
                wait_for(lambda: request("chat_queue", host="B") > 0,
                         "desktop did not retain reply for the terminated phone")
                require(request("completed_phone_turn", phone=config["phone"], turn=turn,
                                answer=config["expectedReply"]) == 1, "response did not match the pending turn")
                request("reconnect_phone")
            if phase == "restore" and previous:
                # Install in place. Only the fixture routing information is
                # supplied again. Never seed credentials, database or drafts.
                install(APP)
            documents = Path(sim("get_app_container", device, BUNDLE, "data")) / "tmp"
            documents.mkdir(exist_ok=True)
            status = documents / "status.json"
            lifecycle = documents / "lifecycle.json"
            lifecycle.unlink(missing_ok=True)
            status.unlink(missing_ok=True)
            for ack in documents.glob("ack-*"):
                ack.unlink()
            (documents / "fixture.json").write_text(json.dumps(dict(config, phase=phase)))
            launch = sim("launch", "--terminate-running-process", device, BUNDLE)
            pid = int(launch.rsplit(":", 1)[1])

            def await_state(state):
                timeout = time.monotonic() + 18
                while time.monotonic() < timeout:
                    if lifecycle.exists() and json.loads(lifecycle.read_text()) == dict(state=state, pid=pid):
                        return
                    time.sleep(0.2)
                raise RuntimeError(f"Expected {state} in the original process")

            last, seen = None, []
            limit = time.monotonic() + 140
            try:
                while True:
                    require(time.monotonic() < limit, f"stalled in {phase} / {last}")
                    time.sleep(0.2)
                    if not status.exists():
                        continue
                    value = json.loads(status.read_text())
                    event, stage = value["event"], value["stage"]
                    if last == (event, stage):
                        continue
                    last = event, stage
                    print(phase, event, stage, flush=True)
                    limit = time.monotonic() + 140
                    if event == "failed":
                        raise RuntimeError(f"test failed: {value}")
                    if event == "done":
                        require(seen == checkpoints, "incomplete device scenario")
                        break
                    if event != "checkpoint":
                        continue
                    seen.append(stage)
                    require(seen == checkpoints[:len(seen)], "unexpected device checkpoint")
                    if stage == "authorizing":
                        while not request("safari_status")["interrupted"]:
                            require(time.monotonic() < limit, "Safari did not open")
                            time.sleep(0.3)
                        # Terminate this isolated test app with an open listener.
                        break
                    screenshot(stage)
                    if stage == "stale-callback":
                        counters = request("safari_status")
                        require(counters["rejected_old"] == 1 and counters["exchanged"] == 0,
                                "old callback should fail with a new PKCE verifier")
                    if stage == "denied":
                        counters = request("safari_status")
                        require(counters["denied"] == 1 and counters["exchanged"] == 0,
                                "denial was not handled")
                    if stage == "directory":
                        config["phone"] = peers["phone"] = value["phone"]
                    if stage in ("private", "restored"):
                        require(request("inferences", host="B") == 1 and
                                request("inferences", host="A") == 0,
                                "wrong private execution count or unsent draft was transmitted")
                    if stage == "narrow":
                        width = value["contentWidth"]
                        require(tablet and value["width"] >= 795 and
                                (width < 600 if gesture else width == 390),
                                "iPad content width mismatch")
                        mode = "system window" if gesture else "content"
                        print(f"PASS  iPad {mode} {value['width']} → {width}, draft preserved")
                    if stage.startswith("reading-"):
                        require(value["pixels"] == value["width"] * value["dpr"],
                                "physical width mismatch")
                        print(f"PASS  {stage}: {value['width']}pt, {value['pixels']}px, "
                              f"anchor {value['offset']}pt")
                    if gesture:
                        if stage in ("restored", "reading-full"):
                            gesture("testNarrow")
                        if stage in ("mention", "reading-narrow"):
                            gesture("testExpand")
                        if stage == "narrow":
                            print(f"Navigation button starts at {value['buttonTop']}pt")
                            gesture("testOpenNavigation")
                    if stage == "mention":
                        require(request("inferences", host="B") == 2 and
                                request("inferences", host="A") == 0, "wrong member replied")
                    if stage == "goal":
                        peers["thread"] = value["thread"]
                        desktop("revise")
                    if stage == "accepted":
                        desktop("verify")
                    if stage in ("hold-reply", "before-cancel", "before-resend"):
                        before = request("inferences", host="B")
                        writer_leases(documents.parent, held=True)
                        if stage == "before-resend":
                            # Use the target Host's committed row as the cut
                            # point. Background sync must not consume the fault.
                            wait_for(lambda: outgoing_drained(documents.parent), "stop not acknowledged")
                            request("interrupt_next_receipt", phone_only=True, phone=config["phone"])
                        request("hold")
                    if stage in ("generating", "lost-receipt"):
                        wait_for(lambda: request("inferences", host="B") == before + 1,
                                 "expected exactly one remote execution")
                    if stage == "cancelled":
                        request("release")
                    if stage == "lost-receipt":
                        wait_for(lambda: request("delivery_interrupted"), "receipt remained connected")
                        turn = pending_turn(documents.parent)
                        config["expectedReply"] = f"B · 第 {before + 1} 次回复"
                        require(seen == checkpoints, "missing cancellation step")
                        break
                    if stage == "redelivered":
                        wait_for(lambda: request("delivery_recovered") and
                                 request("chat_queue", host="B") == 0 and
                                 outgoing_drained(documents.parent), "receipts did not drain")
                        require(request("inferences", host="B") == before + 1,
                                "delivery retry repeated model execution")
                        print("PASS  cancellation, lost receipt, original phone restart, queues drained")
                    if stage == "pending-reply":
                        while request("inferences", host="B") == before:
                            require(time.monotonic() < limit, "second private inference unavailable")
                            time.sleep(0.2)
                        require(request("inferences", host="B") == before + 1, "extra inference")
                        inodes = lease_ids(documents.parent)
                        sim("launch", device, "com.apple.Preferences")
                        await_state("paused")
                        paused = time.monotonic()
                        writer_leases(documents.parent, held=False)
                        request("release")
                        desktop("away")
                        # Remain unreachable for longer than the 50s presence TTL.
                        time.sleep(max(0, 52 - (time.monotonic() - paused)))
                        writer_leases(documents.parent, held=False)
                        resumed = sim("launch", device, BUNDLE)
                        require(resumed == launch, "app restarted instead of resuming")
                        await_state("resumed")
                    if stage == "resumed":
                        writer_leases(documents.parent, held=True)
                        require(inodes == lease_ids(documents.parent), "writer sidecars replaced")
                        desktop("back")
                        require(request("inferences", host="B") == before + 1,
                                "foreground repeated the inference")
                        print("PASS  both writer leases released for background and reacquired, "
                              "same process, 52s offline, exactly one reply")
                    if stage == "restored" and previous:
                        require(request("safari_status")["exchanged"] == 1, "unexpected reauthentication")
                        print("PASS  in-place upgrade preserved identity, Keychain, history and draft")
                    if stage in ("attachments-empty", "attachment-text",
                                 "attachment-text-cleared", "attachment-image"):
                        desktop(stage)
                    if stage in ("attachments-listed", "attachments-cancelled"):
                        request("resume_partition", enabled=stage == "attachments-listed")
                    if stage == "attachments-revoked":
                        print("PASS  preview cancellation and retry, text and image, "
                              "live withdrawal and source revocation without Harness grants")
                    if stage in ("manager-denied", "manager-created", "renamed"):
                        desktop(stage)
                    if stage == "notifications-prompt":
                        require(deny_notifications and automation is not None, "Unexpected notification request")
                        automation("testDenyNotifications")
                    if stage == "notifications-denied":
                        print("PASS  SpringBoard permission denied; settings remain available with notifications off")
                    if stage == "notifications-default":
                        print("PASS  native notifications still undetermined and off after chat, goal and relaunch")
                    if stage in ("models-denied", "models-resources"):
                        if stage == "models-resources":
                            for key in ("calls", "input", "output", "missing"):
                                require(type(value[key]) is int and value[key] >= 0, "invalid account usage")
                                peers[key] = value[key]
                            print("Measured model usage", value["width"], "pt", value["calls"], "calls",
                                  value["input"], "in", value["output"], "out", value["missing"], "unknown")
                        desktop(stage)
                    if stage == "models-revoked":
                        print("PASS  revoked model metrics cleared, independent Harness grant retained")
                    if stage == "manager-revoked":
                        print("PASS  iOS management directory cleared on revocation")
                    (documents / f"ack-{stage}").touch()
            except Exception:
                print("Fixture counts", request("safari_status"), flush=True)
                screenshot("failure")
                raise
            finally:
                subprocess.run(["xcrun", "simctl", "terminate", device, BUNDLE],
                               capture_output=True, timeout=45)
        if nearby:
            require(request("inferences", host="B") == 1 and request("inferences", host="A") == 0,
                    "message should execute once and only on the chosen Mac")
            print("PASS  iPhone simulator discovered the selected Mac using Bonjour. "
                  "Signed local probes, message, reply and delivery receipt; all test relay connections disabled.")
            return
        for host_id in ("A", "B"):
            request("offline", host=host_id)
            request("expire_desktop", host=host_id)
            request("online", host=host_id)
            wait_for(lambda: request("desktop_refreshed", host=host_id),
                     "phone logout invalidated the desktop credentials")
        print("PASS  both desktop accounts renewed after phone logout and host restart")
        counts = request("safari_status")
        require(counts == dict(interrupted=1, rejected_old=1, denied=1, issued=1,
                               exchanged=1, logged_out=1),
                f"unexpected Safari flow: {counts}")
        audit = request("account_audit")
        # The directory observes only device publications and opaque live frames.
        # Check message kinds at the two endpoints above, never at the relay.
        require(not audit["violations"] and audit["frames"] > 0 and audit["rows"] == 0
                and set(audit["observed"]) == {"device", "sealed live frame"},
                f"unexpected account activity: {audit}")
        print("PASS  Safari termination, old callback rejection, denial, fresh PKCE, Keychain restore/logout, DM, draft, mention, "
              "goal, revision, acceptance, ACP v1/v2, both names after restart. Loopback fixtures.", counts, audit)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", default="iPhone-17", help="simctl device type suffix")
    parser.add_argument("--accessibility", action="store_true",
                        help="inspect duplicate device controls in the iOS accessibility tree only")
    parser.add_argument("--accessibility-audit", action="store_true",
                        help="run iOS settings audits at enlarged type, dark mode and higher contrast")
    parser.add_argument("--host", type=Path, help="path to a local macOS onagents-host")
    parser.add_argument("--upgrade", action="store_true",
                        help="install two sequential test builds, with no uninstall or data reset")
    parser.add_argument("--native-windows", action="store_true",
                        help="drag an iPadOS window with XCUITest and check the reading position")
    parser.add_argument("--nearby", action="store_true",
                        help="only local Mac discovery, identity and delivery with relay unavailable")
    parser.add_argument("--attachments", action="store_true",
                        help="preview and revoke Mac attachments without granting management")
    parser.add_argument("--remote-models", action="store_true",
                        help="exercise separate model read grants, resource usage and revocation")
    parser.add_argument("--deny-notifications", action="store_true",
                        help="verify opt-in and refuse the test app notification prompt via XCUITest")
    args = parser.parse_args()
    if args.nearby and (args.remote_models or args.deny_notifications or args.attachments):
        parser.error("Device settings checks require the full account scenario")
    if args.native_windows and args.model != "iPad-Pro-11-inch-M4-8GB":
        parser.error("--native-windows requires --model iPad-Pro-11-inch-M4-8GB")
    require(sys.platform == "darwin" and shutil.which("dart"), "Requires macOS and Flutter")
    if args.accessibility or args.accessibility_audit:
        if any((args.host, args.upgrade, args.native_windows, args.nearby, args.attachments,
                args.remote_models, args.deny_notifications)):
            parser.error("--accessibility is a standalone, offline scenario")
        OUTPUT.mkdir(parents=True, exist_ok=True)
        build()
        with tempfile.TemporaryDirectory(dir="/private/tmp") as temp, simulator(args.model) as device:
            sim("install", device, APP)
            folder = Path(sim("get_app_container", device, BUNDLE, "data")) / "tmp"
            folder.mkdir(exist_ok=True)
            (folder / "fixture.json").write_text(json.dumps({"accessibility": True}))
            inspect = window_driver(Path(temp), device, log_name="accessibility.log")
            if args.accessibility_audit:
                for key, value in (("appearance", "dark"), ("increase_contrast", "enabled"),
                                   ("content_size", "accessibility-medium")):
                    sim("ui", device, key, value)
                    actual = sim("ui", device, key)
                    print(f"Simulator {key}: {actual}", flush=True)
                    require(actual == value, f"Unexpected {key}: {actual}")
            sim("launch", device, BUNDLE)
            case = "testDeviceAccessibility"
            if args.accessibility_audit:
                case = "testSettingsAudit"
                status = folder / "status.json"
                # Flutter can receive the contrast event after its initial frame.
                def display_ready():
                    if not status.exists():
                        return False
                    display = json.loads(status.read_text())
                    if display["event"] != "display":
                        return False
                    return display["dark"] and display["contrast"] and display["size"] > 16

                wait_for(display_ready, "Flutter did not receive the requested iOS display settings")
                print("Flutter display:", json.loads(status.read_text()), flush=True)
            inspect(case)
            result = (OUTPUT / "accessibility.log").read_text()
            require(case in result and "Executed 1 test, with 0 failures" in result,
                    "Missing passing iOS accessibility tree test")
            print("PASS  iOS accessibility tree: distinct device buttons in reading order")
        return
    triple = "aarch64" if platform.machine() == "arm64" else "x86_64"
    host = (args.host or ROOT / f"target/{triple}-apple-darwin/debug/onagents-host").resolve(strict=True)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir="/private/tmp") as temp:
        root = Path(temp)
        build()
        previous = None
        if args.upgrade:
            previous = root / "Previous.app"
            run("ditto", APP, previous)
            build(number=app_version(previous)[0] + 1)
        with simulator(args.model) as device:
            temporary_tls(device, root)
            exercise(device, root, host, previous, tablet=args.model.startswith("iPad"),
                     native_windows=args.native_windows, nearby=args.nearby,
                     remote_models=args.remote_models, deny_notifications=args.deny_notifications,
                     attachments=args.attachments)


if __name__ == "__main__":
    main()
