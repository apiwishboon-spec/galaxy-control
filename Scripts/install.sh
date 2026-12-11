#!/usr/bin/env bash
set -euo pipefail

# Install a built Galaxy Control.app for local use, register its widget
# extension and remove stale registrations from build folders.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Galaxy Control"
APP_SRC="${1:-$ROOT/.build/xcode/Build/Products/Debug/$APP_NAME.app}"
if [[ -w /Applications ]]; then
    APP_DEST="/Applications/$APP_NAME.app"
else
    APP_DEST="$HOME/Applications/$APP_NAME.app"
fi
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
WIDGET_ID="com.galaxycontrol.app.widgets"

if [[ ! -d "$APP_SRC" ]]; then
    echo "App not found at: $APP_SRC" >&2
    echo "Build first with ./Scripts/build.sh, or pass an app path." >&2
    exit 1
fi

pkill -f "$APP_NAME.app/Contents/MacOS/$APP_NAME" 2>/dev/null || true
rm -rf "$APP_DEST"
mkdir -p "$(dirname "$APP_DEST")"
ditto "$APP_SRC" "$APP_DEST"

"$LSR" -f "$APP_DEST" 2>/dev/null || true

for stale in \
    "$ROOT/.build/xcode/Build/Products/Debug/$APP_NAME.app/Contents/PlugIns/GalaxyControlWidgets.appex" \
    "$ROOT/.build/xcode/Build/Products/Release/$APP_NAME.app/Contents/PlugIns/GalaxyControlWidgets.appex" \
    "$ROOT/.build/release/Build/Products/Release/$APP_NAME.app/Contents/PlugIns/GalaxyControlWidgets.appex" \
    "$ROOT/dist/$APP_NAME.app/Contents/PlugIns/GalaxyControlWidgets.appex"; do
    pluginkit -r "$stale" 2>/dev/null || true
done

pluginkit -a "$APP_DEST/Contents/PlugIns/GalaxyControlWidgets.appex" 2>/dev/null || true
pluginkit -e use -p com.apple.widgetkit-extension -i "$WIDGET_ID" 2>/dev/null || true

killall NotificationCenter 2>/dev/null || true
killall chronod 2>/dev/null || true

open "$APP_DEST"

echo "Installed: $APP_DEST"
echo
echo "Widget: open Notification Center or right-click the desktop, choose Edit Widgets,"
echo "then search for Galaxy Control."

for _ in $(seq 1 40); do
    if pluginkit -m -p com.apple.widgetkit-extension -v 2>/dev/null | grep -qi "com.galaxycontrol.app.widgets"; then
        pluginkit -m -p com.apple.widgetkit-extension -v 2>/dev/null | grep -i "com.galaxycontrol.app.widgets"
        exit 0
    fi
    sleep 0.5
done

echo
echo "Widget registration not visible yet. Launch the app once and re-run this script." >&2
exit 1
