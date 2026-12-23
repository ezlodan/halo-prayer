#!/usr/bin/env bash
# Packs an app into the disk image people download, with Halo's install window:
#
#   Tools/InstallWindow/make-dmg.sh "build/Halo Prayer.app" build/release/Halo-Prayer.dmg
#
# The window's size, icon places and picture are in Support/InstallWindow/DS_Store, the settings
# file Finder reads when the disk opens. It goes in as it is, so this never drives Finder or asks
# for permission. To change the layout, edit layout.py and run it (see its first lines). To change
# the picture, edit background.html and run render.mjs.
set -euo pipefail
APP="${1:?usage: make-dmg.sh <app> <out.dmg>}"
OUT="${2:?usage: make-dmg.sh <app> <out.dmg>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ART="$ROOT/Support/InstallWindow"
VOLUME="Halo Prayer"

WORK="$(mktemp -d)"
MOUNT="$WORK/mount"
cleanup() {
  if mount | grep -q " on .*${WORK#/private}/mount "; then hdiutil detach -quiet -force "$MOUNT" || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

STAGE="$WORK/stage"
mkdir -p "$STAGE/.background" "$MOUNT"
ditto "$APP" "$STAGE/Halo Prayer.app"
ln -s /Applications "$STAGE/Applications"
# One file holding both sizes, so the picture is sharp on Retina screens.
tiffutil -cathidpicheck "$ART/background.png" "$ART/background@2x.png" -out "$STAGE/.background/background.tiff" >/dev/null 2>&1
if [[ -f "$ART/DS_Store" ]]; then cp "$ART/DS_Store" "$STAGE/.DS_Store"; fi
cp "$ROOT/Support/AppIcon.icns" "$STAGE/.VolumeIcon.icns"

# HFS+, the format Finder's window backgrounds are most dependable on. Made writable first, only
# to mark the disk as having its own icon.
hdiutil create -quiet -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/rw.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$MOUNT" "$WORK/rw.dmg"
xattr -wx com.apple.FinderInfo "0000000000000000040000000000000000000000000000000000000000000000" "$MOUNT"
sync
for try in 1 2 3 4 5; do
  hdiutil detach -quiet "$MOUNT" && break
  [[ $try == 5 ]] && { echo "Couldn't unmount the new disk image."; exit 1; }
  sleep 2
done
rm -f "$OUT"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT"
echo "Packed: $OUT"
