#!/usr/bin/env bash
# Node-API runs the same C++ entry points and asynchronous callbacks on Linux.
# The OHOS SDK check below separately links the actual ARM64 shared library.
set -euo pipefail
cd "$(dirname "$0")/.."
cpp=apps/client/ohos/entry/src/main/cpp
if [[ -n "${OHOS_NATIVE_HOME:-}" ]]; then
  sdk=$OHOS_NATIVE_HOME
  cm="$sdk/build-tools/cmake/bin"
  build=${ONAGENTS_OHOS_BUILD:-"$PWD/target/ohos-bridge"}
  "$cm/cmake" -S "$cpp" -B "$build" -G Ninja -DCMAKE_MAKE_PROGRAM="$cm/ninja" \
    -DCMAKE_TOOLCHAIN_FILE="$sdk/build/cmake/ohos.toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release -DOHOS_STL=c++_static -DOHOS_ARCH=arm64-v8a
  "$cm/cmake" --build "$build" --target onagents_harness
  obj="$build/libonagents_harness.so"
  "$sdk/llvm/bin/llvm-readelf" -h "$obj" >"$build/elf.txt"
  grep -q 'Machine:.*AArch64' "$build/elf.txt"
  "$sdk/llvm/bin/llvm-nm" "$obj" >"$build/linked.txt"
  for symbol in oa_mobile_v1_{enter,leave,exchange,restart} sqlite3_open_v2; do
    grep -Eq "[[:space:]][tT] ${symbol}$" "$build/linked.txt"
  done
  grep -Eq ' U napi_module_register$' "$build/linked.txt"
  echo 'PASS  ARM64 N-API shared library includes the Rust Harness and SQLite'
fi

node_include=${NODE_INCLUDE:-"$(dirname "$(command -v node)")/../include/node"}
[[ -f "$node_include/node_api.h" ]] || { echo 'Set NODE_INCLUDE to the Node.js headers.' >&2; exit 2; }
cargo build --locked -p onagents-mobile -p onagents-host
target=$(cargo metadata --locked --no-deps --format-version 1 |
  python3 -c 'import json,sys;print(json.load(sys.stdin)["target_directory"])')
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/workspace" "$tmp/queue"
"${CXX:-c++}" -fPIC -shared -std=c++17 -Wall -Wextra -Werror -DONAGENTS_NODE_TEST \
  -I"$node_include" -Icrates/mobile/include "$cpp/harness_napi.cpp" \
  "$target/debug/libonagents_mobile.a" -pthread -ldl -lm -o "$tmp/harness.node"
export OA_TEST_ADDON="$tmp/harness.node" OA_TEST_DRIVER="$PWD/tests/integration/ohos_controller.mjs"
node "$OA_TEST_DRIVER" "$OA_TEST_ADDON" "$tmp/workspace" --verify
for source in HarnessQueue GitHubURL SessionStore; do
  cp "$cpp/../ets/entryability/$source.ets" "$tmp/$source.mts"
done
cp tests/integration/ohos_lifecycle.mjs "$tmp/"
node "$tmp/ohos_lifecycle.mjs" "$OA_TEST_ADDON" "$tmp/queue"
cat > "$tmp/foreground" <<'SH'
#!/bin/sh
exec node "$OA_TEST_DRIVER" "$OA_TEST_ADDON" "$1"
SH
chmod +x "$tmp/foreground"
cd tests/integration
dart run controller_smoke.dart "$target/debug/onagents-host" "$tmp/foreground"
