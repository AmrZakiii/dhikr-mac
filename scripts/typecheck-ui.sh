#!/bin/zsh
# Type-checks all app + core sources (no link). Fast feedback for UI workers.
set -e
cd "$(dirname "$0")/.."
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library -module-name Dhikr -typecheck \
  $(find DhikrCore Dhikr -name '*.swift') && echo "TYPECHECK OK"
