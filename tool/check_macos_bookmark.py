"""Test an explicit native directory choice and one-use Host approval on macOS.

Run flutter pub get in tests/integration, build onagents-host, then pass its
path. --manual waits for the user to choose only the generated test directory.
The automated driver never requests Accessibility, reads other applications,
sends global input, captures the screen or changes system permissions.
"""
import argparse
import base64
import json
import os
from pathlib import Path
import plistlib
import pwd
import secrets
import select
import shutil
import signal
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests/integration"
RUNNER = ROOT / "apps/client/macos/Runner"
sys.path.insert(0, str(TESTS))
from inference_fixture import InferenceFixture


def require(ok, msg):
    if not ok:
        raise RuntimeError(msg)


def event(process, expected, seconds=20):
    require(select.select([process.stdout], [], [], seconds)[0], f"Timeout awaiting {expected}.")
    row = process.stdout.readline(32768)
    require(row, f"Test app exited before {expected}.")
    result = json.loads(row)
    require(result.get("event") == expected, f"Expected {expected}, received {result.get('event')}.")
    return result


def send(process, op):
    process.stdin.write((op + "\n").encode())
    process.stdin.flush()


def inspect_sig(path, keys):
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", path], check=True)
    raw = subprocess.check_output(["/usr/bin/codesign", "--display", "--entitlements", "-", "--xml", path],
                                  stderr=subprocess.DEVNULL)
    grants = plistlib.loads(raw)
    require(set(k for k, v in grants.items() if v is True) == set(keys), "Unexpected sandbox entitlements.")


