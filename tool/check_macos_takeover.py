#!/usr/bin/env python3
"""python3 -B tool/check_macos_takeover.py /path/to/Debug/OnAgents.app [mobile.a]

Run only with local Debug products and the checkout's Flutter package configs.
The signed copy keeps the packaged Host unchanged. The Dart probe launches the
real workspace and submits through its live controller. No browser or UI driver.
"""
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests/integration"
CLIENT = ROOT / "apps/client"
sys.path.insert(0, str(TESTS))
from account_fixture import AccountFixture
from inference_fixture import InferenceFixture


def build(source, archive, work, identifier):
    app = work / "Takeover.app"
    subprocess.run(["ditto", source, app], check=True)
    info = app / "Contents/Info.plist"
    metadata = plistlib.loads(info.read_bytes())
    metadata["CFBundleIdentifier"] = identifier
    metadata["CFBundleName"] = "OnAgents isolated review"
    metadata.pop("CFBundleURLTypes", None)
    info.write_bytes(plistlib.dumps(metadata))
    permissions = plistlib.loads((CLIENT / "macos/Runner/DebugProfile.entitlements").read_bytes())
    if not permissions.get("com.apple.security.app-sandbox"):
        raise RuntimeError("App sandbox required")
    ent = work / "probe.plist"
    ent.write_bytes(plistlib.dumps(permissions))
    # The only extra Cocoa handler closes our own test window via AppKit.
    swift = work / "Close.swift"
    swift.write_text(
        """
import Cocoa
import FlutterMacOS
func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {
  let channel = FlutterMethodChannel(name:"local.takeover.window",
    binaryMessenger:registry.registrar(forPlugin:"TakeoverProbe").messenger)
  channel.setMethodCallHandler { call, result in
    let windows = NSApp.windows.compactMap { $0 as? MainFlutterWindow }
    guard let window=windows.first, windows.count == 1 else { exit(14) }
    if call.method == "close" {
      guard window.isVisible else { exit(15) }
      result(nil)
      DispatchQueue.main.async { window.performClose(nil) }
    } else {
      result(FlutterMethodNotImplemented)
    }
  }
}
"""
    )
    binary = app / "Contents/MacOS/OnAgents"
    binary.unlink()
    subprocess.run(
        [
            "xcrun",
            "swiftc",
            "-module-name",
            "OnAgents",
            "-target",
            f"{os.uname().machine}-apple-macosx12.0",
            "-F",
            CLIENT / "build/macos/Build/Products/Debug",
            "-framework",
            "FlutterMacOS",
            "-Xlinker",
            "-rpath",
            "-Xlinker",
            "@executable_path/../Frameworks",
            CLIENT / "macos/Runner/AppDelegate.swift",
            CLIENT / "macos/Runner/MainFlutterWindow.swift",
            CLIENT / "apple/GitHubURL.swift",
            swift,
            "-o",
            binary,
        ],
        check=True,
    )
    config = (CLIENT / "macos/Flutter/ephemeral/Flutter-Generated.xcconfig").read_text()
    root = Path(
        next(
            line.split("=", 1)[1]
            for line in config.splitlines()
            if line.startswith("FLUTTER_ROOT=")
        )
    )
    cache = root / "bin/cache"
    dart = cache / "dart-sdk/bin"
    framework = app / "Contents/Frameworks/App.framework"
    kernel = framework / "Resources/flutter_assets/kernel_blob.bin"
    kernel.unlink()
    subprocess.run(
        [
            dart / "dartaotruntime",
            dart / "snapshots/frontend_server_aot.dart.snapshot",
            "--sdk-root",
            str(cache / "artifacts/engine/common/flutter_patched_sdk") + "/",
            "--target=flutter",
            "--no-print-incremental-dependencies",
            "--packages",
            CLIENT / ".dart_tool/package_config.json",
            "--output-dill",
            kernel,
            TESTS / "macos_takeover.dart",
        ],
        check=True,
        cwd=work,
    )
    subprocess.run(["codesign", "-fs", "-", framework], check=True)
    subprocess.run(["codesign", "-fs", "-", "--entitlements", ent, app], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    mobile = work / "foreground"
    subprocess.run(
        [
            "cc",
            "-std=c11",
            "-pthread",
            "-I",
            ROOT / "crates/mobile/include",
            TESTS / "foreground.c",
            archive,
            "-framework",
            "Security",
            "-framework",
            "CoreFoundation",
            "-framework",
            "SystemConfiguration",
            "-liconv",
            "-o",
            mobile,
        ],
        check=True,
    )
    return binary, mobile, dart / "dart"


def main():
    source = Path(sys.argv[1]).resolve(strict=True)
    mobile = Path(
        sys.argv[2] if len(sys.argv) > 2 else ROOT / "target/debug/libonagents_mobile.a"
    ).resolve(strict=True)
    identifier = "local.takeover.test" + uuid.uuid4().hex[:10]
    container = Path.home() / "Library/Containers" / identifier
    if container.exists():
        raise RuntimeError("container already exists")
    home = container / "Data"
    with tempfile.TemporaryDirectory(dir="/private/tmp") as tmp:
        work = Path(tmp)
        binary, adapter, dart = build(source, mobile, work, identifier)
        runner = binary.parent / "onagents-host"
        if runner.read_bytes() != (source / "Contents/MacOS/onagents-host").read_bytes():
            raise RuntimeError("packaged Host changed")
        swift = work / "window.swift"
        swift.write_text(
            """
import Foundation
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows=CGWindowListCopyWindowInfo(.optionAll,kCGNullWindowID) as! [[String:Any]]
for w in windows where w[kCGWindowOwnerPID as String] as? Int == pid && w[kCGWindowLayer as String] as? Int == 0 {
    print(w[kCGWindowNumber as String] as! Int)
}
"""
        )
        probe = work / "window"
        subprocess.run(["xcrun", "swiftc", swift, "-o", probe], check=True)
        env = {"PATH": "/usr/bin:/bin", "HOME": tmp, "TMPDIR": tmp, "CFFIXED_USER_HOME": tmp}
        phone = work / "phone"
        phone.mkdir(mode=0o700)
        endpoint = home / ".local/share/onagents/host.sock"
        if len(os.fsencode(endpoint)) > 103:
            endpoint = home / ".onagents/host"

        def host_pid():
            if not endpoint.is_socket():
                return None
            pids = subprocess.run(
                ["lsof", "-nP", "-t", endpoint], capture_output=True, text=True
            ).stdout.split()
            for pid in pids:
                cmd = subprocess.run(
                    ["ps", "-p", pid, "-o", "command="], capture_output=True, text=True
                )
                if cmd.stdout.strip() == str(runner):
                    return int(pid)

        def launch():
            return subprocess.Popen(
                [binary], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )

        def window():
            ids = subprocess.check_output([probe, str(ui.pid)], text=True).splitlines()
            if len(ids) > 1:
                raise RuntimeError("duplicate macOS window")
            return ids[0] if ids else None

        with AccountFixture() as fixture, InferenceFixture() as model:
            settings = fixture.sign_in(work / "reviewer", "shared")
            owner = json.loads(settings.read_bytes())["user_id"]
            peer = subprocess.Popen(
                [
                    dart,
                    "--packages=.dart_tool/package_config.json",
                    "macos_takeover_mobile.dart",
                    phone,
                    settings,
                    adapter,
                ],
                cwd=TESTS,
                env=env,
                start_new_session=True,
            )
            ui = None

            def wait(label, probe, seconds=90):
                limit = time.monotonic() + seconds
                while time.monotonic() < limit:
                    if peer.poll() is not None:
                        raise RuntimeError("reviewer exited before " + label)
                    if ui is not None and ui.poll() is not None:
                        raise RuntimeError("window exited before " + label)
                    value = probe()
                    if value:
                        return value
                    time.sleep(0.2)
                raise TimeoutError(label)

            try:
                wait("mobile sign-in", lambda: (phone / "controller").is_file())
                cfg = dict(
                    owner=owner, controller=(phone / "controller").read_text(), phase="launch"
                )
                ui = launch()
                first = wait("desktop window", window)
                profile = json.loads(fixture.sign_in(home, "shared").read_text())
                config = home / ".config/onagents/supabase.json"
                config.parent.mkdir(parents=True, exist_ok=True)
                config.write_text(json.dumps({k: profile[k] for k in ["supabase_url", "anon_key"]}))
                model.configure(home, "A")
                model.release.clear()
                model.hold_next = True
                marker = home / "takeover.json"
                staged = marker.with_suffix(".tmp")
                staged.write_text(json.dumps(cfg))
                staged.replace(marker)
                host = wait("private Host", host_pid)
                wait("mobile confirms agents", lambda: (phone / "published").exists())
                (home / "published").touch()
                wait("goal started", lambda: (home / "started").is_file())
                wait("held inference", lambda: model.count("A") == 1)
                wait("active goal visible on mobile", lambda: (phone / "active").is_file())
                if (home / "started").read_text() != (phone / "active").read_text():
                    raise RuntimeError("wrong goal selected")
                print(
                    "PASS  active goal, desktop UI",
                    ui.pid,
                    "window",
                    first,
                    "Host",
                    host,
                    flush=True,
                )
                (home / "close").touch()
                if ui.wait(timeout=15) != 0 or window() is not None or host_pid() != host:
                    raise RuntimeError("last window did not close independently")
                print(
                    "PASS  Cocoa window closed, UI exited and Host survived held inference",
                    flush=True,
                )
                ui = None
                (phone / "closed").touch()
                model.release.set()
                wait("acceptance on mobile", lambda: (phone / "accepted").is_file(), 140)
                if host_pid() != host:
                    raise RuntimeError("Host changed while hidden")
                calls = model.count("A")
                print(
                    "PASS  mobile ABI completed acceptance and retry after re-enter, total model calls",
                    calls,
                    flush=True,
                )
                marker.write_text(json.dumps(dict(cfg, phase="reopened")))
                ui = launch()
                second = wait("reopened window", window)
                wait("unique visible result", lambda: (home / "verified").is_file(), 90)
                if host_pid() != host or model.count("A") != calls or calls != 3:
                    raise RuntimeError("unexpected extra model work or replacement Host")
                (phone / "done").touch()
                if peer.wait(timeout=15) != 0:
                    raise RuntimeError("reviewer cleanup failed")
                print(
                    "PASS  UI",
                    ui.pid,
                    "window",
                    second,
                    "Host",
                    host,
                    "one edition and one approval, no rerun",
                    flush=True,
                )
            finally:
                model.release.set()
                if ui and ui.poll() is None:
                    ui.kill()
                    ui.wait()
                if peer.poll() is None:
                    os.killpg(peer.pid, signal.SIGKILL)
                    peer.wait()
                pid = host_pid()
                if pid:
                    os.kill(pid, signal.SIGTERM)
                    limit = time.monotonic() + 10
                    while host_pid() and time.monotonic() < limit:
                        time.sleep(0.2)
                    if host_pid():
                        raise RuntimeError("test Host did not exit")
                if container.exists():
                    shutil.rmtree(container)


if __name__ == "__main__":
    main()
