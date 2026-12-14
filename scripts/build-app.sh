#!/bin/zsh
# Builds build/Dhikr.app without Xcode: swiftc + manual bundle + ad-hoc codesign.
# Usage: scripts/build-app.sh [debug|release]   (default release)
set -e
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
APP=build/Dhikr.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
OPT=(-O); [[ $CONFIG == debug ]] && OPT=(-Onone -g -D DEBUG)
swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library -module-name Dhikr "${OPT[@]}" \
  $(find DhikrCore Dhikr -name '*.swift') -o "$APP/Contents/MacOS/Dhikr"
cp Dhikr/Resources/Info.plist "$APP/Contents/Info.plist"
for l in Dhikr/Resources/*.lproj(N); do cp -R "$l" "$APP/Contents/Resources/"; done
if [[ -d Dhikr/Resources/AppIcon.iconset ]]; then iconutil -c icns Dhikr/Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; fi
for f in Dhikr/Resources/*.png(N) Dhikr/Resources/*.pdf(N); do cp "$f" "$APP/Contents/Resources/"; done
codesign --force --sign - --timestamp=none "$APP"
echo "Built $APP ($CONFIG)"
