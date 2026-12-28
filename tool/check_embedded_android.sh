#!/usr/bin/env bash
# Run the same in-process Harness tests as the desktop without packaging an APK.
# Explicitly select a disposable emulator or test device with ANDROID_SERIAL.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_SERIAL:?Select a test device with ANDROID_SERIAL}"
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to the installed Android NDK}"
device=(adb -s "$ANDROID_SERIAL")
abi=$("${device[@]}" shell getprop ro.product.cpu.abi | tr -d '\r')
case "$abi" in
  arm64-v8a) target=aarch64-linux-android ;;
  x86_64) target=x86_64-linux-android ;;
  *) echo "Unsupported ABI $abi" >&2; exit 1 ;;
esac
case "$(uname -s)" in
  Linux) build_host=linux-x86_64 ;;
  Darwin) build_host=darwin-x86_64 ;;
  *) echo 'Use Linux or macOS to run this script.' >&2; exit 1 ;;
esac
bin="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$build_host/bin"
cc="$bin/${target}24-clang"
suffix=${target//-/_}
linker=$(printf '%s' "$suffix" | tr '[:lower:]' '[:upper:]')
export "CC_$suffix=$cc" "AR_$suffix=$bin/llvm-ar" "CARGO_TARGET_${linker}_LINKER=$cc"

artifact=$(cargo test -p onagents-embedded --locked --no-run --target "$target" --message-format=json |
  python3 -c 'import json, sys
items = [entry["executable"] for entry in map(json.loads,sys.stdin)
         if entry.get("executable") and entry["target"]["name"] == "embedded"]
if len(items) != 1: raise SystemExit("Expected one embedded test binary")
print(items[0])')
remote=$("${device[@]}" shell mktemp -d /data/local/tmp/onagents.XXXXXXXX | tr -d '\r')
[[ "$remote" =~ ^/data/local/tmp/onagents\.[a-zA-Z0-9]+$ ]]
trap '"${device[@]}" shell "rm -f $remote/embedded && rmdir $remote"' EXIT
"${device[@]}" push "$artifact" "$remote/embedded"
"${device[@]}" shell "chmod 700 $remote/embedded && TMPDIR=$remote $remote/embedded --test-threads=1"
