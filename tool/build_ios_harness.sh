#!/usr/bin/env bash
# Xcode build phase. Never combine simulator and device libraries.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PLATFORM_NAME:?Run inside the iOS Runner build phase}"
: "${ARCHS:?Missing target architectures}"
: "${BUILT_PRODUCTS_DIR:?Missing Xcode output directory}"
: "${PROJECT_TEMP_DIR:?Missing Xcode intermediates directory}"
export PATH="$HOME/.cargo/bin:$PATH:/opt/homebrew/bin:/usr/local/bin"
if [[ -z "${PROTOC:-}" ]] && ! command -v protoc >/dev/null; then
  echo 'Install protoc or set PROTOC to its absolute path.' >&2
  exit 1
fi
case "$PLATFORM_NAME" in
  iphoneos|iphonesimulator) ;;
  *) echo "Unsupported iOS SDK $PLATFORM_NAME" >&2; exit 2 ;;
esac
args=(build --locked -p onagents-mobile)
mode=debug
if [[ "${CONFIGURATION:-Release}" != Debug* ]]; then
  mode=release
  args+=(--release)
fi
export CARGO_TARGET_DIR="$PROJECT_TEMP_DIR/onagents-$PLATFORM_NAME"
mkdir -p "$CARGO_TARGET_DIR" "$BUILT_PRODUCTS_DIR"
# Xcode's SDKROOT, search paths and compiler settings are for iOS and
# cannot be used for build scripts or protoc running on the macOS host.
unset SDKROOT CPATH LIBRARY_PATH CFLAGS CXXFLAGS CPPFLAGS LDFLAGS CC CXX AR LD
macosx_sdk=$(xcrun --sdk macosx --show-sdk-path)
host_target=$(rustc -vV | awk '/^host:/ {print $2}')
host_key=$(echo "$host_target" | tr '-' '_' | tr '[:lower:]' '[:upper:]')
host_cc="$CARGO_TARGET_DIR/macos-host-cc"
printf '#!/bin/sh\nexec /usr/bin/clang -isysroot "%s" "$@"\n' "$macosx_sdk" > "$host_cc"
chmod 755 "$host_cc"
export "CARGO_TARGET_${host_key}_LINKER=$host_cc"
# A previous ABI-only verification must never suppress the bundled SQLite.
export LIBSQLITE3_SYS_USE_PKG_CONFIG=0
compiler=$(xcrun --sdk "$PLATFORM_NAME" --find clang | tail -n 1)
archiver=$(xcrun --sdk "$PLATFORM_NAME" --find ar | tail -n 1)
ios_sdk=$(xcrun --sdk "$PLATFORM_NAME" --show-sdk-path)
[[ -x "$compiler" ]] || { echo "Invalid clang for $PLATFORM_NAME: $compiler" >&2; exit 1; }
[[ -d "$ios_sdk" ]] || { echo "Invalid SDK path for $PLATFORM_NAME: $ios_sdk" >&2; exit 1; }
if [[ -z "${LIBCLANG_PATH:-}" ]]; then
  dev_dir=$(xcode-select -p 2>/dev/null || true)
  for cand in "$dev_dir/Toolchains/XcodeDefault.xctoolchain/usr/lib" "$(dirname "$dev_dir")/../usr/lib" "/opt/homebrew/opt/llvm/lib" "/usr/local/opt/llvm/lib"; do
    if [[ -f "$cand/libclang.dylib" || -f "$cand/libclang.so" ]]; then
      export LIBCLANG_PATH="$cand"
      break
    fi
  done
fi
archives=()
for arch in $ARCHS; do
  case "$PLATFORM_NAME/$arch" in
    iphoneos/arm64) triple=aarch64-apple-ios; clang_target=arm64-apple-ios15.0 ;;
    iphonesimulator/arm64) triple=aarch64-apple-ios-sim; clang_target=arm64-apple-ios15.0-simulator ;;
    iphonesimulator/x86_64) triple=x86_64-apple-ios; clang_target=x86_64-apple-ios15.0-simulator ;;
    *) echo "Unsupported target $PLATFORM_NAME/$arch" >&2; exit 2 ;;
  esac
  key=${triple//-/_}
  bindgen_args="--target=$clang_target -isysroot $ios_sdk"
  log="$CARGO_TARGET_DIR/cargo-$triple.log"
  echo "Building OnAgents Harness for $triple ($mode)"
  if ! env "CC_$key=$compiler" "AR_$key=$archiver" \
      "IPHONEOS_DEPLOYMENT_TARGET=15.0" \
      "BINDGEN_EXTRA_CLANG_ARGS_$triple=$bindgen_args" \
      "BINDGEN_EXTRA_CLANG_ARGS_$key=$bindgen_args" \
      cargo "${args[@]}" --target "$triple" >"$log" 2>&1; then
    cat "$log" >&2
    while IFS= read -r line; do
      printf '::error::[%s] %s\n' "$triple" "$line"
    done < <(grep -E "^(error|warning: unused|thread .* panicked)|fatal error:" "$log" | tail -40 || true)
    exit 1
  fi
  archives+=("$CARGO_TARGET_DIR/$triple/$mode/libonagents_mobile.a")
done
out="$BUILT_PRODUCTS_DIR/libonagents_mobile.a"
stage=$(mktemp -d "$BUILT_PRODUCTS_DIR/.harness-XXXXXX")
trap 'rm -rf "$stage"' EXIT
xcrun lipo -create "${archives[@]}" -output "$stage/merged.a"
for arch in $ARCHS; do
  xcrun lipo "$stage/merged.a" -verify_arch "$arch"
done
mv -f "$stage/merged.a" "$out"
