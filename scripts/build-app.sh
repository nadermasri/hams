#!/bin/zsh
# Builds Hams.app into ./build. Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Hams"

APP="build/Hams.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Hams"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Sign with a stable identity if one exists (keeps macOS permissions across rebuilds),
# otherwise ad-hoc sign (macOS may ask for permissions again after each rebuild).
IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID|Hams Local/ {print $2; exit}')"
codesign --force --deep --sign "${IDENTITY:--}" "$APP"

echo "Built $APP (signed with: ${IDENTITY:-ad-hoc})"
