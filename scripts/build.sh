#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Codex Panel.app"
bundle_id="${CODEX_PANEL_BUNDLE_ID:-app.codexpanel.local}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
build_flags=(-c release)
if [[ "${1:-}" == "--universal" ]]; then
    build_flags+=(--arch arm64 --arch x86_64)
elif [[ $# -ne 0 ]]; then
    printf 'Usage: %s [--universal]\n' "$0" >&2
    exit 2
fi
swift build "${build_flags[@]}"
bin_path="$(swift build "${build_flags[@]}" --show-bin-path)"
swift scripts/Icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp scripts/Info.plist "$app/Contents/"
cp "$bin_path/CodexPanel" "$app/Contents/MacOS/"
# Remove compiler debug paths from distributed binaries.
strip -S "$app/Contents/MacOS/CodexPanel"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --identifier "$bundle_id" "$app"
codesign --verify --strict --verbose=1 "$app"
echo "$PWD/$app"
