#!/usr/bin/env bash
# Link a real C caller against the Rust archive and bundled SQLite.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Linux) libs=(-ldl -lm) ;;
  Darwin) libs=(-framework Security -framework CoreFoundation -framework SystemConfiguration -liconv) ;;
  *) echo 'Run the C integration check on Linux or macOS.' >&2; exit 1 ;;
esac
cargo build -p onagents-mobile --locked
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/workspace"
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -pthread -Icrates/mobile/include \
  crates/mobile/tests/abi.c "$target/debug/libonagents_mobile.a" "${libs[@]}" -o "$tmp/check"
"$tmp/check" "$tmp/workspace"
