#!/usr/bin/env bash
# Builds dist/Droplets.app, which can be double-clicked and copied to another
# Mac (macOS 26 or later, Apple silicon). It is signed for this Mac only: on
# another one, open it the first time from System Settings > Privacy & Security.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="dist/Droplets.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Droplets "$app/Contents/MacOS/Droplets"
cp LICENSE "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Droplets</string>
    <key>CFBundleIdentifier</key><string>local.droplets</string>
    <key>CFBundleName</key><string>Droplets</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "built $app"
