#!/usr/bin/env bash
# Builds NotchPrayer.app (release) next to this script and optionally launches it.
#   ./build.sh          build only
#   ./build.sh run      build, then (re)launch
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BINDIR="$(swift build -c release --show-bin-path)"
BIN="$BINDIR/NotchPrayer"

APP="build/Halo Prayer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/NotchPrayer"
cp Support/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Support/WhatsNew.md "$APP/Contents/Resources/WhatsNew.md"
# Sparkle (the updater) ships inside the app; it is signed first, then the app around it.
mkdir -p "$APP/Contents/Frameworks"
ditto "$BINDIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP/Contents/Frameworks/Sparkle.framework" >/dev/null
codesign --force --sign - "$APP" >/dev/null
echo "Built: $PWD/$APP"

if [[ "${1:-}" == "run" ]]; then
  pkill -x NotchPrayer 2>/dev/null || true
  sleep 0.3
  open "$APP"
fi
