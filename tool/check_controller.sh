#!/usr/bin/env bash
# Real account controller -> mobile C ABI -> independent desktop Hosts.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ($# == 1 && $1 != --one-desktop && $1 != --revision-only && $1 != --resume-only) ]]; then
  echo 'usage: tool/check_controller.sh [--one-desktop|--revision-only|--resume-only]' >&2
  exit 2
fi
unset SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_DB_URL ONAGENTS_LIVE_SESSION
case "$(uname -s)" in
  Linux) libs=(-ldl -lm) ;;
  Darwin) libs=(-framework Network -lresolv -framework Security -framework CoreFoundation -framework SystemConfiguration -liconv) ;;
  *) echo 'Run this test on Linux or macOS.' >&2; exit 1 ;;
esac
cargo build -p onagents-mobile -p onagents-host --locked --features onagents-mobile/controller-test
target=$(cargo metadata --locked --no-deps --format-version 1 |
    python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
# Keep fixture sockets under Darwin's 103-byte Unix socket path limit.
if [[ $(uname -s) == Darwin ]]; then
  tmp=$(mktemp -d /private/tmp/oa-ctrl.XXXXXXXX)
  export TMPDIR="$tmp"
else
  tmp=$(mktemp -d)
fi
export OA_IROH_TEST_DIR="$tmp"
trap 'rm -rf "$tmp"' EXIT
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -pthread -Icrates/mobile/include \
  tests/integration/foreground.c "$target/debug/libonagents_mobile.a" "${libs[@]}" -o "$tmp/foreground"
cd tests/integration
if [[ ! -f .dart_tool/package_config.json ]]; then flutter pub get --enforce-lockfile; fi
dart --packages=.dart_tool/package_config.json controller_smoke.dart "$target/debug/onagents-host" "$@" "$tmp/foreground"
if [[ ${1:-} == --revision-only ]]; then
  dart --packages=.dart_tool/package_config.json account_smoke.dart --group-revision-only "$target/debug/onagents-host"
fi
