#!/usr/bin/env bash
set -euo pipefail

# Build a drag-and-drop DMG for Galaxy Control.
# The DMG contains the app and an /Applications shortcut.
#
# DMGs are not a substitute for Developer ID signing/notarization.
# For a warning-free public download, sign and notarize the app/DMG.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Galaxy Control"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Config/GalaxyControl-Info.plist)"
DIST="$ROOT/dist"
WORK="$ROOT/.build/dmg"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/GalaxyControl-$VERSION.dmg"
VOL="Galaxy Control"

if [[ ! -d "$APP" ]]; then
    echo "No packaged app yet; running release build…"
    "$ROOT/Scripts/release.sh"
fi

rm -rf "$WORK"
mkdir -p "$WORK" "$DIST"
ditto "$APP" "$WORK/$APP_NAME.app"
ln -s /Applications "$WORK/Applications"

echo "Building DMG…"
rm -f "$DMG"
hdiutil create \
    -volname "$VOL" \
    -srcfolder "$WORK" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG" >/dev/null

(
    cd "$DIST"
    shasum -a 256 "GalaxyControl-$VERSION.dmg" > "GalaxyControl-$VERSION.dmg.sha256"
)

echo
echo "DMG:"
ls -lh "$DMG"
cat "$DIST/GalaxyControl-$VERSION.dmg.sha256"
