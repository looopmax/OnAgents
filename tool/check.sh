#!/usr/bin/env bash
# Developer verification. No Host, real model or network beyond locked packages.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
(
  cd protocols/interop
  cargo fmt --check
  cargo test --locked
  cargo build --locked
)
(
  cd packages/demo
  dart pub get --enforce-lockfile
  dart format --output=none --set-exit-if-changed bin lib/*.dart lib/src/*.dart test
  dart analyze --fatal-infos
  dart test --reporter=expanded
  dart run bin/interop.dart "$root/protocols/interop/target/debug/onagents-interop"
)
(
  cd apps/client
  flutter pub get --enforce-lockfile
  dart format --output=none --set-exit-if-changed lib test tool
  flutter analyze --no-pub
  flutter test --no-pub --reporter=expanded
)
