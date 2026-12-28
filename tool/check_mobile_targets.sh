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
base=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
# Keep these unlinked verification artifacts strictly separate from release.
out="$base/mobile-abi-check"
targets=()
for triple in "$@"; do targets+=(--target "$triple"); done
LIBSQLITE3_SYS_USE_PKG_CONFIG=1 SQLITE3_NO_PKG_CONFIG=1 \
  cargo build --locked --target-dir "$out" -p onagents-mobile "${targets[@]}"
for triple in "$@"; do
  archive="$out/$triple/debug/libonagents_mobile.a"
  if ! "$nm" --defined-only "$archive" >"$out/$triple/exports.txt" 2>"$out/$triple/nm.log"; then
    cat "$out/$triple/nm.log" >&2
    exit 1
  fi
  for symbol in enter exchange leave restart; do
    grep -Eq "[[:space:]]T _?oa_mobile_v1_${symbol}$" "$out/$triple/exports.txt"
  done
  echo "PASS  $triple exports all four mobile v1 symbols (SQLite link and app runtime not tested)"
done
