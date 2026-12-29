"""Build an unsigned ARM64 HAP with Flutter OH in a disposable workspace."""

import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

from client_config import validate_config

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "apps/client"
BUNDLE = "dev.looopmax.onagents"
# Flutter OH 3.41.9 pins a different flutter_test than upstream 3.41.0.
# Change only these two dev dependencies in the temporary copy. Require Pub to
# enforce the checksums of the entire resulting lockfile, including the rest.
TEST_DEPS = {
    "matcher": ("0.12.19", "dc0b7dc7651697ea4ff3e69ef44b0407ea32c487a39fff6a4004fa585e901861"),
    "test_api": ("0.7.10", "8161c84903fd860b26bfdefb7963b3f0b68fee7adea0f59ef805ecca346f0c7a"),
}


def flutter_lock(source: str) -> str:
    for package, (version, digest) in TEST_DEPS.items():
        pattern = rf"(?ms)^  {package}:\n.*?(?=^  [^ ]|\Z)"
        match = re.search(pattern, source)
        if not match or "    source: hosted\n" not in match[0]:
            raise ValueError(f"Unexpected dependency in the Flutter lockfile: {package}")
        pins = re.sub(r'(?m)^      sha256: .*$', f'      sha256: "{digest}"', match[0])
        pins = re.sub(r'(?m)^    version: .*$', f'    version: "{version}"', pins)
        source = source[:match.start()] + pins + source[match.end():]
    return source


def prepare(stage: Path, harmony: bool) -> Path:
    ignore = shutil.ignore_patterns(
        "target", "build", ".dart_tool", ".cxx", ".hvigor", "oh_modules",
        "node_modules", "flutter_assets", "GeneratedPluginRegistrant.ets",
        "BuildProfile.ets", "oh-package-lock.json5", "local.properties",
        "*.p12", "*.p7b", "*.pem", "*.cer", "*.keystore", "libs",
    )
    paths = [
        "Cargo.toml", "Cargo.lock", "crates", "protocols", "apps/host",
        "tests/interop", "tests/embedded", "apps/client/.metadata",
        "apps/client/pubspec.yaml", "apps/client/assets", "apps/client/lib",
        "apps/client/ohos/AppScope", "apps/client/ohos/build-profile.json5",
        "apps/client/ohos/hvigor", "apps/client/ohos/hvigorconfig.ts",
        "apps/client/ohos/hvigorfile.ts", "apps/client/ohos/oh-package.json5",
        "apps/client/ohos/entry/src", "apps/client/ohos/entry/oh-package.json5",
        "apps/client/ohos/entry/hvigorfile.ts", "apps/client/ohos/entry/build-profile.json5",
    ]
    for package in ("chat", "client_sdk", "platform", "ui"):
        paths.extend([f"packages/{package}/lib", f"packages/{package}/pubspec.yaml"])
    for relative in paths:
        src = ROOT / relative
        dest = stage / relative
        if src.is_dir():
            shutil.copytree(src, dest, ignore=ignore)
        else:
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dest)
    app = stage / "apps/client"
    lockfile = flutter_lock((APP / "pubspec.lock").read_text(encoding="utf-8"))
    (app / "pubspec.lock").write_text(lockfile, encoding="utf-8")
    configure(app / "ohos", harmony)
    return app


def configure(ohos: Path, harmony: bool) -> None:
    profile = ohos / "build-profile.json5"
    entry = ohos / "entry/build-profile.json5"
    module = ohos / "entry/src/main/module.json5"
    data, options, meta = [json.loads(p.read_text(encoding="utf-8")) for p in (profile, entry, module)]
    product = data["app"]["products"][0]
    if data["app"]["signingConfigs"] or "signingConfig" in product:
        raise ValueError("Unsigned builds must use the clean project without signing profiles.")
    if harmony:
        # DevEco resolves compileSdkVersion from its own installed SDK.
        product.pop("compileSdkVersion")
        product.update(runtimeOS="HarmonyOS", compatibleSdkVersion="5.0.5(17)")
        options["targets"][0]["runtimeOS"] = "HarmonyOS"
        meta["module"]["deviceTypes"] = ["phone", "tablet"]
        for path, body in ((profile, data), (entry, options), (module, meta)):
            path.write_text(json.dumps(body, indent=2) + "\n", encoding="utf-8")


