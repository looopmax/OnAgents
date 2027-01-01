#!/usr/bin/env bash
# Build the Flutter client and a separate sandbox-inheriting Rust executable.
# For distribution set ONAGENTS_MACOS_SIGN_IDENTITY to a Developer ID Application
# identity and pass --release. Notarization is a separate, explicit operation.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="$ROOT/apps/client"
RUNNER="$CLIENT/macos/Runner"
MODE=debug
for arg in "$@"; do
  case "$arg" in
    --release) MODE=release ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done
FLUTTER="${FLUTTER_BIN:-${FLUTTER_ROOT:+$FLUTTER_ROOT/bin/flutter}}"
FLUTTER="${FLUTTER:-flutter}"
export PATH="${HOME}/.cargo/bin:$PATH"
IDENTITY="${ONAGENTS_MACOS_SIGN_IDENTITY:--}"
SIGN=(--force --sign "$IDENTITY")
CARGO_ARGS=(build --locked -p onagents-host)
UPDATER_CARGO_ARGS=(build --locked -p onagents-updater)
FLUTTER_ARGS=(build macos "--$MODE" --no-pub)
if [[ "$MODE" == release ]]; then
  CARGO_ARGS+=(--release)
  UPDATER_CARGO_ARGS+=(--release)
  PROFILE=Release
  if [[ "${ONAGENTS_MACOS_SANDBOX:-1}" == "0" ]]; then
    ENT="$RUNNER/Distribution.entitlements"
    HOST_ENT="$RUNNER/DistributionHarness.entitlements"
  else
    ENT="$RUNNER/Release.entitlements"
    HOST_ENT="$RUNNER/Harness.entitlements"
  fi
  if [[ "$IDENTITY" != - ]]; then SIGN+=(--options runtime --timestamp); fi
else
  if [[ "$IDENTITY" != - ]]; then
    echo 'A distribution signing identity requires --release.' >&2
    exit 2
  fi
  PROFILE=Debug
  ENT="$RUNNER/DebugProfile.entitlements"
  HOST_ENT="$RUNNER/Harness.entitlements"
fi
UPDATER_ENT="$HOST_ENT"
if [[ -n "${HOST_FEATURES:-}" ]]; then CARGO_ARGS+=(--features "$HOST_FEATURES"); fi
if [[ -n "${ONAGENTS_EXTRA_DART_DEFINE:-}" ]]; then
  FLUTTER_ARGS+=("--dart-define=$ONAGENTS_EXTRA_DART_DEFINE")
fi
if [[ -n "${ONAGENTS_AUTH_CONFIG:-}" ]]; then
  config=$(python3 "$ROOT/tool/client_config.py" "$ONAGENTS_AUTH_CONFIG")
  FLUTTER_ARGS+=("--dart-define-from-file=$config")
elif [[ "$IDENTITY" != - ]]; then
  echo 'A signed release needs ONAGENTS_AUTH_CONFIG.' >&2
  exit 2
fi

