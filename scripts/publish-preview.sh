#!/usr/bin/env bash
# Publish all six verified client artifacts. Usage: bash scripts/publish-preview.sh RUN_ID SHA
set -euo pipefail
run=$1
sha=$2
[[ $run =~ ^[0-9]+$ && $sha =~ ^[0-9a-f]{40}$ ]]
tag="preview-${sha:0:12}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/assets"
for target in macos windows ios ios-simulator linux android; do
  dir="$work/$target"
  gh run download "$run" -n "OnAgents-$target-$sha" -D "$dir"
  case "$target" in
    macos|windows)
      (cd "$dir" && shasum -a 256 -c SHA256SUMS)
      if [[ $target == macos ]]; then
        cp "$dir"/*.dmg "$work/assets/"
      else
        cp "$dir"/*.exe "$work/assets/"
      fi ;;
    linux|android)
      (cd "$dir" && shasum -a 256 -c SHA256SUMS)
      if [[ $target == android ]]; then
        cp "$dir"/app-{arm64-v8a,armeabi-v7a,x86_64}-release.apk "$work/assets/"
      else
        cp "$dir"/*.tar.gz "$work/assets/"
      fi ;;
    *)
      (cd "$dir" && jq -er 'select(.status=="candidate") | .artifact | .sha256+"  "+.name' report.json | shasum -a 256 -c -)
      cp "$dir"/*.zip "$work/assets/" ;;
  esac
done
(cd "$work/assets" && test "$(ls -1 | wc -l)" -eq 8 && shasum -a 256 * > SHA256SUMS)
if gh release view "$tag" --json isDraft > "$work/state" 2>/dev/null; then
  jq -e .isDraft "$work/state" >/dev/null || exit 0
  gh release upload "$tag" "$work/assets"/* --clobber
  gh release edit "$tag" --draft=false
else
  gh release create "$tag" "$work/assets"/* --target "$sha" --prerelease \
    --title "OnAgents Preview · ${sha:0:12}" \
    --notes "Build $run · $sha

macOS DMG (ad hoc, not notarized), Windows setup EXE (unsigned), Linux x64, Android preview APKs (three ABIs), iOS simulator and unsigned iOS device archive. Use TestFlight for signed iPhone builds. Verify downloads with SHA256SUMS."
fi
