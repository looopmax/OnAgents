#!/usr/bin/env bash
# Real account controller -> mobile C ABI -> independent desktop Hosts.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Linux) libs=(-ldl -lm) ;;
  Darwin) libs=(-framework Security -framework CoreFoundation -liconv) ;;
  *) echo 'Run this test on Linux or macOS.' >&2; exit 1 ;;
esac
cargo build -p onagents-mobile -p onagents-host --locked
target=$(cargo metadata --locked --no-deps --format-version 1 |
    python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -pthread -Icrates/mobile/include \
  tests/integration/foreground.c "$target/debug/libonagents_mobile.a" "${libs[@]}" -o "$tmp/foreground"
cd tests/integration
dart run controller_smoke.dart "$target/debug/onagents-host" "$tmp/foreground"
