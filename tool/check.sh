#!/usr/bin/env bash
# Run from a clean checkout. Model weights and native inference are optional.
set -euo pipefail
cd "$(dirname "$0")/.."

# The development suite uses synthetic identities and local services.
unset SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_DB_URL ONAGENTS_LIVE_SESSION
if [[ $# -gt 1 || ($# == 1 && $1 != --rust-only && $1 != --skip-ohos) ]]; then
  echo 'usage: tool/check.sh [--rust-only | --skip-ohos]' >&2
  exit 2
fi

cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
case "$(uname -s)" in
  Linux|Darwin) ./tool/check_mobile_abi.sh ;;
esac
if [[ ${1:-} == --rust-only ]]; then
  exec python3 tool/check_architecture.py --rust-only
fi

cargo build -p onagents-interop --locked
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
fixture="$target/debug/onagents-interop"
if [[ -x "$fixture.exe" ]]; then fixture="$fixture.exe"; fi
if command -v protoc-gen-dart >/dev/null; then
  ./tool/check_protos.sh
else
  echo 'Skipping optional Dart codegen comparison (install protoc_plugin per protocols/README.md).'
fi

for package in client_sdk demo; do
  (
    cd "packages/$package"
    dart pub get --enforce-lockfile
    if [[ "$package" == demo ]]; then scripts=bin; else scripts=tool; fi
    dart format --output=none --set-exit-if-changed "$scripts" lib/*.dart lib/src/*.dart test
    dart analyze --fatal-infos
    dart test --reporter=expanded
    dart run "$scripts/interop.dart" "$fixture"
  )
done

for package in packages/platform packages/ui packages/chat apps/client examples/demo; do
  (
    cd "$package"
    flutter pub get --enforce-lockfile
    sources=(lib test)
    if [[ -d tool ]]; then sources+=(tool); fi
    dart format --output=none --set-exit-if-changed "${sources[@]}"
    flutter analyze --no-pub
    flutter test --no-pub --reporter=expanded
  )
done
(
  cd tests/integration
  flutter pub get --enforce-lockfile
  dart format --output=none --set-exit-if-changed ./*.dart
  dart analyze --fatal-infos
)
if [[ "$(uname -s)" == Linux ]]; then
  cargo build --locked -p onagents-host
  python3 tests/integration/check_task_tools.py "$target/debug/onagents-host"
fi
python3 tool/check_architecture.py
python3 tool/test_architecture.py
python3 tool/test_progress.py
python3 tool/check_docs.py
python3 tool/test_docs.py
python3 tests/integration/test_account_audit.py
python3 tool/test_supabase_login.py
python3 tool/test_android_signing.py
if [[ "$(uname -s)" == Linux ]]; then
  if python3 -c 'import sys, cryptography; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then
    python3 tool/test_linux_release.py
  else
    echo 'Skipping signed Linux update checks (install Python 3.11+ and cryptography per docs/release.md).'
  fi
fi
if [[ ${1:-} != --skip-ohos ]]; then
  python3 tool/test_ohos_build.py
fi
case "$(uname -s)" in
  Linux|Darwin) python3 tool/test_macos_build.py ;;
esac
