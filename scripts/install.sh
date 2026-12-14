#!/bin/zsh
# Installs build/Dhikr.app into ~/Applications/Dhikr.app and launches it.
# Usage: scripts/install.sh [--rebuild]
set -e
cd "$(dirname "$0")/.."

REBUILD=0
if [[ "${1:-}" == "--rebuild" ]]; then
  REBUILD=1
fi

if [[ ! -d build/Dhikr.app || $REBUILD -eq 1 ]]; then
  scripts/build-app.sh release
fi

pkill -x Dhikr || true

DEST_DIR="$HOME/Applications"
DEST="$DEST_DIR/Dhikr.app"
mkdir -p "$DEST_DIR"
rm -rf "$DEST"
cp -R build/Dhikr.app "$DEST"

echo "Installed $DEST"
open "$DEST"
