"""Exercise the installed production APK on a selected, disposable Android emulator.

Stops and relaunches the application. Use --check-login before signing in.
Workspace tests use an existing GitHub session. Never clears application data.
"""

import argparse
import os
import re
import secrets
import subprocess
import time
import xml.etree.ElementTree as ET

PACKAGE = "dev.looopmax.onagents"
SERVICE = f"{PACKAGE}:harness"
COMPONENT = f"{PACKAGE}/.MainActivity"
SERIAL = os.environ.get("ANDROID_SERIAL", "")
LEASE = f"/data/data/{PACKAGE}/no_backup/workspace.sqlite3.writer"
DUMP = f"/data/local/tmp/onagents-{secrets.token_hex(8)}.xml"
LOGIN = "使用 GitHub 登录"
READY = "本机 Harness · 已就绪"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def shell(command: str) -> str:
    return subprocess.check_output(
        ["adb", "-s", SERIAL, "shell", command], text=True, timeout=90
    ).strip()


def screen(label: str, *alternatives: str) -> dict[str, str]:
    # Read the same accessible controls as a user. Do not add a test channel
    # or a privileged command to the production application.
    until = time.monotonic() + 90
    while time.monotonic() < until:
        xml = shell(f"uiautomator dump {DUMP} >/dev/null && cat {DUMP}; rm -f {DUMP}")
        if not xml.startswith("<?xml"):
            continue
        nodes = ET.fromstring(xml).iter("node")
        controls = {
            (node.get("content-desc") or node.get("text") or "").strip(): node.get("bounds")
            for node in nodes if node.get("package") == PACKAGE
        }
        if any(item in controls for item in (label, *alternatives)):
            return controls
    raise SystemExit(f"Expected one of these visible controls: {(label, *alternatives)}")


def tap(controls: dict[str, str], label: str) -> None:
    require(label in controls, f"Missing control: {label}")
    left, top, right, bottom = map(int, re.findall(r"\d+", controls[label]))
    shell(f"input tap {(left + right) // 2} {(top + bottom) // 2}")


def launch(recreate: bool = False, expected: str | None = None) -> None:
    # NEW_TASK | CLEAR_TASK explicitly replaces the Activity and FlutterEngine.
    flags = "-f 0x10008000" if recreate else ""
    result = shell(f"am start -W {flags} -a android.intent.action.MAIN "
                   f"-c android.intent.category.LAUNCHER -n {COMPONENT}")
    if "Status: timeout" in result:
        # On a software-only emulator am may time out just before the first
        # frame. Require the actual UI instead of retrying the launch.
        print("Android launch wait timed out, checking the live workspace", flush=True)
        if expected:
            screen(expected)
    else:
        require("Status: ok" in result, f"Launch failed: {result}")


def open_tasks(expected: str = "停止本机服务") -> dict[str, str]:
    """Cold starts now show the workspace, including on Activity recreation."""
    controls = screen(expected, "打开导航", "任务与记录", LOGIN)
    require(LOGIN not in controls, "Sign in with GitHub first or run --check-login")
    if expected in controls:
        return controls
    if "任务与记录" not in controls:
        tap(controls, "打开导航")
        controls = screen("任务与记录")
    tap(controls, "任务与记录")
    return screen(expected)


def check_login() -> None:
    controls = screen(READY, "打开导航", "任务与记录")
    require(READY in controls and LOGIN in controls, "Expected a signed-out GitHub login page")
    require(not any(word in label for label in controls for word in
                    ("邮箱", "密码", "验证码", "检查 GitHub", "Supabase", "刷新令牌")),
            "The sign-in page exposed another login method or configuration")
    client = identity()
    service = harness_pid(client[0])
    writer(client[0], True)
    print("PASS  GitHub login and ready Harness in separate processes", client, service, flush=True)
    # Resolve a public, non-secret denial URI through Android. Do not specify
    # the Activity: a broken manifest filter must fail this check.
    result = shell("am start -W -a android.intent.action.VIEW "
                   "-c android.intent.category.BROWSABLE "
                   f"-d '{PACKAGE}://auth/callback?error=access_denied' -p {PACKAGE}")
    require("Status: ok" in result, "Android did not resolve the GitHub return URL")
    require(LOGIN in screen(READY) and identity() == client,
            "An unsolicited return signed the user in or replaced the Activity")
    shell("input keyevent KEYCODE_HOME")
    writer(client[0], False)
    launch(expected=LOGIN)
    require(LOGIN in screen(READY) and identity() == client, "Login was lost on resume")
    writer(client[0], True)
    print("PASS  GitHub return intent, singleton Activity and foreground recovery", flush=True)


