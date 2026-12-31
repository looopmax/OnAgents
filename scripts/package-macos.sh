#!/bin/bash
# Usage: scripts/package-macos.sh dist/native/macos
# Package the signed OnAgents.app from the native build without re-signing it.
set -euo pipefail
cd "${1:?Expected the macOS artifact directory}"
shopt -s nullglob
archives=(OnAgents-*-macos-*.zip)
if [[ ${#archives[@]} -ne 1 ]]; then
  echo "Expected one OnAgents macOS ZIP in $PWD" >&2
  exit 1
fi

dmg="${archives[0]%.zip}.dmg"
work=$(mktemp -d "$PWD/.package-macos.XXXXXX")
mountpoint="$work/mounted"
mounted=false
cleanup() {
  if $mounted; then
    hdiutil detach "$mountpoint" || return 1
  fi
  rm -rf "$work"
}
trap cleanup EXIT

ditto -x -k "${archives[0]}" "$work/unpacked"
mkdir "$work/volume"
mv "$work/unpacked/OnAgents.app" "$work/volume/"
ln -s /Applications "$work/volume/Applications"
hdiutil create -volname OnAgents -srcfolder "$work/volume" -format UDZO "$work/$dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$mountpoint" "$work/$dmg"
mounted=true
[[ $(readlink "$mountpoint/Applications") == /Applications ]]
codesign --verify --deep --strict --verbose "$mountpoint/OnAgents.app"
hdiutil detach "$mountpoint"
mounted=false

(cd "$work" && shasum -a 256 "$dmg" > SHA256SUMS)
mv "$work/$dmg" "$work/SHA256SUMS" .
