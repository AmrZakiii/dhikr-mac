#!/bin/zsh
# Renders registered SwiftUI views to build/snapshots/*.png (ar/en × light/dark). Usage: scripts/snapshot.sh [nameFilter]
set -e
cd "$(dirname "$0")/.."
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
T=$(mktemp -d)
# Resources so L10n can find .strings: run the binary from inside a fake bundle.
mkdir -p "$T/Snap.app/Contents/MacOS" "$T/Snap.app/Contents/Resources"
for l in Dhikr/Resources/*.lproj(N); do cp -R "$l" "$T/Snap.app/Contents/Resources/"; done
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string app.dhikr.snapshot" "$T/Snap.app/Contents/Info.plist" >/dev/null
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library -module-name Dhikr -D SNAPSHOT -Onone \
  $(find DhikrCore Dhikr -name '*.swift') scripts/snapshot/SnapshotMain.swift -o "$T/Snap.app/Contents/MacOS/Snap"
mkdir -p build/snapshots
"$T/Snap.app/Contents/MacOS/Snap" "$PWD/build/snapshots" "${1:-}"