def identity() -> tuple[str, str]:
    pid = shell(f"pidof {PACKAGE}")
    require(pid.isdigit(), "Expected a single client PID")
    rows = [
        row for row in shell("dumpsys activity activities").splitlines()
        if re.search(r"\bHist\s*#\d+", row) and COMPONENT in row
    ]
    require(len(rows) == 1, f"Expected one client Activity, found {len(rows)}")
    record = re.search(r"ActivityRecord\{(\w+).*? t(\d+)", rows[0])
    require(record, "Cannot determine the Android task ID")
    return pid, "/".join(record.groups())


def harness_pid(client: str) -> str:
    pid = shell(f"pidof {SERVICE} || true")
    require(pid.isdigit() and pid != client, f"Expected a separate Harness PID, got {pid!r}")
    return pid


def writer(client: str, held: bool) -> None:
    pid = harness_pid(client) if held else None
    # Optional Linux lock evidence on an already privileged AOSP test image.
    # Never request elevated access or touch the contents of the database.
    if shell("id -u") != "0":
        return
    inode = shell(f"ls -i {LEASE}").split()[0]
    until = time.monotonic() + 15
    while time.monotonic() < until:
        locks = [line for line in shell("cat /proc/locks").splitlines()
                 if "FLOCK" in line and f":{inode} " in line]
        if not held and not locks:
            return
        if held and len(locks) == 1 and f"WRITE {pid} " in locks[0]:
            return
        time.sleep(0.25)
    raise SystemExit(f"Unexpected SQLite writer state, expected held={held}")


def isolation(client: tuple[str, str], device: str, has_member: bool) -> tuple[str, str]:
    pid = client[0]
    service = harness_pid(pid)
    writer(pid, True)
    # Only signal the selected emulator's exact client PID. A force-stop
    # would terminate all package processes and would not test isolation.
    check = f'test "$(pidof {PACKAGE})" = "{pid}"'
    shell(f"{check} && kill -STOP {pid}")
    try:
        require("T (stopped)" in shell(f"cat /proc/{pid}/status"), "Client did not freeze")
        require(harness_pid(pid) == service, "Freezing the client restarted the Harness")
        writer(pid, True)
        # ActivityManager dispatches this to the service's main thread.
        # An inert process retaining a lock would not answer the dump.
        dump = shell(f"dumpsys activity service {PACKAGE}/.HarnessService")
        require(f"pid={service}" in dump and "nothing to dump" in dump,
                "Harness service did not respond independently of its frozen UI")
        shell(f"{check} && kill -KILL {pid}")
    finally:
        shell(f"{check} && kill -CONT {pid} || true")
    require(harness_pid(pid) == service, "Killing the client also killed the Harness")
    writer(pid, True)
    launch()
    controls = open_tasks()
    replacement = identity()
    require(replacement[0] != pid and harness_pid(replacement[0]) == service,
            "Cold UI failed to reconnect to the original service")
    require(profile(controls) == device and (not has_member or "成员已保存" in controls),
            "Reconnection changed the workspace")
    writer(replacement[0], True)
    print(f"PASS  Frozen/killed Client {pid}, new Client {replacement[0]}, "
          f"same Harness and sole writer {service}", flush=True)
    return replacement


def recover_service(client: tuple[str, str], device: str, has_member: bool) -> None:
    pid = harness_pid(client[0])
    shell(f'test "$(pidof {SERVICE})" = "{pid}" && kill -KILL {pid}')
    require(identity() == client, "Losing the service replaced the UI")
    # Re-enter the foreground to request a read-only SYNC, never a retry of
    # a previously submitted write. Android supplies a fresh Binder.
    shell("input keyevent KEYCODE_HOME")
    launch()
    controls = screen("停止本机服务")
    require(identity() == client and harness_pid(client[0]) != pid,
            "Client did not reconnect after Harness death")
    writer(client[0], True)
    require(profile(controls) == device and (not has_member or "成员已保存" in controls),
            "Recovered Harness lost committed data")
    print("PASS  Harness process recovery without replacing the Client", flush=True)


def profile(controls: dict[str, str]) -> str:
    matches = [name for name in controls if name.endswith(" · Android · 运行中")]
    require(len(matches) == 1, "No running Android device in the real snapshot")
    return matches[0]


