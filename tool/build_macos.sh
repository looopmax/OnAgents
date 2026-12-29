#!/usr/bin/env bash
# Build the macOS desktop Host and Flutter client bundle, place onagents-host
# adjacent to the app executable, and sign ad-hoc with sandbox entitlements.
# Usage:
#   bash tool/build_macos.sh [--release]
# Env:
#   FLUTTER_BIN   Path to flutter (defaults to `flutter` on PATH; use Flutter 3.41
#                 on machines where Flutter 3.44 breaks lucide_icons 0.257.0).
#   HOST_FEATURES Extra cargo features for onagents-host (e.g. "inference").
#   ONAGENTS_AUTH_CONFIG Optional JSON with only the project URL and publishable key.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="debug"
for arg in "$@"; do
  case "$arg" in
    --release) MODE="release" ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

FLUTTER="${FLUTTER_BIN:-${FLUTTER_ROOT:+$FLUTTER_ROOT/bin/flutter}}"
FLUTTER="${FLUTTER:-flutter}"
export PATH="${HOME}/.cargo/bin:$PATH"

CARGO_ARGS=(build --locked -p onagents-host)
FLUTTER_ARGS=(build macos)
if [[ -n "${ONAGENTS_AUTH_CONFIG:-}" ]]; then
  config=$(python3 "$ROOT/tool/client_config.py" "$ONAGENTS_AUTH_CONFIG")
  FLUTTER_ARGS+=("--dart-define-from-file=$config")
fi
if [ "$MODE" = "release" ]; then
  CARGO_ARGS+=(--release)
  FLUTTER_ARGS+=(--release)
  PROFILE="Release"
  HOST_SRC="$ROOT/target/release/onagents-host"
else
  PROFILE="Debug"
  HOST_SRC="$ROOT/target/debug/onagents-host"
fi
if [ -n "${HOST_FEATURES:-}" ]; then
  CARGO_ARGS+=(--features "$HOST_FEATURES")
fi

(cd "$ROOT" && cargo "${CARGO_ARGS[@]}")
(cd "$ROOT/apps/client" && "$FLUTTER" "${FLUTTER_ARGS[@]}")

APP="$ROOT/apps/client/build/macos/Build/Products/$PROFILE/OnAgents.app"
ENT="$ROOT/apps/client/macos/Runner/$PROFILE.entitlements"
cp "$HOST_SRC" "$APP/Contents/MacOS/onagents-host"
chmod 755 "$APP/Contents/MacOS/onagents-host"
codesign --force --sign - --entitlements "$ENT" "$APP"
codesign --verify --strict "$APP"
echo "Built and signed: $APP"
