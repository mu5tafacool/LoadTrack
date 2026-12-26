#!/bin/bash
# Builds LoadTrack from source and installs it in /Applications.
# Needs only Apple's Command Line Tools, not Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install || true
    echo "Apple's Command Line Tools are needed. Finish their installation, then run this again."
    exit 1
fi

# Built outside the project, so no second copy of the app stays behind.
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
app="$build/LoadTrack.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$build/AppIcon.iconset"

echo "Building..."
xcrun swiftc -O -swift-version 6 -module-name LoadTrack -target "$(uname -m)-apple-macos14.0" \
    -o "$app/Contents/MacOS/LoadTrack" Core/*.swift App/*.swift

icons=App/Assets.xcassets/AppIcon.appiconset
for size in 16 32 128 256 512; do
    cp "$icons/$size.png" "$build/AppIcon.iconset/icon_${size}x${size}.png"
    cp "$icons/$((size * 2)).png" "$build/AppIcon.iconset/icon_${size}x${size}@2x.png"
done
iconutil --convert icns --output "$app/Contents/Resources/AppIcon.icns" "$build/AppIcon.iconset"

version=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>LoadTrack</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.mu5tafacool.LoadTrack</string>
    <key>CFBundleName</key><string>LoadTrack</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"

pkill -x LoadTrack && sleep 1 || true
rm -rf /Applications/LoadTrack.app
ditto "$app" /Applications/LoadTrack.app
open /Applications/LoadTrack.app
echo "Installed /Applications/LoadTrack.app"
