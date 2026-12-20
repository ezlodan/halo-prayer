#!/usr/bin/env bash
# Ships a new version of Halo to everyone, in one command:
#
#   ./release.sh 0.2.1 "What's new, in a sentence or two."
#
# It bumps the version, builds the app, makes Halo-Prayer.dmg (what the website downloads) and the
# signed zip Halo's updater installs, publishes both as the latest GitHub release, and puts the new
# appcast.xml, Info.plist and project.yml on main. Every installed Halo (0.2.0 or later) finds the
# update within a day, or at once from "Check for Updates…", and installs it in place: nobody has to
# delete or download anything again.
#
# Other commands:
#   ./release.sh keys        once per Mac: makes the update signing key (kept in your login Keychain)
#                            and writes its public half into Support/Info.plist. Already done.
#   ./release.sh feed <ver>  only rewrites and uploads appcast.xml for an existing build/release/<ver>.
#
# Needs: gh signed in (gh auth status), and the first time, one "Always Allow" when macOS asks
# whether Sparkle's tools may use the "Private key for signing Sparkle updates" in your Keychain.
set -euo pipefail
cd "$(dirname "$0")"

REPO="ezlodan/halo-prayer"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
[[ -x "$SPARKLE_BIN/sign_update" ]] || swift package resolve >/dev/null

if [[ "${1:-}" == "keys" ]]; then
  "$SPARKLE_BIN/generate_keys" >/dev/null || true
  KEY="$("$SPARKLE_BIN/generate_keys" -p)"
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $KEY" Support/Info.plist
  echo "Public key in Support/Info.plist: $KEY"
  echo "The private key stays in your login Keychain. Back it up somewhere safe:"
  echo "  $SPARKLE_BIN/generate_keys -x ~/halo-sparkle-private.key"
  echo "Without it no one can sign updates for Halo, so keep that file off GitHub."
  exit 0
fi

if grep -q SPARKLE_PUBLIC_KEY Support/Info.plist; then
  echo "Run ./release.sh keys first."; exit 1
fi
gh auth status >/dev/null 2>&1 || { echo "Sign in to GitHub first: gh auth login"; exit 1; }

# Puts a local file on main through the GitHub API (this Mac's git has no GitHub login).
put_on_main() {
  local path="$1" message="$2" sha
  sha="$(gh api "repos/$REPO/contents/$path?ref=main" --jq .sha 2>/dev/null || true)"
  gh api -X PUT "repos/$REPO/contents/$path" -f message="$message" -f branch=main \
    -f content="$(base64 < "$path" | tr -d '\n')" ${sha:+-f sha="$sha"} --jq .commit.sha >/dev/null
  echo "  main: $path"
}

# The appcast lists every release in build/release, newest first; each entry is signed with the
# Keychain key. Release notes come from the .html file next to each zip.
write_feed() {
  local version="$1"
  "$SPARKLE_BIN/generate_appcast" \
    --download-url-prefix "https://github.com/$REPO/releases/download/v$version/" \
    -o appcast.xml "build/release/$version"
  grep -q "sparkle:edSignature" appcast.xml || { echo "appcast.xml has no signature: was the Keychain prompt allowed?"; exit 1; }
}

if [[ "${1:-}" == "feed" ]]; then
  VERSION="${2:?usage: ./release.sh feed <version>}"
  write_feed "$VERSION"
  put_on_main appcast.xml "Update feed for Halo $VERSION"
  exit 0
fi

VERSION="${1:?usage: ./release.sh <version> \"notes\", e.g. ./release.sh 0.2.1 \"Smoother night sky.\"}"
NOTES="${2:-Improvements and fixes.}"
if gh api "repos/$REPO/releases/tags/v$VERSION" >/dev/null 2>&1; then
  echo "v$VERSION is already released. Pick a higher version."; exit 1
fi

# 1. Version and build number (the updater compares build numbers, which only ever go up).
BUILD=$(( $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Support/Info.plist) + 1 ))
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Support/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" Support/Info.plist
sed -i '' -E "s/MARKETING_VERSION: .*/MARKETING_VERSION: $VERSION/; s/CURRENT_PROJECT_VERSION: .*/CURRENT_PROJECT_VERSION: $BUILD/" project.yml

# 2. Build, then the two downloads: the zip for the updater, the DMG for people.
./build.sh
OUT="build/release/$VERSION"
rm -rf "$OUT"; mkdir -p "$OUT"
ZIP="$OUT/Halo-Prayer-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "build/Halo Prayer.app" "$ZIP"
printf '<h3>Halo %s</h3>\n<p>%s</p>\n' "$VERSION" "$NOTES" > "$OUT/Halo-Prayer-$VERSION.html"

STAGE="$(mktemp -d)"
ditto "build/Halo Prayer.app" "$STAGE/Halo Prayer.app"
ln -s /Applications "$STAGE/Applications"
DMG="build/release/Halo-Prayer.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "Halo Prayer" -srcfolder "$STAGE" -format UDZO "$DMG"
rm -rf "$STAGE"

# 3. The signed update feed (first time only: allow the Keychain prompt).
write_feed "$VERSION"

# 4. Publish: the version on main, then the release (marked latest, so the website's download link
# follows it), and only then the feed, so no installed Halo is told about files that aren't up yet.
put_on_main Support/Info.plist "Halo $VERSION (build $BUILD)"
put_on_main project.yml "Halo $VERSION (build $BUILD)"
gh release create "v$VERSION" "$DMG" "$ZIP" --repo "$REPO" --target main --latest \
  --title "Halo $VERSION" --notes "$NOTES

Download **Halo-Prayer.dmg**, open it and drag Halo into Applications. Already have Halo 0.2.0 or later? It updates itself."
put_on_main appcast.xml "Update feed for Halo $VERSION"

echo
echo "Halo $VERSION (build $BUILD) is out: https://github.com/$REPO/releases/tag/v$VERSION"
echo "Installed copies pick it up within a day, or at once from Check for Updates…"
echo "This Mac's checkout now differs from main only by those three files: git pull when convenient."