cd "$ROOT"
(cd "$CLIENT" && "$FLUTTER" pub get --enforce-lockfile && "$FLUTTER" "${FLUTTER_ARGS[@]}")
APP="$CLIENT/build/macos/Build/Products/$PROFILE/OnAgents.app"
BIN="$APP/Contents/MacOS"
HOST="$BIN/onagents-host"
# Flutter normally builds universal release apps. Never ship an Intel window
# with only an ARM helper (or vice versa). Honor Xcode's actual build slices.
read -r -a slices <<< "$(lipo -archs "$BIN/OnAgents")"
[[ ${#slices[@]} -gt 0 ]] || { echo 'Missing macOS app slices.' >&2; exit 1; }
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
sources=()
updater_sources=()
for arch in "${slices[@]}"; do
  case "$arch" in
    arm64) triple=aarch64-apple-darwin ;;
    x86_64) triple=x86_64-apple-darwin ;;
    *) echo "Unsupported macOS architecture: $arch" >&2; exit 1 ;;
  esac
  cargo "${CARGO_ARGS[@]}" --target "$triple"
  cargo "${UPDATER_CARGO_ARGS[@]}" --target "$triple"
  sources+=("$target/$triple/$MODE/onagents-host")
  updater_sources+=("$target/$triple/$MODE/onagents-updater")
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ ${#sources[@]} == 1 ]]; then
  cp "${sources[0]}" "$tmp/onagents-host"
  cp "${updater_sources[0]}" "$tmp/onagents-updater"
else
  lipo -create "${sources[@]}" -output "$tmp/onagents-host"
  lipo -create "${updater_sources[@]}" -output "$tmp/onagents-updater"
fi
lipo "$tmp/onagents-host" -verify_arch "${slices[@]}"
lipo "$tmp/onagents-updater" -verify_arch "${slices[@]}"
install -m 755 "$tmp/onagents-host" "$HOST"
UPDATER="$BIN/onagents-updater"
install -m 755 "$tmp/onagents-updater" "$UPDATER"

# Sign inside out. Only the child inherits, only the main app gets the
# network entitlements, and neither one receives development JIT in release.
if [[ "$IDENTITY" != - ]]; then
  while IFS= read -r -d '' unit; do
    codesign "${SIGN[@]}" "$unit"
  done < <(find "$APP/Contents/Frameworks" -depth \( -name '*.dylib' -o -name '*.framework' \) -print0)
fi
codesign "${SIGN[@]}" --identifier dev.looopmax.onagents.harness \
  --entitlements "$HOST_ENT" "$HOST"
codesign "${SIGN[@]}" --identifier dev.looopmax.onagents.updater \
  --entitlements "$UPDATER_ENT" "$UPDATER"
# Restricted Apple sign-in must be granted by the main app's own profile.
profile="${ONAGENTS_MACOS_APPLE_PROFILE:-}"
if [[ -n "$profile" ]]; then
  [[ "$IDENTITY" != - ]] || { echo 'Apple login requires a signed build.' >&2; exit 1; }
  security cms -D -i "$profile" -o "$tmp/profile.plist"
  python3 - "$tmp/profile.plist" "$ENT" "$tmp/apple.plist" <<'PYPROFILE'
import datetime, plistlib, sys
with open(sys.argv[1], 'rb') as file:
    profile = plistlib.load(file)
with open(sys.argv[2], 'rb') as file:
    entitlements = plistlib.load(file)
grant = profile['Entitlements']
team = profile['TeamIdentifier'][0]
app = profile['ApplicationIdentifierPrefix'][0] + '.dev.looopmax.onagents'
if ('OSX' not in profile.get('Platform', []) or
        profile['ExpirationDate'] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None) or
        grant.get('com.apple.application-identifier') != app or
        grant.get('com.apple.developer.team-identifier') != team or
        'Default' not in grant.get('com.apple.developer.applesignin', [])):
    raise SystemExit('Expected a valid OnAgents macOS profile granting Sign in with Apple')
entitlements.update({'com.apple.application-identifier': app,
                     'com.apple.developer.team-identifier': team,
                     'com.apple.developer.applesignin': ['Default']})
with open(sys.argv[3], 'wb') as file:
    plistlib.dump(entitlements, file)
PYPROFILE
  install -m 644 "$profile" "$APP/Contents/embedded.provisionprofile"
  ENT="$tmp/apple.plist"
fi
codesign "${SIGN[@]}" --entitlements "$ENT" "$APP"
codesign --verify --strict "$HOST"
codesign --verify --strict "$UPDATER"
codesign --verify --deep --strict "$APP"
echo "Built $PROFILE (${slices[*]}): $APP"
if [[ "$IDENTITY" == - ]]; then echo 'Local ad-hoc signature. Not a distribution build.'; fi