def run(host, dart, manual, direct, file_only):
    require(sys.platform == "darwin", "macOS required.")
    nonce = secrets.token_hex(8)
    identifier = "local.onagents.bookmark" + nonce
    container = Path(pwd.getpwuid(os.getuid()).pw_dir) / "Library/Containers" / identifier
    require(not os.path.lexists(container), "Refusing to reuse an existing sandbox container.")
    with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="oa-bookmark-") as raw, InferenceFixture() as model:
        tmp = Path(raw)
        home, selected, sibling = tmp / "home", tmp / ("Selected-" + nonce), tmp / ("Sibling-" + nonce)
        for folder in (home, selected, sibling):
            folder.mkdir(mode=0o700)
        original = f"synthetic-{nonce}\n"
        unselected = "not the approved file\n" if file_only else original
        (selected / "source.txt").write_text(unselected)
        target = selected / ("A-" + nonce + ".txt") if file_only else selected
        if file_only:
            target.write_text(original)
        (sibling / "source.txt").write_text("sibling fixture\n")
        (selected / "link.txt").symlink_to(sibling / "source.txt")
        env = dict(HOME=str(home), CFFIXED_USER_HOME=str(home), PATH="/usr/bin:/bin",
                   TMPDIR=str(tmp), NO_PROXY="127.0.0.1,localhost,::1", no_proxy="127.0.0.1,localhost,::1")
        app = tmp / "BookmarkPanel.app"
        binary = app / "Contents/MacOS/BookmarkPanel"
        helper = app / "Contents/Helpers/BookmarkHost"
        for folder in (binary.parent, helper.parent):
            folder.mkdir(parents=True, mode=0o700)
        info = dict(CFBundleIdentifier=identifier, CFBundleExecutable=binary.name, CFBundlePackageType="APPL",
                    CFBundleName="OnAgents temporary folder test", CFBundleVersion="1", LSUIElement=True)
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        def compile_swift(source, out):
            subprocess.run(["/usr/bin/xcrun", "swiftc", "-module-cache-path", home / "swift-cache",
                            TESTS / source, "-o", out], env=env, check=True, timeout=90)
        compile_swift("macos_bookmark_panel.swift", binary)
        if not manual and not direct:
            compile_swift("macos_bookmark_press.swift", tmp / "press")
        shutil.copy2(host, helper)
        for code, ent in ((helper, "Harness"), (app, "Release")):
            subprocess.run(["/usr/bin/codesign", "--force", "-s", "-", "--entitlements",
                            RUNNER / (ent + ".entitlements"), code], check=True, env=env)
        inspect_sig(helper, ["com.apple.security.app-sandbox", "com.apple.security.inherit"])
        inspect_sig(app, ["com.apple.security.app-sandbox", "com.apple.security.network.client",
                          "com.apple.security.network.server", "com.apple.security.files.user-selected.read-write"])
        print("PASS signed test app and separate sandbox-inheriting Host", flush=True)
        proc = subprocess.Popen([binary, selected, nonce, "file" if file_only else "directory"], cwd=tmp, env=env, stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, bufsize=0, start_new_session=True)
        try:
            ready = event(proc, "ready")
            data = Path(ready["home"])
            require(ready["id"] == identifier and data == container / "Data", "Unexpected sandbox home.")
            if not direct:
                require(not ready["locked"], "This desktop is locked. Run --direct here or use an unlocked test desktop.")
            model.configure(data, "bookmark")
            send(proc, "start")
            child = event(proc, "host")["pid"]
            require(child > 1 and child != proc.pid, "Expected a separate Host.")
            endpoint = data / ".local/share/onagents/host.sock"
            if len(os.fsencode(endpoint)) > 103:
                endpoint = data / ".onagents/host"
            def driver(stage, grant="", path=selected):
                subprocess.run([dart, "--packages=.dart_tool/package_config.json", "macos_bookmark.dart",
                                stage, endpoint, path, nonce, model.url], input=(grant + "\n").encode(),
                               cwd=TESTS, env=env, check=True, timeout=65)
            driver("before")
            picked = selected
            if direct:
                # Known-data interoperability fixture: the unsandboxed test
                # orchestrator owns this newly created directory. The receiving
                # app and its Host retain the real production sandbox.
                program = ('import Foundation; let path = CommandLine.arguments[1]; '
                           'let url = URL(fileURLWithPath: path, isDirectory: CommandLine.arguments[2] == "directory"); '
                           'let bytes = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil); '
                           'print(bytes.base64EncodedString())')
                grant = subprocess.check_output(["/usr/bin/xcrun", "swift", "-module-cache-path", home / "swift-cache",
                                                 "-e", program, target, "file" if file_only else "directory"], text=True, env=env, timeout=45).strip()
                print("Using an Apple bookmark issued by the owner of the synthetic fixture", flush=True)
            else:
                # Ask LaunchServices to foreground just this unique test app.
                subprocess.run(["/usr/bin/open", "-a", app], check=True, env=env, timeout=10)
                send(proc, "panel")
                panel = event(proc, "panel")
                require(panel["visible"] and panel["target"] and panel["sheet"],
                        "Native sheet is not displaying the test directory.")
                print("PASS real NSOpenPanel is showing the exact synthetic directory", flush=True)
                require(not panel["locked"], "This desktop is locked. Rerun the picker on an unlocked test desktop.")
                if manual:
                    print("Choose only the generated item", target, flush=True)
                else:
                    subprocess.run([tmp / "press", str(proc.pid), nonce, str(panel["window"]), str(panel["parent"]),
                                    "file" if file_only else "directory"],
                                   check=True, env=env, timeout=20)
                returned = event(proc, "bookmark", 120 if manual else 15)
                choice = Path(returned["path"])
                require(choice.resolve(strict=True) == target, "Unexpected selection returned by panel.")
                picked = choice.parent if file_only else choice
                grant = returned.pop("data")
            driver("file" if file_only else "after", grant, picked)
            send(proc, "restart")
            next_pid = event(proc, "host")["pid"]
            require(next_pid != child and next_pid != proc.pid, "Host was not replaced after restart.")
            driver("restart-file" if file_only else "restart", path=picked)
            raw_grant = base64.b64decode(grant, validate=True)
            for artifact in (data / ".local/share/onagents").rglob("*"):
                if artifact.is_file() and not artifact.is_symlink():
                    stored = artifact.read_bytes()
                    require(raw_grant not in stored and grant.encode() not in stored,
                            "Test Host persisted the transient bookmark.")
            print("PASS restarted Host lacks directory access; no raw or encoded grant in synthetic files", flush=True)
            require((sibling / "source.txt").read_text() == "sibling fixture\n", "Sibling changed.")
            if file_only:
                require(target.read_text() == original and (selected / "source.txt").read_text() == unselected,
                        "Read-only selection modified a file.")
            require(model.count("bookmark") == 1 and all(original.strip() not in text
                    for text in model.last_texts("bookmark")), "Directory content reached inference.")
            print("PASS external sibling intact; one synthetic model setup call, no file text sent", flush=True)
        finally:
            if proc.poll() is None:
                try:
                    send(proc, "quit")
                    proc.wait(timeout=6)
                except (OSError, subprocess.TimeoutExpired):
                    # Signal only the new process group created for this fixture.
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait(timeout=5)
            if container.is_dir() and not container.is_symlink():
                shutil.rmtree(container)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("--dart", type=Path, default=shutil.which("dart"))
    parser.add_argument("--file", action="store_true", help="Approve a single file without granting its parent.")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--manual", action="store_true")
    modes.add_argument("--direct", action="store_true", help="Test Foundation-to-Host transfer without a picker.")
    args = parser.parse_args()
    require(args.dart, "Dart executable unavailable.")
    try:
        run(args.host.resolve(strict=True), Path(args.dart).resolve(strict=True), args.manual, args.direct, args.file)
    except (RuntimeError, OSError, subprocess.SubprocessError) as exc:
        parser.exit(1, f"Bookmark check incomplete: {exc}\n")
