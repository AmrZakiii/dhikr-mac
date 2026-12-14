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
# Universal binary (Apple silicon + Intel). Set DHIKR_ARCHS="arm64" for a faster single-arch build.
ARCHS=(${=DHIKR_ARCHS:-arm64 x86_64})
SLICES=()
for arch in $ARCHS; do
  swiftc -sdk "$SDK" -target $arch-apple-macos14.0 -swift-version 5 -parse-as-library -module-name Dhikr "${OPT[@]}" \
    $(find DhikrCore Dhikr -name '*.swift') -o "build/Dhikr-$arch"
  SLICES+=("build/Dhikr-$arch")
done
lipo -create $SLICES -output "$APP/Contents/MacOS/Dhikr" && rm -f $SLICES
cp Dhikr/Resources/Info.plist "$APP/Contents/Info.plist"
for l in Dhikr/Resources/*.lproj(N); do cp -R "$l" "$APP/Contents/Resources/"; done
if [[ -d Dhikr/Resources/AppIcon.iconset ]]; then iconutil -c icns Dhikr/Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; fi
for f in Dhikr/Resources/*.png(N) Dhikr/Resources/*.pdf(N); do cp "$f" "$APP/Contents/Resources/"; done
codesign --force --sign - --timestamp=none "$APP"
echo "Built $APP ($CONFIG)"
