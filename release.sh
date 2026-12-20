#!/usr/bin/env bash
# Ships a new version of Halo to everyone, in one command:
#
#   ./release.sh 0.2.2 "Twinkling stars: The night sky shimmers again." "Fewer surprises: Halo stays open."
#
# Each quoted item is one line in Halo's What's New window: "Title: one short sentence" (the part
# after ": " is optional). Leave them out and it asks for them, one per line. They go at the top of
# Support/WhatsNew.md, which ships inside the app, and into the update feed and the GitHub release.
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

VERSION="${1:?usage: ./release.sh <version> \"Title: detail\" [\"Title: detail\" ...]}"
shift
if gh api "repos/$REPO/releases/tags/v$VERSION" >/dev/null 2>&1; then
  echo "v$VERSION is already released. Pick a higher version."; exit 1
fi

# 0. What's new: from the command line, or asked for here.
ITEMS=("$@")
if [[ ${#ITEMS[@]} -eq 0 ]]; then
  echo "What's new in Halo $VERSION? One item per line, like:"
  echo "  Twinkling stars: The night sky shimmers again."
  echo "Press Return on an empty line when you're done."
  while IFS= read -r -p "  - " line && [[ -n "$line" ]]; do ITEMS+=("$line"); done
fi
[[ ${#ITEMS[@]} -gt 0 ]] || ITEMS=("Improvements and fixes")

esc() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
SECTION="## $VERSION · $(date '+%-d %b %Y')"$'\n'
HTML_ITEMS=""
MD_ITEMS=""
for item in "${ITEMS[@]}"; do
  SECTION+="- $item"$'\n'
  if [[ "$item" == *": "* ]]; then
    title="${item%%: *}"; detail="${item#*: }"
    HTML_ITEMS+="  <li><b>$(esc "$title")</b> $(esc "$detail")</li>"$'\n'
    MD_ITEMS+="- **$title**: $detail"$'\n'
  else
    HTML_ITEMS+="  <li><b>$(esc "$item")</b></li>"$'\n'
    MD_ITEMS+="- **$item**"$'\n'
  fi
done
# Newest first, straight after the file's opening comment. A section left by an earlier try at
# this same version is replaced.
SECTION="$SECTION" V="$VERSION" awk '
  /^## / { skip = ($2 == ENVIRON["V"]) }
  skip { next }
  { print }
  /^-->/ && !done { print ""; printf "%s", ENVIRON["SECTION"]; done = 1 }
' Support/WhatsNew.md | cat -s > Support/WhatsNew.md.new && mv Support/WhatsNew.md.new Support/WhatsNew.md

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
# The feed's notes: Halo 0.2.2 and later read the list into their own window; 0.2.0 and 0.2.1
# show this HTML as it is, so it's styled to read well there too.
cat > "$OUT/Halo-Prayer-$VERSION.html" <<HTML
<style>body{font:13px -apple-system,sans-serif;line-height:1.45}ul{padding-left:1.1em}li{margin:0 0 .5em}b{font-weight:600}</style>
<h3>What's new in Halo $VERSION</h3>
<ul>
$HTML_ITEMS</ul>
HTML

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
put_on_main Support/WhatsNew.md "Halo $VERSION (build $BUILD)"
gh release create "v$VERSION" "$DMG" "$ZIP" --repo "$REPO" --target main --latest \
  --title "Halo $VERSION" --notes "$MD_ITEMS

Download **Halo-Prayer.dmg**, open it and drag Halo into Applications. Already have Halo 0.2.0 or later? It updates itself."
put_on_main appcast.xml "Update feed for Halo $VERSION"

# raw.githubusercontent.com caches the feed for up to 5 minutes, so a Halo opened in that time
# still sees the old one. Wait until the public feed serves this version before calling it out.
FEED="https://raw.githubusercontent.com/$REPO/main/appcast.xml"
echo "Waiting for the public feed to show $VERSION (its cache lasts up to 5 minutes)…"
for _ in $(seq 1 40); do
  if curl -fsSL -H "Cache-Control: no-cache" "$FEED?$(date +%s)" | grep -q "<sparkle:shortVersionString>$VERSION<"; then
    curl -fsSL "$FEED" | grep -q "<sparkle:shortVersionString>$VERSION<" && break
  fi
  sleep 10
done

echo
echo "Halo $VERSION (build $BUILD) is out: https://github.com/$REPO/releases/tag/v$VERSION"
echo "Every Halo finds it the next time it opens (or within 6 hours), or at once from Check for Updates…"
echo "This Mac's checkout now differs from main only by those four files: git pull when convenient."
