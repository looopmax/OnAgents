#!/usr/bin/env bash
# Exercise the iOS Runner's queue and auth URL checks on Linux or macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
  Linux) libs=(-ldl -lm) ;;
  Darwin) libs=(-framework Security -framework CoreFoundation -framework SystemConfiguration -liconv) ;;
  *) echo 'Run the Swift bridge check on Linux or macOS.' >&2; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/workspace"
cargo build --locked -p onagents-mobile
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])')
runner=apps/client/ios/Runner
shared=apps/client/apple/GitHubURL.swift
swiftc_bin=${SWIFTC:-swiftc}
"$swiftc_bin" -frontend -parse "$runner"/*.swift apps/client/ios/RunnerTests/*.swift "$shared"
"$swiftc_bin" -frontend -parse apps/client/macos/Runner/*.swift apps/client/macos/RunnerTests/*.swift "$shared"
"$swiftc_bin" -swift-version 6 -warnings-as-errors -I crates/mobile/include \
  -module-cache-path "$tmp/cache" "$runner/Harness.swift" "$shared" \
  tests/integration/ios_foreground.swift "$target/debug/libonagents_mobile.a" \
  "${libs[@]}" -o "$tmp/foreground"
"$tmp/foreground" "$tmp/workspace"
