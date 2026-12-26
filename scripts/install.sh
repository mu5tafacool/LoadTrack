#!/bin/bash
# Tests and builds LoadTrack, then installs it in /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || { echo "XcodeGen is missing. Install it with: brew install xcodegen"; exit 1; }

# Built outside the project, so no second copy of the app stays behind.
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

xcodegen generate --quiet
run() {
    xcodebuild -project LoadTrack.xcodeproj -scheme LoadTrack -destination "platform=macOS,arch=$(uname -m)" \
        -derivedDataPath "$build" "$@" >"$build/log.txt" 2>&1 || { grep -E "error:|FAILED" "$build/log.txt"; exit 1; }
}
echo "Testing..."
run test
echo "Building..."
run -configuration Release build

pkill -x LoadTrack && sleep 1 || true
rm -rf /Applications/LoadTrack.app
ditto "$build/Build/Products/Release/LoadTrack.app" /Applications/LoadTrack.app
open /Applications/LoadTrack.app
echo "Installed /Applications/LoadTrack.app"
