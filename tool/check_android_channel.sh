#!/usr/bin/env bash
# Exercise the APK's compiled Kotlin client and endpoint, codec, JNI and Rust.
# The tiny Android system doubles exist only on this test JVM's classpath.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Linux) platform=linux; library=libonagents_mobile.so; libs=(-shared -ldl -lm) ;;
  Darwin) platform=darwin; library=libonagents_mobile.dylib
    libs=(-dynamiclib -framework Security -framework CoreFoundation -framework SystemConfiguration -liconv) ;;
  *) echo "Run this check on Linux or macOS." >&2; exit 1 ;;
esac
: "${JAVA_HOME:?Set JAVA_HOME to a JDK 17 or newer}"
classes=apps/client/build/app/tmp/kotlin-classes/release
channel="$classes/dev/looopmax/onagents/HarnessChannel.class"
main=apps/client/android/app/src/main
if [[ ! -f "$channel" ]] || [[ -n "$(find "$main/kotlin" "$main/aidl" -newer "$channel" -type f -print -quit)" ]]; then
  echo 'Build the release APK in apps/client before testing the compiled channel.' >&2
  exit 1
fi
flutter_root=$(python3 -c 'import pathlib,shutil;print(pathlib.Path(shutil.which("flutter")).resolve().parents[1])')
embedding="$flutter_root/bin/cache/artifacts/engine/android-arm64-release/flutter.jar"
gradle=${GRADLE_USER_HOME:-$HOME/.gradle}
version=$(sed -n 's/.*"org.jetbrains.kotlin.android") version "\([^"]*\)".*/\1/p' apps/client/android/settings.gradle.kts)
stdlib=("$gradle/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/$version"/*/kotlin-stdlib-"$version".jar)
if [[ ! -f "$embedding" || ! -f "${stdlib[0]}" ]]; then
  echo 'Use the Flutter SDK and Gradle cache from the split release build.' >&2
  exit 1
fi
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME to your Android SDK}}
android_jar=${ANDROID_JAR:-"$sdk/platforms/android-36/android.jar"}
aidl=apps/client/build/app/generated/aidl_source_output_dir/release/out
if [[ ! -f "$android_jar" || ! -f "$aidl/dev/looopmax/onagents/IHarness.java" ]]; then
  echo 'Missing Android SDK or generated release Binder interface.' >&2
  exit 1
fi
classpath="$classes:$embedding:${stdlib[0]}:$android_jar"
cargo build --locked -p onagents-mobile
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])')
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir "$temp/workspace" "$temp/classes"
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -fPIC -pthread \
  -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/$platform" -Icrates/mobile/include \
  apps/client/android/app/src/main/c/harness_jni.c "$target/debug/libonagents_mobile.a" \
  "${libs[@]}" -o "$temp/$library"
"$JAVA_HOME/bin/javac" -cp "$classpath" -d "$temp/classes" \
  "$aidl/dev/looopmax/onagents/IHarness.java"
"$JAVA_HOME/bin/javac" -cp "$temp/classes:$classpath" -d "$temp/classes" \
  tool/android_channel/android/*/*.java tool/android_channel/OwnershipTest.java
"$JAVA_HOME/bin/java" -ea -cp "$temp/classes:$classpath" -Djava.library.path="$temp" \
  OwnershipTest "$temp/workspace"
