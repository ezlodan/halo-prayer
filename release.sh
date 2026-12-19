#!/usr/bin/env bash
# Makes a release that Halo's built-in updater (Sparkle) can install.
#   ./release.sh keys        once per Mac: makes Halo's signing key (kept in your login Keychain)
#                            and writes its public half into Support/Info.plist
#   ./release.sh 0.2.1       bump the version, build, zip, sign, and write appcast.xml
# Then upload build/release/<version>/Halo-Prayer-<version>.zip to a GitHub release tagged v<version>,
# and commit appcast.xml to main: every installed Halo sees the update within a day.
set -euo pipefail
cd "$(dirname "$0")"

SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
[[ -x "$SPARKLE_BIN/sign_update" ]] || swift package resolve >/dev/null

if [[ "${1:-}" == "keys" ]]; then
  "$SPARKLE_BIN/generate_keys" >/dev/null || true
  KEY="$("$SPARKLE_BIN/generate_keys" -p)"
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $KEY" Support/Info.plist
  echo "Public key in Support/Info.plist: $KEY"
  echo "The private key stays in your login Keychain. Back it up: $SPARKLE_BIN/generate_keys -x halo-sparkle.key"
  exit 0
fi

VERSION="${1:?usage: ./release.sh <version>, e.g. 0.2.1}"
if grep -q SPARKLE_PUBLIC_KEY Support/Info.plist; then
  echo "Run ./release.sh keys first."; exit 1
fi
BUILD=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Support/Info.plist) + 1 ))
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Support/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" Support/Info.plist
sed -i '' -E "s/MARKETING_VERSION: .*/MARKETING_VERSION: $VERSION/; s/CURRENT_PROJECT_VERSION: .*/CURRENT_PROJECT_VERSION: $BUILD/" project.yml

./build.sh
# One folder per version, so the appcast's download links all point at this version's release.
OUT="build/release/$VERSION"
rm -rf "$OUT"; mkdir -p "$OUT"
ZIP="$OUT/Halo-Prayer-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "build/Halo Prayer.app" "$ZIP"

"$SPARKLE_BIN/generate_appcast" \
  --download-url-prefix "https://github.com/ezlodan/halo-prayer/releases/download/v$VERSION/" \
  -o appcast.xml "$OUT"
echo "Made $ZIP (build $BUILD) and appcast.xml."
echo "Next: upload the zip to a GitHub release v$VERSION, then commit appcast.xml and push to main."
