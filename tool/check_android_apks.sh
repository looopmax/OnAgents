#!/usr/bin/env bash
# Inspect Gradle's split APKs. Verify the live channel separately on Android.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME to your Android SDK}}
tools=${ANDROID_BUILD_TOOLS:-"$sdk/build-tools/36.0.0"}
ndk=${ANDROID_NDK_HOME:-"$sdk/ndk/28.2.13676358"}
bin=${NDK_BIN:-"$ndk/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The distribution signer inspects all unsigned inputs before using a key,
# then repeats these checks on the actual signed outputs.
unsigned=0
if [[ ${1:-} == --unsigned ]]; then unsigned=1; shift; fi
apk_dir=${ONAGENTS_APK_DIR:-apps/client/build/app/outputs/flutter-apk}
if [[ $# == 0 ]]; then set -- armeabi-v7a arm64-v8a x86_64; fi
for arch in "$@"; do
  case "$arch" in armeabi-v7a|arm64-v8a|x86_64) ;; *) echo "Unknown ABI: $arch" >&2; exit 2 ;; esac
  apk="$apk_dir/app-$arch-release.apk"
  echo "Checking $apk"
  if ((unsigned)); then
    if "$tools/apksigner" verify "$apk" &>"$tmp/already"; then
      echo "Expected an unsigned APK. Build with ONAGENTS_ANDROID_PACKAGE=unsigned." >&2
      exit 1
    fi
  else
    "$tools/apksigner" verify "$apk"
  fi
  "$tools/zipalign" -c -P 16 4 "$apk"
  "$tools/aapt" dump badging "$apk" >"$tmp/info"
  grep -q "^package: name='dev.looopmax.onagents'" "$tmp/info"
  grep -q "^launchable-activity: name='dev.looopmax.onagents.MainActivity'" "$tmp/info"
  grep -q "^native-code: '$arch'$" "$tmp/info"
  "$tools/aapt" dump xmltree "$apk" AndroidManifest.xml >"$tmp/manifest"
  if grep -Eq 'android:(debuggable|testOnly|usesCleartextTraffic)\(.*\)=\(type 0x12\)0x[1-9a-f]' "$tmp/manifest"; then
    echo 'Debugging, test-only installation and cleartext HTTP are forbidden.' >&2
    exit 1
  fi
  # Compiled Android enums for singleTask and documentLaunchMode=never.
  grep -Eq 'android:launchMode\(.*\)=\(type 0x10\)0x2$' "$tmp/manifest"
  grep -Eq 'android:documentLaunchMode\(.*\)=\(type 0x10\)0x3$' "$tmp/manifest"
  grep -Eq 'android:allowBackup\(.*\)=\(type 0x12\)0x0$' "$tmp/manifest"
  # The system browser must be able to return to MainActivity. Require all
  # callback fields on one filter, and keep Flutter route parsing disabled.
  awk '/^      E: / {activity = /E: activity /}
       activity && /"dev\.looopmax\.onagents\.MainActivity"/ {main=1}
       /^      E: / {main=0}
       main {print}' "$tmp/manifest" >"$tmp/main"
  grep -A1 '"flutter_deeplinking_enabled"' "$tmp/main" |
    grep -Eq 'android:value\(.*\)=\(type 0x12\)0x0$'
  awk '/^        E: / {filter = /E: intent-filter /; block=""}
       filter {block=block $0 "\n"}
       /android:path\(/ && /="\/callback"/ &&
       block ~ /"android\.intent\.action\.VIEW"/ &&
       block ~ /"android\.intent\.category\.DEFAULT"/ &&
       block ~ /"android\.intent\.category\.BROWSABLE"/ &&
       block ~ /android:scheme\(.*\)="dev\.looopmax\.onagents"/ &&
       block ~ /android:host\(.*\)="auth"/ {found=1}
       END {exit !found}' "$tmp/main"
  # Verify all attributes on the same service in the merged APK, not just
  # matches somewhere in the manifest (other services can be contributed).
  awk '/E: / {service = /E: service /} service {print}' "$tmp/manifest" |
    awk '/E: service / {if (block ~ /"dev\.looopmax\.onagents\.HarnessService"/) print block; block=""}
         {block=block $0 "\n"}
         END {if (block ~ /"dev\.looopmax\.onagents\.HarnessService"/) print block}' >"$tmp/service"
  test "$(grep -c 'E: service ' "$tmp/service")" = 1
  grep -Eq 'android:process\(.*\)=":harness"' "$tmp/service"
  grep -Eq 'android:exported\(.*\)=\(type 0x12\)0x0$' "$tmp/service"
  grep -Eq 'android:stopWithTask\(.*\)=\(type 0x12\)0x0$' "$tmp/service"

  for lib in libapp.so libflutter.so libonagents_mobile.so; do
    unzip -p "$apk" "lib/$arch/$lib" >"$tmp/$lib"
    "$bin/llvm-readelf" -lW "$tmp/$lib" >"$tmp/segments"
    grep -Eq '^ +LOAD ' "$tmp/segments"
    while read -r alignment; do
      if (( alignment < 16384 )); then
        echo "$lib has a LOAD segment aligned to less than 16 KiB" >&2
        exit 1
      fi
    done < <(awk '$1 == "LOAD" {print $NF}' "$tmp/segments")
  done
  "$bin/llvm-nm" -D --defined-only "$tmp/libonagents_mobile.so" >"$tmp/exports"
  test "$(wc -l <"$tmp/exports")" -eq 4
  for symbol in enter exchange leave restart; do
    grep -q " T Java_dev_looopmax_onagents_NativeHarness_${symbol}$" "$tmp/exports"
  done
  echo "PASS  $arch manifest, GitHub callback, JNI exports, ELF and ZIP alignment"
done
