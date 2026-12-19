#!/bin/sh
set -eu
cd "$(dirname "$0")"
APP="build/Display Disconnect.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -module-cache-path /tmp/display-disconnect-swift-cache Scripts/generate-icon.swift -o build/generate-icon -framework AppKit
build/generate-icon build
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -module-cache-path /tmp/display-disconnect-swift-cache Sources/main.swift -o "$APP/Contents/MacOS/DisplayDisconnect" -framework AppKit -framework CoreGraphics -framework IOKit
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "$APP"
