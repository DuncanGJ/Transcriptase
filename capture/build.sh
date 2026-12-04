#!/bin/sh
# Builds capture/build/Capture.app. Run it with: open capture/build/Capture.app
set -eu
cd "$(dirname "$0")"
app=build/Capture.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
swiftc -swift-version 5 -parse-as-library -O Capture.swift -o "$app/Contents/MacOS/Capture"
# macOS only remembers the camera permission for a signed app.
codesign --force --sign - "$app"
echo "Built $(pwd)/$app"
