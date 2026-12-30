#!/usr/bin/env bash
# Import the public Clang module and call the real host archive from Swift.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Linux) libs=(-ldl -lm) ;;
  Darwin) libs=(-framework Security -framework CoreFoundation -framework SystemConfiguration -liconv) ;;
  *) echo 'Run this Swift integration check on Linux or macOS.' >&2; exit 1 ;;
esac
cargo build --locked -p onagents-mobile
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/workspace"
"${SWIFTC:-swiftc}" -swift-version 6 -warnings-as-errors -I crates/mobile/include \
  -module-cache-path "$tmp/cache" crates/mobile/tests/abi.swift \
  "$target/debug/libonagents_mobile.a" "${libs[@]}" -o "$tmp/check"
"$tmp/check" "$tmp/workspace"
