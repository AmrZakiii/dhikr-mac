#!/bin/zsh
# Renders the programmatic promo video for Dhikr using real SwiftUI views.
# Usage: scripts/make-promo.sh [ar|en] (default: both)
set -e
cd "$(dirname "$0")/.."

LANG_ARG="${1:-both}"
case "$LANG_ARG" in
  ar) LANGS=(ar) ;;
  en) LANGS=(en) ;;
  both|"") LANGS=(ar en) ;;
  *)
    echo "Usage: scripts/make-promo.sh [ar|en]" >&2
    exit 1
    ;;
esac

SDK=${DHIKR_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# Resources so L10n can find .strings: run the binary from inside a fake bundle.
mkdir -p "$T/Promo.app/Contents/MacOS" "$T/Promo.app/Contents/Resources"
for l in Dhikr/Resources/*.lproj(N); do
  cp -R "$l" "$T/Promo.app/Contents/Resources/"
done
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string app.dhikr.promo" "$T/Promo.app/Contents/Info.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string 1.0" "$T/Promo.app/Contents/Info.plist" >/dev/null

swiftc -sdk "$SDK" -target arm64-apple-macos14.0 -swift-version 5 -parse-as-library -module-name Dhikr -D SNAPSHOT -D PROMO -Onone \
  $(find DhikrCore Dhikr -name '*.swift') scripts/promo/PromoMain.swift -o "$T/Promo.app/Contents/MacOS/Promo"

ICON_PATH="$PWD/Dhikr/Resources/AppIcon.iconset/icon_512x512@2x.png"
mkdir -p build/promo

for lang in "${LANGS[@]}"; do
  FRAMES_DIR="$PWD/build/promo/frames-$lang"
  OUT_MP4="$PWD/build/promo/dhikr-promo-$lang.mp4"
  rm -rf "$FRAMES_DIR"
  mkdir -p "$FRAMES_DIR"

  "$T/Promo.app/Contents/MacOS/Promo" "$FRAMES_DIR" "$lang" "$ICON_PATH"

  ffmpeg -y -framerate 30 -i "$FRAMES_DIR/f%05d.png" \
    -c:v libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart \
    "$OUT_MP4"

  echo "Built $OUT_MP4"
done