def version() -> tuple[str, int]:
    text = (APP / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s+(\d+\.\d+\.\d+)\+(\d+)$", text, re.M)
    if not match:
        raise ValueError("Expected X.Y.Z+N in the client pubspec.")
    return match[1], int(match[2])


def verify(hap: Path, harmony: bool) -> None:
    with zipfile.ZipFile(hap) as archive:
        paths = archive.namelist()
        if len(paths) != len(set(paths)) or archive.testzip() is not None:
            raise ValueError("The HAP has duplicate or damaged entries.")
        manifest = json.loads(archive.read("module.json"))
        app, module = manifest["app"], manifest["module"]
        if (app.get("bundleName") != BUNDLE or app.get("debug") is not False or
                (app.get("versionName"), app.get("versionCode")) != version()):
            raise ValueError("Wrong HAP identity, build number or build mode.")
        sdk = "HarmonyOS" if harmony else "OpenHarmony"
        if (app.get("buildMode") != "release" or app.get("compileSdkType") != sdk or
                app.get("minAPIVersion") != 17 or app.get("targetAPIVersion") != 26):
            raise ValueError("Unexpected HAP SDK profile or build mode.")
        expected = {"phone", "tablet"} if harmony else {"default", "tablet"}
        if (module.get("type") != "entry" or module.get("mainElement") != "EntryAbility" or
                set(module.get("deviceTypes", [])) != expected or
                module.get("requestPermissions") != [{"name": "ohos.permission.INTERNET"}]):
            raise ValueError("Unexpected HAP entry, devices or permissions.")
        abilities = module["abilities"]
        if (len(abilities) != 1 or abilities[0].get("name") != "EntryAbility" or
                abilities[0].get("launchType") != "singleton" or
                abilities[0].get("exported") is not True):
            raise ValueError("Expected a single exported singleton EntryAbility.")
        for path in ("ets/modules.abc", "resources/rawfile/flutter_assets/AssetManifest.bin"):
            if not archive.getinfo(path).file_size:
                raise ValueError(f"Missing application data in {path}")
        for library in ("libapp.so", "libflutter.so", "libonagents_harness.so"):
            path = f"libs/arm64-v8a/{library}"
            with archive.open(path) as stream:
                header = stream.read(20)
            if header[:6] != b"\x7fELF\x02\x01" or header[16:20] != b"\x03\x00\xb7\x00":
                raise ValueError(f"Expected an ARM64 shared library in {path}")
        for path in paths:
            if path.lower().endswith((".p12", ".jks", ".keystore", ".p7b", ".pem", ".key",
                                      "libvmservice_snapshot.so", "kernel_blob.bin")):
                raise ValueError("Unexpected signing or debug material in the HAP.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--auth-config", type=Path, help="Public URL and publishable key for GitHub login")
    parser.add_argument("--harmonyos", action="store_true", help="Use the DevEco phone and tablet SDK profile")
    parser.add_argument("--offline", action="store_true", help="Resolve Pub dependencies from cache")
    parser.add_argument("--check", type=Path, help="Verify an existing HAP instead of building")
    args = parser.parse_args()
    if args.check:
        verify(args.check, args.harmonyos)
        print(f"PASS  {args.check.name} contains the ARM64 Flutter client, ArkTS and native Harness")
        return
    config = validate_config(args.auth_config) if args.auth_config else None
    target = "harmonyos" if args.harmonyos else "openharmony"
    output = ROOT / "dist" / f"OnAgents-{version()[0]}-{target}-arm64-unsigned.hap"
    output.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ohos-", dir=output.parent) as folder:
        app = prepare(Path(folder), args.harmonyos)
        deps = ["flutter", "pub", "get", "--enforce-lockfile"]
        if args.offline:
            deps.append("--offline")
        subprocess.run(deps, cwd=app, check=True)
        command = ["flutter", "build", "hap", "--release", "--no-pub",
                   "--target-platform=ohos-arm64", "--no-codesign"]
        if config:
            command.append(f"--dart-define-from-file={config}")
        subprocess.run(command, cwd=app, check=True)
        artifacts = list((app / "ohos/entry/build/default/outputs/default").glob("*-unsigned.hap"))
        if len(artifacts) != 1:
            raise ValueError("Expected one unsigned HAP in the fresh build.")
        verify(artifacts[0], args.harmonyos)
        artifacts[0].replace(output)
    print(f"PASS  unsigned ARM64 release bundle: {output}")


if __name__ == "__main__":
    main()
