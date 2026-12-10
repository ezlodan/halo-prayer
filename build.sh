#!/usr/bin/env bash
# Builds NotchPrayer.app (release) next to this script and optionally launches it.
#   ./build.sh          build only
#   ./build.sh run      build, then (re)launch
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/NotchPrayer"

APP="build/Notch Prayer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/NotchPrayer"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "Built: $PWD/$APP"

if [[ "${1:-}" == "run" ]]; then
  pkill -x NotchPrayer 2>/dev/null || true
  sleep 0.3
  open "$APP"
fi
