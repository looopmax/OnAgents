#!/usr/bin/env bash
# Run the real Windows binaries in a disposable Wine prefix. Never attach to
# a developer's running desktop or touch their DPAPI store.
set -euo pipefail
cd "$(dirname "$0")/.."
triple=x86_64-pc-windows-gnu
cxx=${CXX_WINDOWS:-x86_64-w64-mingw32-g++-posix}
wine=${WINE_BIN:-wine}
server=${WINESERVER:-wineserver}
for bin in "$cxx" "$wine" "$server" cargo python3 dart timeout; do
  command -v "$bin" >/dev/null || { echo "Missing $bin" >&2; exit 1; }
done
target=$(cargo metadata --locked --no-deps --format-version 1 |
    python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
native=${ONAGENTS_TEST_NATIVE_HOST:-}
if [[ -z "$native" ]]; then
  cargo build --locked -p onagents-host
  native="$target/debug/onagents-host"
fi
[[ "$native" = /* && -x "$native" ]] || { echo 'Expected an absolute native Host path.' >&2; exit 1; }
cargo build --locked --target "$triple" -p onagents-host
tmp=$(mktemp -d)
tmp=$(cd "$tmp" && pwd -P)
export WINEPREFIX="$tmp/profile" WINEARCH=win64 WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
cleanup() {
  if [[ -d "$WINEPREFIX" ]]; then
    "$server" -k || true
    "$server" -w || true
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT

runner=apps/client/windows/runner
tests=tests/integration
flags=(-DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0a00 -DNOMINMAX -Wall -Wextra
  -Werror -std=c++17 -static -Icrates/mobile/include "-I$runner")
cp "$target/$triple/debug/onagents-host.exe" "$tmp/"
"$cxx" "${flags[@]}" "$runner/session_store.cpp" "$tests/windows_login.cpp" \
  -o "$tmp/login.exe" -lcrypt32 -lshell32 -lole32 -luuid
"$cxx" "${flags[@]}" -c "$runner/harness_pipe.cpp" -o "$tmp/pipe.o"
"$cxx" "${flags[@]}" "$tmp/pipe.o" "$tests/windows_pipe.cpp" \
  -o "$tmp/onagents.exe" -ladvapi32
cp "$tmp/onagents.exe" "$tmp/other.exe"
(cd "$tmp" && timeout 60 "$wine" login.exe && timeout 45 "$wine" onagents.exe)

# Keep the production executable name. A differently named program must be
# rejected by the server before the first command.
"$cxx" "${flags[@]}" "$tmp/pipe.o" "$tests/windows_controller.cpp" \
  -o "$tmp/onagents.exe" -ladvapi32
export OA_WINE_TEST_BIN="$wine" OA_WINE_TEST_CLIENT="$tmp/onagents.exe"
cat > "$tmp/foreground" <<'SH'
#!/bin/sh
exec "$OA_WINE_TEST_BIN" "$OA_WINE_TEST_CLIENT"
SH
chmod +x "$tmp/foreground"
cd "$tests"
dart run controller_smoke.dart "$native" "$tmp/foreground"
