#!/usr/bin/env bash
# Build real Rust libraries. No platform runner, model weights, Flutter or native
# SQLite toolchain is needed. These builds cannot certify a native app or its OS lifecycle.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# == 0 ]]; then
  set -- x86_64-unknown-linux-gnu x86_64-pc-windows-msvc aarch64-apple-darwin \
    aarch64-linux-android aarch64-apple-ios aarch64-unknown-linux-ohos
fi

for triple in "$@"; do
  printf 'Building embeddable Harness with v3 bridge and account mail for %s\n' "$triple"
  python3 tool/check_architecture.py --rust-only --target "$triple"
  cargo build --locked --lib -p onagents-runtime -p onagents-bridge -p onagents-cluster -p onagents-mail --target "$triple"
done
