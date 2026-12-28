"""Create disposable Flutter runners for examples/demo with a separate app ID."""

import argparse
from pathlib import Path
import plistlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "examples/demo"
OUT = ROOT / "build/demo"
PLATFORMS = {"android", "ios", "linux", "macos", "windows"}


def set_value(path: Path, key: str, value: str | bool) -> None:
    contents = plistlib.loads(path.read_bytes())
    contents[key] = value
    path.write_bytes(plistlib.dumps(contents, sort_keys=False))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platforms", default=",".join(sorted(PLATFORMS)))
    args = parser.parse_args()
    platforms = set(args.platforms.split(","))
    if not platforms <= PLATFORMS:
        parser.error("Pass a comma-separated list of native Flutter platforms.")
    marker = OUT / ".generated-demo"
    if OUT.is_symlink() or (OUT.exists() and not marker.is_file()):
        parser.error(f"{OUT} is not a generated demo project.")
    OUT.mkdir(parents=True, exist_ok=True)
    marker.touch()
    subprocess.run([
        "flutter", "create", "--empty", "--no-pub", "--org", "dev.looopmax",
        "--project-name", "onagents_demo_app", "--platforms", args.platforms, str(OUT),
    ], check=True)
    # OUT has the same depth as examples/demo, so locked path dependencies
    # resolve to the actual packages. Never copy production Dart code or assets.
    for name in ("lib", "tool"):
        target = OUT / name
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(SOURCE / name, target)
    for name in ("pubspec.yaml", "pubspec.lock", "analysis_options.yaml"):
        shutil.copyfile(SOURCE / name, OUT / name)

    if "android" in platforms:
        manifest = OUT / "android/app/src/main/AndroidManifest.xml"
        text = manifest.read_text()
        if "android.permission.INTERNET" not in text:
            text = text.replace("    <application", (
                '    <uses-permission android:name="android.permission.INTERNET" />\n'
                '    <application'
            ), 1)
        text = text.replace('android:label="onagents_demo_app"', 'android:label="OnAgents Demo"')
        manifest.write_text(text)
    if "ios" in platforms:
        info = OUT / "ios/Runner/Info.plist"
        set_value(info, "NSLocalNetworkUsageDescription", "连接局域网内的 OnAgents 模拟协作服务。")
    if "macos" in platforms:
        for name in ("DebugProfile", "Release"):
            set_value(OUT / f"macos/Runner/{name}.entitlements", "com.apple.security.network.client", True)
    subprocess.run(["flutter", "pub", "get", "--enforce-lockfile"], cwd=OUT, check=True)
    print(f"Demo runners ready in {OUT}")


if __name__ == "__main__":
    main()
