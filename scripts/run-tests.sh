#!/bin/zsh
# Compiles all DhikrCore sources + all DhikrCoreTests with swiftc and runs them under the XCTest shim.
# Interim runner while full Xcode is unavailable (tests are plain XCTest sources).
set -e
cd "$(dirname "$0")/.."
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
WORK=$(mktemp -d)
for f in DhikrCoreTests/*.swift; do
  sed -e 's/^@testable import DhikrCore//' -e 's/^import DhikrCore//' -e 's/^import XCTest/import Foundation/' "$f" > "$WORK/$(basename $f)"
done
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library \
  $(find DhikrCore -name '*.swift') scripts/xctest-shim/XCTestShim.swift "$WORK"/*.swift -o "$WORK/dhikrtests"
"$WORK/dhikrtests"
