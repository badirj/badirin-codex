#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Codex Panel.app"
bundle_id="${CODEX_PANEL_BUNDLE_ID:-app.codexpanel.local}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
swift build -c release
swift scripts/Icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp scripts/Info.plist "$app/Contents/"
cp .build/release/CodexPanel "$app/Contents/MacOS/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --identifier "$bundle_id" "$app"
codesign --verify --strict --verbose=1 "$app"
echo "$PWD/$app"
