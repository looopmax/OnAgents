#!/usr/bin/env bash
# Cross-check the mobile ABI where Apple/HarmonyOS SDKs are unavailable.
# Compile the real Rust adapter. SQLite remains an unresolved requirement
# here, unlike normal production builds which compile the bundled C library.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# == 0 ]]; then
  set -- aarch64-apple-ios aarch64-apple-ios-sim aarch64-unknown-linux-ohos
fi
nm=${LLVM_NM:-llvm-nm}
if ! command -v "$nm" >/dev/null; then
  echo 'Set LLVM_NM to an llvm-nm executable that reads Mach-O and ELF archives.' >&2
  exit 2
fi
clang=${CLANG:-clang}
if ! command -v "$clang" >/dev/null; then
  echo 'Set CLANG to a Clang compiler with AArch64 support.' >&2
  exit 2
fi
base=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
# Keep these unlinked verification artifacts strictly separate from release.
out="$base/mobile-abi-check"
targets=()
for triple in "$@"; do targets+=(--target "$triple"); done
LIBSQLITE3_SYS_USE_PKG_CONFIG=1 SQLITE3_NO_PKG_CONFIG=1 \
  cargo build --locked --target-dir "$out" -p onagents-mobile "${targets[@]}"
for triple in "$@"; do
  dir="$out/$triple"
  archive="$dir/debug/libonagents_mobile.a"
  if ! "$nm" --defined-only "$archive" >"$dir/exports.txt" 2>"$dir/nm.log"; then
    cat "$dir/nm.log" >&2
    exit 1
  fi
  # Cross-compile a real caller, including the Clang module on Apple and
  # C++ name linkage on OHOS. Only built-in stdint/stddef are needed.
  target=$triple
  case "$triple" in
    aarch64-apple-ios) target=arm64-apple-ios13.0 ;;
    aarch64-apple-ios-sim) target=arm64-apple-ios14.0-simulator ;;
    x86_64-apple-ios) target=x86_64-apple-ios13.0-simulator ;;
  esac
  prefix=
  language=(-x c++ -std=c++17)
  if [[ $target == *-apple-* ]]; then
    prefix=_
    language=(-x objective-c -std=c11 -fmodules "-fmodules-cache-path=$dir/modules")
  fi
  "$clang" --target="$target" "${language[@]}" -ffreestanding -nostdlibinc \
    -Wall -Wextra -Werror -Icrates/mobile/include -c crates/mobile/tests/import.cc -o "$dir/import.o"
  "$nm" "$dir/import.o" >"$dir/imports.txt"
  for symbol in enter exchange leave restart; do
    name="${prefix}oa_mobile_v1_${symbol}"
    if ! grep -Eq "[[:space:]]T ${name}$" "$dir/exports.txt" ||
       ! grep -Eq "[[:space:]]U ${name}$" "$dir/imports.txt"; then
      echo "Missing or mismatched native symbol for $triple: $name" >&2
      exit 1
    fi
  done
  echo "PASS  $triple caller matches all four Rust exports (SQLite link and app runtime not tested)"
done
