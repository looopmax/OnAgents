"""Build the JNI adapter and the same mobile static library for each Flutter ABI."""

import argparse
import json
import os
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PLATFORMS = {
    # Flutter name -> Android ABI, Rust target, Clang prefix
    "android-arm": ("armeabi-v7a", "armv7-linux-androideabi", "armv7a-linux-androideabi"),
    "android-arm64": ("arm64-v8a", "aarch64-linux-android", "aarch64-linux-android"),
    "android-x64": ("x86_64", "x86_64-linux-android", "x86_64-linux-android"),
}
LIBRARY = "libonagents_mobile.so"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ndk", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--platforms", default=",".join(PLATFORMS))
    parser.add_argument("--api", type=int, default=24)
    args = parser.parse_args()
    platforms = args.platforms.split(",")
    if not set(platforms) <= PLATFORMS.keys() or args.api < 24:
        parser.error("Expected Android API 24+ and android-arm, android-arm64 or android-x64")
    host = {"Linux": "linux", "Darwin": "darwin", "Windows": "windows"}[platform.system()]
    ndk_root = args.ndk.resolve() / "toolchains/llvm/prebuilt" / f"{host}-x86_64"
    tools = ndk_root / "bin"
    sysroot = ndk_root / "sysroot"
    exe = ".exe" if host == "windows" else ""
    clang = tools / f"clang{exe}"
    if not clang.is_file():
        parser.error(f"Missing Android NDK compiler: {clang}")
    out = args.out.resolve()
    env = os.environ.copy()
    env["LIBSQLITE3_SYS_USE_PKG_CONFIG"] = "0"
    targets = []
    for name in platforms:
        _, target, prefix = PLATFORMS[name]
        suffix = target.replace("-", "_")
        # iroh-relay also emits a cdylib. Cargo must link it with Android's
        # target driver rather than the build machine's native cc.
        wrapper = ".cmd" if host == "windows" else ""
        env[f"CARGO_TARGET_{suffix.upper()}_LINKER"] = str(
            tools / f"{prefix}{args.api}-clang{wrapper}"
        )
        env[f"CC_{suffix}"] = str(clang)
        env[f"CFLAGS_{suffix}"] = f"--target={prefix}{args.api} -fPIC"
        env[f"BINDGEN_EXTRA_CLANG_ARGS_{suffix}"] = (
            f"--target={prefix}{args.api} --sysroot={sysroot}"
        )
        env[f"AR_{suffix}"] = str(tools / f"llvm-ar{exe}")
        targets.extend(["--target", target])

    metadata = subprocess.check_output(
        ["cargo", "metadata", "--format-version", "1", "--no-deps", "--locked"],
        env=env, cwd=ROOT, text=True,
    )
    artifacts = Path(json.loads(metadata)["target_directory"])
    # Always use optimized Rust, including under flutter run. Unoptimized
    # SQLite and debug symbols are large on memory-constrained devices.
    subprocess.run(
        ["cargo", "build", "--locked", "--release", "-p", "onagents-mobile", *targets],
        env=env, cwd=ROOT, check=True,
    )
    for name in platforms:
        abi, target, prefix = PLATFORMS[name]
        output = out / abi / LIBRARY
        output.parent.mkdir(parents=True, exist_ok=True)
        library = artifacts / target / "release/libonagents_mobile.a"
        subprocess.run([
            clang, f"--target={prefix}{args.api}", "-std=c11", "-Wall", "-Wextra", "-Werror",
            "-Oz", "-shared", "-fPIC", "-fvisibility=hidden", "-Icrates/mobile/include",
            "apps/client/android/app/src/main/c/harness_jni.c", library,
            f"-Wl,-soname,{LIBRARY}", "-Wl,--no-undefined,--gc-sections,--exclude-libs,ALL",
            "-Wl,-z,max-page-size=16384", "-Wl,-z,common-page-size=16384",
            "-Wl,--strip-all", "-llog", "-ldl", "-lm", "-latomic", "-o", output,
        ], cwd=ROOT, check=True)
        print(f"Built {abi}  {output}")


if __name__ == "__main__":
    main()
