"""After a macOS build, run python3 tool/check_macos_launch.py [--release].
Pass --auth to check foreground activation with an isolated, fake Debug login.
"""
import argparse
import os
import plistlib
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

CLIENT = Path(__file__).resolve().parents[1] / 'apps/client'
SOURCE = CLIENT / 'build/macos/Build/Products/Debug/OnAgents.app'


INTEGRATION = CLIENT.parents[1] / 'tests/integration'
sys.path.insert(0, str(INTEGRATION))
from inference_fixture import InferenceFixture
from check_task_tools import run as verify_tools

def wait_for(probe):
    deadline = time.monotonic() + 35
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(.2)
    raise TimeoutError(probe.__name__)


def main(model, release=False):
    source = SOURCE.parent.parent / 'Release/OnAgents.app' if release else SOURCE
    profile = 'Release' if release else 'DebugProfile'
    subprocess.run(['codesign', '--verify', '--deep', '--strict', source], check=True)
    identifier = 'local.launch.test' + uuid.uuid4().hex[:10]
    container = Path.home() / 'Library/Containers' / identifier
    if container.exists():
        raise RuntimeError(container)
    with tempfile.TemporaryDirectory(dir='/private/tmp') as tmp:
        app = Path(tmp) / 'Probe.app'
        subprocess.run(['ditto', source, app], check=True)
        info = app / 'Contents/Info.plist'
        metadata = plistlib.loads(info.read_bytes())
        metadata['CFBundleIdentifier'] = identifier
        metadata.pop('CFBundleURLTypes', None)
        info.write_bytes(plistlib.dumps(metadata))
        ent = Path(tmp) / 'probe.plist'
        permissions = plistlib.loads((CLIENT / f'macos/Runner/{profile}.entitlements').read_bytes())
        if not permissions.get('com.apple.security.app-sandbox'):
            raise RuntimeError('App sandbox is required')
        ent.write_bytes(plistlib.dumps(permissions))
        subprocess.run(['codesign', '-fs', '-', '--entitlements', ent, app], check=True)
        binary = app / 'Contents/MacOS/OnAgents'
        home = container / 'Data'
        endpoint = home / '.local/share/onagents/host.sock'
        if len(os.fsencode(endpoint)) > 103:
            endpoint = home / '.onagents/host'

        def host_pid():
            if not endpoint.is_socket():
                return None
            output = subprocess.run(['lsof', '-nP', '-t', str(endpoint)],
                                    capture_output=True, text=True).stdout
            for pid in output.splitlines():
                command = subprocess.check_output(['ps', '-p', pid, '-o', 'command='], text=True)
                if command.strip() == str(binary.parent / 'onagents-host'):
                    return int(pid)

        def check_host():
            if host_pid() != host:
                raise RuntimeError('Host changed')
            with socket.socket(socket.AF_UNIX) as client:
                client.settimeout(2)
                client.connect(str(endpoint))

        def launch():
            return subprocess.Popen([binary], env={'PATH': '/usr/bin:/bin', 'HOME': tmp,
                                                   'TMPDIR': tmp, 'CFFIXED_USER_HOME': tmp})

        def ipc(action):
            subprocess.run(['dart', '--packages=.dart_tool/package_config.json',
                            'macos_launch.dart', endpoint, Path(tmp) / 'task', action, model.url],
                           cwd=INTEGRATION, check=True, timeout=30)

        # Only inspect window IDs belonging to our own process, no UI actions.
        source = Path(tmp) / 'window.swift'
        source.write_text('''
import Foundation
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
// A different Space or a minimized window must not hide a second instance.
let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as! [[String: Any]]
for window in list where window[kCGWindowOwnerPID as String] as? Int == pid &&
                         window[kCGWindowLayer as String] as? Int == 0 {
    print(window[kCGWindowNumber as String] as! Int)
}
''')
        probe = Path(tmp) / 'window'
        subprocess.run(['xcrun', 'swiftc', source, '-o', probe], check=True)

        def window():
            ids = subprocess.check_output([probe, str(ui.pid)], text=True).splitlines()
            if len(ids) > 1:
                raise RuntimeError('Multiple windows')
            return ids[0] if ids else None

        ui = launch()
        try:
            host = wait_for(host_pid)
            print('UI', ui.pid, 'Host', host, endpoint, flush=True)
            initial_window = wait_for(window)
            duplicate = launch()
            try:
                if duplicate.wait(timeout=12) != 0:
                    raise RuntimeError('Duplicate failed')
            finally:
                if duplicate.poll() is None:
                    duplicate.kill()
                    duplicate.wait()
            if ui.poll() is not None:
                raise RuntimeError('Primary exited during duplicate launch')
            if window() != initial_window:
                raise RuntimeError('Primary window changed')
            print('Duplicate exited, same window', initial_window, flush=True)
            model.configure(home, 'mac-launch')
            model.hold_next = True
            ipc('start')
            wait_for(lambda: model.count('mac-launch') == 1)
            ui.send_signal(signal.SIGSTOP)
            try:
                wait_for(lambda: subprocess.check_output(
                    ['ps', '-p', str(ui.pid), '-o', 'state='], text=True).strip().startswith('T'))
                model.release.set()
                ipc('verify')
                check_host()
            finally:
                ui.send_signal(signal.SIGCONT)
            ui.terminate()
            ui.wait(timeout=5)
            check_host()
            ipc('verify')
            ui = launch()
            wait_for(window)
            if ui.poll() is not None:
                raise RuntimeError('Relaunch failed')
            check_host()
            ipc('verify')
            if model.count('mac-launch') != 1:
                raise RuntimeError('Unexpected model request count')
            print('Relaunched', ui.pid, 'Host', host)
            with tempfile.TemporaryDirectory(dir='/private/tmp') as outside:
                blocked = Path(outside) / 'unapproved.txt'
                blocked.write_text('Synthetic sandbox boundary check')
                verify_tools(binary.parent / 'onagents-host', home, app=ui, endpoint=endpoint,
                             unapproved=blocked)
            check_host()
            print('PASS  inherited sandbox, denied unselected file, approved container fixture')
        finally:
            model.release.set()
            if ui.poll() is None:
                ui.kill()
                ui.wait()
            owned = host_pid()
            if owned:
                os.kill(owned, signal.SIGTERM)
                wait_for(lambda: not host_pid())
            if container.exists():
                shutil.rmtree(container)


