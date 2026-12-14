#!/bin/zsh
# Compiles DhikrCore/Domain + DhikrCoreTests/Domain*Tests.swift with plain swiftc and the XCTest shim.
# Interim runner while full Xcode is unavailable; `xcodebuild test` is the real test command.
set -e
cd "$(dirname "$0")/.."
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
OUT=$(mktemp -d)/domaintests
# Tests use `@testable import DhikrCore`; strip that line since everything is one module here.
TMP=$(mktemp -d)
for f in DhikrCoreTests/Domain*Tests.swift; do
  sed -e 's/^@testable import DhikrCore//' -e 's/^import DhikrCore//' -e 's/^import XCTest/import Foundation/' "$f" > "$TMP/$(basename $f)"
done
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library \
  DhikrCore/Domain/*.swift scripts/xctest-shim/XCTestShim.swift "$TMP"/*.swift -o "$OUT"
"$OUT"
