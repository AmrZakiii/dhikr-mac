#!/bin/zsh
# Renders Dhikr/Resources/AppIcon.iconset from scripts/IconRenderer.swift (vector drawing, no bitmap assets).
set -e
cd "$(dirname "$0")/.."
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
T=$(mktemp -d)
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -parse-as-library scripts/IconRenderer.swift -o "$T/render"
rm -rf Dhikr/Resources/AppIcon.iconset; mkdir -p Dhikr/Resources/AppIcon.iconset
"$T/render" Dhikr/Resources/AppIcon.iconset
iconutil -c icns Dhikr/Resources/AppIcon.iconset -o "$T/AppIcon.icns" && echo "iconset OK"