def auth_probe():
    """Run the real Swift window and interactive login with a fake provider."""
    identifier = 'local.auth.probe' + uuid.uuid4().hex[:10]
    container = Path.home() / 'Library/Containers' / identifier
    if container.exists():
        raise RuntimeError('Unexpected existing container')
    with tempfile.TemporaryDirectory(dir='/private/tmp') as tmp:
        app = Path(tmp) / 'LoginProbe.app'
        subprocess.run(['ditto', SOURCE, app], check=True)
        info = app / 'Contents/Info.plist'
        metadata = plistlib.loads(info.read_bytes())
        metadata['CFBundleIdentifier'] = identifier
        metadata['CFBundleName'] = 'Local login test'
        metadata.pop('CFBundleURLTypes', None)
        info.write_bytes(plistlib.dumps(metadata))
        permissions = plistlib.loads((CLIENT / 'macos/Runner/DebugProfile.entitlements').read_bytes())
        if not permissions.get('com.apple.security.app-sandbox'):
            raise RuntimeError('App sandbox required')
        permissions.pop('com.apple.security.network.client', None)
        ent = Path(tmp) / 'probe.plist'
        ent.write_bytes(plistlib.dumps(permissions))
        products = SOURCE.parent
        binary = app / 'Contents/MacOS/OnAgents'
        binary.unlink()
        (binary.parent / 'onagents-host').unlink()
        subprocess.run([
            'xcrun', 'swiftc', '-module-name', 'OnAgents', '-target', f'{os.uname().machine}-apple-macosx12.0',
            '-F', products, '-framework', 'FlutterMacOS',
            '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
            CLIENT / 'macos/Runner/AppDelegate.swift', CLIENT / 'macos/Runner/MainFlutterWindow.swift',
            CLIENT / 'apple/GitHubURL.swift', INTEGRATION / 'macos_auth_probe.swift',
            '-o', binary,
        ], check=True)
        config = (CLIENT / 'macos/Flutter/ephemeral/Flutter-Generated.xcconfig').read_text()
        root = Path(next(row.split('=', 1)[1] for row in config.splitlines() if row.startswith('FLUTTER_ROOT=')))
        cache = root / 'bin/cache'
        dart = cache / 'dart-sdk/bin'
        framework = app / 'Contents/Frameworks/App.framework'
        kernel = framework / 'Resources/flutter_assets/kernel_blob.bin'
        kernel.unlink()
        subprocess.run([
            dart / 'dartaotruntime', dart / 'snapshots/frontend_server_aot.dart.snapshot',
            '--sdk-root', str(cache / 'artifacts/engine/common/flutter_patched_sdk') + '/',
            '--target=flutter', '--no-print-incremental-dependencies',
            '--packages', CLIENT / '.dart_tool/package_config.json',
            '--output-dill', kernel, CLIENT.parents[1] / 'packages/platform/test/macos_auth_probe.dart',
        ], check=True, cwd=tmp)
        subprocess.run(['codesign', '-fs', '-', framework], check=True)
        subprocess.run(['codesign', '-fs', '-', '--entitlements', ent, app], check=True)
        try:
            subprocess.run([binary], check=True, timeout=45, env={
                'PATH': '/usr/bin:/bin', 'HOME': tmp, 'TMPDIR': tmp, 'CFFIXED_USER_HOME': tmp})
            print('PASS  saved synthetic GitHub session, original window restored and frontmost')
        finally:
            if container.exists():
                shutil.rmtree(container)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--auth', action='store_true')
    mode.add_argument('--release', action='store_true')
    args = parser.parse_args()
    if args.auth:
        auth_probe()
    else:
        with InferenceFixture() as fixture:
            main(fixture, release=args.release)
