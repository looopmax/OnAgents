#!/usr/bin/env bash
# Use the pinned protoc_plugin from protocols/README.md. Never edit the tree.
set -euo pipefail
cd "$(dirname "$0")/.."
temporary="$(mktemp -d)"
trap 'rm -rf -- "$temporary"' EXIT
mkdir "$temporary/client" "$temporary/demo"
protoc -Iprotocols --dart_out="$temporary/client" protocols/agent_ui.proto protocols/local.proto
protoc -Iprotocols --dart_out="$temporary/demo" protocols/demo.proto
diff -ru packages/client_sdk/lib/src/generated "$temporary/client"
diff -ru packages/demo/lib/src/generated "$temporary/demo"
echo 'PASS  Generated Dart bindings match the protobuf sources'
