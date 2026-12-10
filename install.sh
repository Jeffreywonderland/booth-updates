#!/bin/bash
# booth by Jeffrey Wonderland & Alves: one-line installer for macOS.
#   curl -fsSL https://raw.githubusercontent.com/Jeffreywonderland/booth-updates/main/install.sh | bash
# Downloads booth, puts it in Applications, sets it up (FFmpeg, Python, libraries) and opens it.
set -e
BASE="https://raw.githubusercontent.com/Jeffreywonderland/booth-updates/main/download"
bold() { printf '\033[1m%s\033[0m\n' "$1"; }
echo
bold "booth by Jeffrey Wonderland & Alves — installing"
[ "$(uname)" = "Darwin" ] || { echo "booth runs on a Mac."; exit 1; }

DEST="/Applications"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

echo "1/3  Downloading booth…"
ARCH=$(uname -m); [ "$ARCH" = "arm64" ] || ARCH="x86_64"
REL="https://github.com/Jeffreywonderland/booth-updates/releases/download/mac-app"
# the complete app (everything inside); if it isn't there for this Mac, the small one that sets itself up
if curl -fL --progress-bar -o "$TMP/booth.zip" "$REL/booth-mac-$ARCH.zip"; then
  WANT=$(curl -fsSL "$REL/booth-mac-$ARCH.zip.sha256" | grep -Eo '[0-9a-f]{64}' | head -1)
  FULL=1
else
  curl -fL --progress-bar -o "$TMP/booth.zip" "$BASE/booth-mac.zip"
  WANT=$(curl -fsSL "$BASE/booth-mac.zip.sha256" | grep -Eo '[0-9a-f]{64}' | head -1)
  FULL=""
fi
GOT=$(shasum -a 256 "$TMP/booth.zip" | cut -d' ' -f1)
[ -z "$WANT" ] || [ "$WANT" = "$GOT" ] || { echo "The download didn't arrive intact. Please run the command again."; exit 1; }
/usr/bin/ditto -x -k "$TMP/booth.zip" "$TMP/x"

if pgrep -f "booth.app/Contents" >/dev/null 2>&1; then
  echo "     Closing the booth that's open (your projects are saved)…"
  /usr/bin/osascript -e 'tell application id "com.jeffreywonderland.booth" to quit' >/dev/null 2>&1 || true
  sleep 2; pkill -f "booth.app/Contents" >/dev/null 2>&1 || true
fi
rm -rf "$DEST/booth.app"
mv "$TMP/x/booth.app" "$DEST/booth.app"
/usr/bin/xattr -dr com.apple.quarantine "$DEST/booth.app" 2>/dev/null || true
echo "     Installed in $DEST"

if [ -n "$FULL" ]; then
  echo "2/3  Everything booth needs is already inside it."
else
  echo "2/3  Setting up (first time only, usually 1–3 minutes)…"
  "$DEST/booth.app/Contents/MacOS/booth" --setup || echo "     (booth will finish setting up when it opens)"
fi
# booth keeps following the friends' update feed
mkdir -p "$HOME/Library/Application Support/booth"
[ -f "$HOME/Library/Application Support/booth/update_url" ] || \
  echo "https://raw.githubusercontent.com/Jeffreywonderland/booth-updates/main/friends.json" > "$HOME/Library/Application Support/booth/update_url"

echo "3/3  Opening booth…"
open "$DEST/booth.app"
echo
bold "Done. booth is in $DEST and keeps itself up to date."
echo "Questions or ideas: the Feedback button inside booth."
echo
