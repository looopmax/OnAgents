#!/usr/bin/env bash
# Run from the repository root with Flutter 3.41.0 on PATH:
# ./tool/check_macos_local.sh
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -s) == Darwin ]] || { echo "Requires macOS" >&2; exit 1; }
export PATH="$HOME/.cargo/bin:$PATH"
target=$(rustc -vV | awk '/^host:/ {print $2}')
# File approvals require canonical paths. Loopback fixtures must bypass proxies.
tmp=$(mktemp -d /private/tmp/oa-mac.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
export TMPDIR="$tmp"
export OA_IROH_TEST_DIR="$tmp"
export NO_PROXY="127.0.0.1,localhost,::1${NO_PROXY:+,$NO_PROXY}"
export no_proxy="$NO_PROXY"
cargo test --locked --target "$target" -p onagents-host -p onagents-network \
  -p onagents-runtime -p onagents-bridge -p onagents-storage
cargo build --locked --target "$target" -p onagents-host --features onagents-network/test-loopback
out=$(cargo metadata --locked --no-deps --format-version 1 | python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
python3 -m unittest discover -s tool -p test_macos_build.py
(
  cd tests/integration
  flutter pub get --enforce-lockfile
  export OA_TEST_HOST="$out/$target/debug/onagents-host"
  python3 check_task_tools.py "$OA_TEST_HOST"
  dart --packages=.dart_tool/package_config.json account_smoke.dart --scoped-tools "$OA_TEST_HOST"
  dart --packages=.dart_tool/package_config.json account_smoke.dart --attachments "$OA_TEST_HOST"
  flutter test --no-pub --reporter expanded cluster_driver_test.dart attachments_ui_test.dart
)
