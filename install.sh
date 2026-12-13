#!/usr/bin/env bash
# Builds Halo with its desktop widget, signed with your Apple ID, installs it to /Applications
# and launches it. The first time, pick your team in Xcode (Signing & Capabilities) for both
# targets; after that it is remembered in .team (or pass TEAM=XXXXXXXXXX).
set -euo pipefail
cd "$(dirname "$0")"

TEAM="${TEAM:-$(cat .team 2>/dev/null || true)}"
if [[ -z "$TEAM" ]]; then
  TEAM="$(sed -nE 's/.*DEVELOPMENT_TEAM = "?([A-Z0-9]{10})"?;.*/\1/p' Halo.xcodeproj/project.pbxproj 2>/dev/null | head -1)"
fi
if [[ -z "$TEAM" ]]; then
  [[ -d Halo.xcodeproj ]] || xcodegen -q
  echo "No signing team yet: open Halo.xcodeproj, pick your team for Halo and HaloWidget, then run this again."
  exit 1
fi
echo "$TEAM" > .team

xcodegen -q
xcodebuild -project Halo.xcodeproj -scheme Halo -configuration Release -derivedDataPath .build/xcode \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" -quiet build

BUILT=".build/xcode/Build/Products/Release/Halo Prayer.app"
APP="/Applications/Halo Prayer.app"
codesign --verify --deep --strict "$BUILT"
pkill -x NotchPrayer 2>/dev/null || true
sleep 0.5
rm -rf "$APP"
# Moved, not copied: a second copy on disk would register as a second Halo widget.
mv "$BUILT" "$APP"
# macOS restarts the widget when it next needs it; left alone, the old version can keep running.
pkill -x HaloWidget 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$BUILT" 2>/dev/null || true
open "$APP"
echo "Installed: $APP"
