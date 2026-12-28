#!/usr/bin/env bash
# Disposable, permission-free test application. Does not touch the product APK.
set -euo pipefail
archive=""
if [[ -n "${BUN_ANDROID_ZIP:-}" ]]; then
  archive=$(realpath "$BUN_ANDROID_ZIP")
fi
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK directory}"
sdk="$ANDROID_HOME/platforms/android-36/android.jar"
tools="$ANDROID_HOME/build-tools/36.0.0"
store="${ANDROID_USER_HOME:-$HOME/.android}/debug.keystore"
if [[ ! -f "$store" ]]; then
  echo "Build an Android debug app to create the standard debug.keystore first." >&2
  exit 1
fi
abi="${1:-x86_64}"
case "$abi" in
  x86_64)
    target=x86_64-linux-android
    folder=bun-linux-x64-android-baseline
    digest=3f2dd66e873a68f19608068669e6c40d8da73d66e3b84e63bf7353d1151bce41 ;;
  arm64-v8a)
    target=aarch64-linux-android
    folder=bun-linux-aarch64-android
    digest=9610f78e357d65578f6ce79f0737c8b7ac9e4f0388df43f9986da330b58552df ;;
  *) echo "Expected x86_64 or arm64-v8a." >&2; exit 2 ;;
esac
cargo rustc --locked --lib --release --target "$target" --crate-type cdylib
out="build/android-$abi"
assets=()
if [[ -n "$archive" ]]; then
  # Optional local comparison with a pinned official Bun v1.5.0 release.
  printf '%s  %s\n' "$digest" "$archive" | sha256sum --check -
  out="$out-bun"
  mkdir -p "$out/assets/build" "$out/apk/lib/$abi"
  unzip -p "$archive" "$folder/bun" > "$out/apk/lib/$abi/libbun_cli.so"
  cp verify.ts "$out/assets/"
  cp build/rule.wasm "$out/assets/build/"
  assets=(-A "$out/assets")
fi
mkdir -p "$out/classes" "$out/apk/lib/$abi"
cp "target/$target/release/libonagents_mobile_probe.so" "$out/apk/lib/$abi/"
javac --release 8 -classpath "$sdk" -d "$out/classes" android/ProbeActivity.java
"$tools/d8" --lib "$sdk" --min-api 24 --output "$out/apk" \
  "$out/classes/dev/looopmax/onagents/probe/ProbeActivity.class"
"$tools/aapt" package "${assets[@]}" -f -M android/AndroidManifest.xml -I "$sdk" \
  -F "$out/unsigned.apk" "$out/apk"
"$tools/zipalign" -f -P 16 4 "$out/unsigned.apk" "$out/aligned.apk"
"$tools/apksigner" sign --ks "$store" --ks-key-alias androiddebugkey \
  --ks-pass pass:android --key-pass pass:android --out "$out/probe.apk" "$out/aligned.apk"
"$tools/apksigner" verify "$out/probe.apk"
echo "$out/probe.apk"
