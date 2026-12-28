#!/usr/bin/env bash
# Disposable, permission-free test application. Does not touch the product APK.
set -euo pipefail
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
  x86_64) target=x86_64-linux-android ;;
  arm64-v8a) target=aarch64-linux-android ;;
  *) echo "Expected x86_64 or arm64-v8a." >&2; exit 2 ;;
esac
cargo rustc --locked --lib --release --target "$target" --crate-type cdylib
out="build/android-$abi"
mkdir -p "$out/classes" "$out/apk/lib/$abi"
cp "target/$target/release/libonagents_mobile_probe.so" "$out/apk/lib/$abi/"
javac -source 8 -target 8 -bootclasspath "$sdk" -d "$out/classes" android/ProbeActivity.java
"$tools/d8" --lib "$sdk" --min-api 24 --output "$out/apk" \
  "$out/classes/dev/looopmax/onagents/probe/ProbeActivity.class"
"$tools/aapt" package -f -M android/AndroidManifest.xml -I "$sdk" \
  -F "$out/unsigned.apk" "$out/apk"
"$tools/zipalign" -f -P 16 4 "$out/unsigned.apk" "$out/aligned.apk"
"$tools/apksigner" sign --ks "$store" --ks-key-alias androiddebugkey \
  --ks-pass pass:android --key-pass pass:android --out "$out/probe.apk" "$out/aligned.apk"
"$tools/apksigner" verify "$out/probe.apk"
echo "$out/probe.apk"