def conflict(client: tuple[str, str], device: str) -> None:
    shell("input keyevent KEYCODE_HOME")
    writer(client[0], False)
    # Hold the existing lease inode read-only, without opening the database.
    # Closing stdin (including on failure) releases the peer lock.
    holder = f"{{ flock -x -n 9 || exit 1; echo HELD; read release; flock -u 9; }} 9<{LEASE}"
    with subprocess.Popen(
        ["adb", "-s", SERIAL, "shell", "-T", holder],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
    ) as peer:
        try:
            require(peer.stdout.readline().strip() == "HELD", "Could not claim the test lease")
            launch()
            rejected = screen("重试")
            require(any("工作区" in text for text in rejected) and "停止本机服务" not in rejected,
                    "The app must report a busy workspace without starting a second writer")
        finally:
            peer.communicate(input="release\n", timeout=15)
    tap(rejected, "重试")
    require(profile(screen("停止本机服务")) == device and identity() == client,
            "Retry must reopen the same workspace without creating a client")
    writer(client[0], True)
    print("PASS  A competing writer blocks access until retry", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-login", action="store_true",
                        help="Check GitHub login, callback routing and Harness before signing in")
    parser.add_argument("--create-member", action="store_true",
                        help="Save the default member only if the workspace is empty")
    parser.add_argument("--check-conflict", action="store_true",
                        help="Also simulate a competing writer on an already rooted AOSP emulator")
    parser.add_argument("--check-isolation", action="store_true",
                        help="Stop the UI and service separately on a rooted AOSP emulator")
    args = parser.parse_args()
    if args.check_login and (args.create_member or args.check_conflict or args.check_isolation):
        parser.error("--check-login requires a signed-out emulator and cannot run workspace checks")
    require(SERIAL.startswith("emulator-") and shell("getprop ro.kernel.qemu") == "1",
            "Set ANDROID_SERIAL to a disposable Android emulator")
    require(shell(f"pm path {PACKAGE}").startswith("package:"), "Install the APK first")
    privileged = shell("id -u") == "0"
    if args.check_isolation:
        require(privileged, "Isolation checks require a disposable rooted AOSP emulator")
    if args.check_conflict:
        require(privileged and shell("command -v flock || true"), "Test image must allow flock")
    print("SQLite writer checks:", "enabled" if privileged else "skipped (non-root)")
    shell(f"am force-stop {PACKAGE}")
    launch()
    if args.check_login:
        check_login()
        return
    initial = open_tasks()
    device = profile(initial)
    client = identity()
    writer(client[0], True)
    # A retained PID is not enough. Reopening must not reset the Flutter tree.
    tap(initial, "我的设备")
    screen("修改设备名称")
    for _ in range(3):
        launch(expected="修改设备名称")
        require(identity() == client, "Repeated launch created another client")
    screen("修改设备名称")
    # Both the close icon and the full-screen modal barrier say "关闭".
    shell("input keyevent KEYCODE_BACK")
    initial = screen("停止本机服务")
    require(profile(initial) == device, "Device changed during repeated opens")
    print("PASS  Cold launch and three repeated opens preserve the device dialog", client, flush=True)

    if args.create_member and "设置成员" in initial:
        tap(initial, "设置成员")
        tap(screen("创建本机成员"), "创建成员")
        screen("成员已保存")
        print("PASS  Saved a member through the production Flutter UI", flush=True)
    has_member = "成员已保存" in initial or args.create_member
    shell("input keyevent KEYCODE_HOME")
    writer(client[0], False)
    launch()
    restored = screen("停止本机服务")
    require(profile(restored) == device and identity() == client, "Workspace changed on resume")
    writer(client[0], True)
    print("PASS  Background release and foreground restoration", flush=True)

    tap(restored, "停止本机服务")
    tap(screen("停止服务"), "停止服务")
    screen("本机服务已停止")
    writer(client[0], False)
    shell("input keyevent KEYCODE_HOME")
    launch()
    stopped = screen("本机服务已停止")
    require(identity() == client, "Activity unexpectedly replaced during manual stop")
    writer(client[0], False)
    launch(recreate=True)
    stopped = open_tasks("本机服务已停止")
    require("创建成员" not in stopped and "成员已保存" not in stopped,
            "Do not infer the state of members while disconnected")
    new_client = identity()
    require(new_client[0] == client[0] and new_client != client,
            "Expected engine recreation without process replacement")
    writer(client[0], False)
    print("PASS  Replacement Activity cannot override a user stop", flush=True)
    tap(stopped, "重新启动")
    require(profile(screen("停止本机服务")) == device, "Device changed after restart")
    writer(client[0], True)
    print("PASS  Explicit stop survives resume until explicit restart", flush=True)

    shell(f"am force-stop {PACKAGE}")
    launch()
    cold = open_tasks()
    replacement = identity()
    require(replacement[0] != client[0], "Expected a new process after force-stop")
    require(profile(cold) == device, "Device identity changed across process death")
    require(not has_member or "成员已保存" in cold, "Member missing after process death")
    writer(replacement[0], True)
    print("PASS  Cold recovery after process termination", replacement, flush=True)
    if args.check_isolation:
        replacement = isolation(replacement, device, has_member)
        recover_service(replacement, device, has_member)
    if args.check_conflict:
        conflict(replacement, device)


if __name__ == "__main__":
    main()
