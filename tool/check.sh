#!/usr/bin/env bash
# Developer verification. Model weights and the native inference build are optional.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
if [[ "$(uname -s)" == Linux ]]; then
  (
    cd apps/host
    cargo fmt --check
    cargo test --locked
  )
fi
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
  dart format --output=none --set-exit-if-changed lib/*.dart lib/agent_ui lib/devices lib/local/*.dart test tool
  flutter analyze --no-pub
  flutter test --no-pub --reporter=expanded
)
