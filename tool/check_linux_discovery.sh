#!/usr/bin/env bash
# Run two packaged Harnesses over an isolated virtual Ethernet link.
# No root privileges, real LAN, multicast router or model are needed.
set -euo pipefail
if [[ $# != 1 || ! -x $1 || ! -f $1 ]]; then
  echo "usage: $0 /path/to/OnAgents/onagents-host" >&2
  exit 2
fi
host="$(realpath "$1")"
cd "$(dirname "$0")/../tests/integration"
test -f .dart_tool/package_config.json || { echo 'Run flutter pub get in tests/integration first.' >&2; exit 2; }

# Keep *all* network setup inside a fresh user and network namespace.
# If unshare is unavailable, fail without falling back to the user's network.
exec unshare --user --map-root-user --net bash -eu -o pipefail -s -- "$host" <<'ISOLATED'
root="$(mktemp -d /tmp/oa-link-XXXXXXXX)"
left="" right=""
cleanup() {
  for pid in "$left" "$right"; do
    if [[ -n $pid ]]; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
    fi
  done
  rm -rf -- "$root"
}
trap cleanup EXIT
mkdir -m 700 "$root/a" "$root/b"
HOME="$root/a" XDG_DATA_HOME="$root/a/.local/share" "$1" &
left=$!
HOME="$root/b" XDG_DATA_HOME="$root/b/.local/share" unshare --net "$1" &
right=$!
a="$root/a/.local/share/onagents/host.sock"
b="$root/b/.local/share/onagents/host.sock"
for _ in {1..200}; do
  [[ -S $a && -S $b ]] && break
  kill -0 "$left" "$right"
  sleep 0.05
done
[[ -S $a && -S $b ]] || { echo 'Missing Harness socket.' >&2; exit 1; }
[[ ! /proc/$left/ns/net -ef /proc/$right/ns/net ]] || { echo 'Network isolation failed.' >&2; exit 1; }
ip link add oa-a type veth peer name oa-b
ip link set oa-b netns "$right"
for pair in "$left:oa-a:1" "$right:oa-b:2"; do
  IFS=: read -r pid dev octet <<< "$pair"
  run=(nsenter --target "$pid" --net -- ip)
  "${run[@]}" link set lo up
  "${run[@]}" addr add "192.168.44.$octet/24" dev "$dev"
  "${run[@]}" link set "$dev" up
  "${run[@]}" route add 239.255.76.65/32 dev "$dev"
done
dart --packages=.dart_tool/package_config.json discovery_smoke.dart "$a" "$b"
ISOLATED
