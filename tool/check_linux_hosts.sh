#!/usr/bin/env bash
# Three independent installations, one private Ethernet bridge, no WAN.
set -euo pipefail
mode=service
case "${1:-}" in
  --client) mode=client; shift ;;
  --delivery) mode=delivery; shift ;;
  --reconnect) mode=reconnect; shift ;;
  --delivery-ui) mode=delivery-ui; shift ;;
esac
if [[ $# != 1 || ! -x $1 || ! -f $1 ]]; then
  echo "usage: $0 [--client|--delivery|--delivery-ui|--reconnect] /path/to/OnAgents/onagents-host" >&2
  exit 2
fi
host=$(realpath "$1")
cd "$(dirname "$0")/../tests/integration"
test -f .dart_tool/package_config.json || { echo 'Run flutter pub get in tests/integration first.' >&2; exit 2; }
exec unshare --user --map-root-user --net bash -eu -o pipefail -s -- "$host" "$mode" <<'ISOLATED'
root=$(mktemp -d /tmp/oa-hosts-XXXXXXXX)
pids=()
cleanup() {
  for pid in "${pids[@]}"; do
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
  rm -rf -- "$root"
}
trap cleanup EXIT
ip link add space0 type bridge
ip link set space0 up
for n in 1 2 3; do
  # Keep the network namespace alive when the tested process is killed.
  unshare --net tail -f /dev/null &
  pid=$!
  pids+=("$pid")
  for _ in {1..100}; do
    [[ -e /proc/$pid/ns/net && ! /proc/$pid/ns/net -ef /proc/self/ns/net ]] && break
    sleep 0.02
  done
  [[ ! /proc/$pid/ns/net -ef /proc/self/ns/net ]]
  ip link add "lan$n" type veth peer name host0
  ip link set host0 netns "$pid"
  ip link set "lan$n" master space0
  ip link set "lan$n" up
  run=(nsenter --target "$pid" --net -- ip)
  "${run[@]}" link set lo up
  "${run[@]}" addr add "192.168.88.$n/24" dev host0
  "${run[@]}" link set host0 up
  # QUIC association must also work when multicast discovery is unavailable.
  [[ -z $("${run[@]}" route show default) ]]
done
if [[ $2 == client || $2 == delivery-ui ]]; then
  # The Flutter runner needs local loopback for its VM service.
  ip link set lo up
  export OA_TEST_HOST="$1" OA_TEST_ROOT="$root" OA_TEST_NAMESPACES="${pids[*]}"
  test_file=hosts_ui_test.dart
  if [[ $2 == delivery-ui ]]; then test_file=delivery_ui_test.dart; fi
  flutter test --no-pub --reporter expanded "$test_file"
elif [[ $2 == reconnect ]]; then
  dart --packages=.dart_tool/package_config.json recovery_smoke.dart "$1" "$root" "${pids[@]}"
elif [[ $2 == delivery ]]; then
  dart --packages=.dart_tool/package_config.json delivery_smoke.dart "$1" "$root" "${pids[@]}"
else
  dart --packages=.dart_tool/package_config.json hosts_smoke.dart "$1" "$root" "${pids[@]}"
fi
ISOLATED
