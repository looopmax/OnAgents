#!/usr/bin/env bash
# Supply Xcode's distribution exporter with the capabilities of an unsigned archive.
# Usage: bash tool/prepare_ios_entitlements.sh Runner.app Runner.entitlements TEAM_ID
set -euo pipefail
app=$1
source_plist=$2
team=$3
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
[[ "$bundle" == dev.looopmax.onagents && "$team" =~ ^[A-Z0-9]{10}$ ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ent="$work/Runner.xcent"
cp "$source_plist" "$ent"
plutil -insert application-identifier -string "$team.$bundle" "$ent"
plutil -insert 'com\.apple\.developer\.team-identifier' -string "$team" "$ent"
# Only the outer signature carries the app capabilities. Xcode replaces these
# temporary signatures using the distribution profile during export.
for framework in "$app"/Frameworks/*.framework; do
  codesign --force --sign - --timestamp=none "$framework"
done
codesign --force --sign - --timestamp=none --generate-entitlement-der --entitlements "$ent" "$app"
codesign --verify --deep --strict "$app"
codesign -d --entitlements - --xml "$app" | python3 -c '
import plistlib,sys
ent = plistlib.loads(sys.stdin.buffer.read())
if ent.get("com.apple.developer.applesignin") != ["Default"]:
    sys.exit("Missing Apple login entitlement before export")
print("Archive contains Apple login entitlement")
'
