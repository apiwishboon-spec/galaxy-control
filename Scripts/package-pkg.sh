#!/usr/bin/env bash
set -euo pipefail

# Build a macOS installer package (.pkg) for Galaxy Control.
#
# The package installs "Galaxy Control.app" into /Applications and shows the
# Apache 2.0 license agreement, a welcome page and a short conclusion page.
#
# Signing (optional, required for a warning-free public download):
#   PKG_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)" ./Scripts/package-pkg.sh
#
# Notarization (optional, requires a signed package and a notarytool profile):
#   PKG_SIGN_IDENTITY="Developer ID Installer: ..." \
#   NOTARY_PROFILE="galaxycontrol-notary" ./Scripts/package-pkg.sh

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="Galaxy Control"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Config/GalaxyControl-Info.plist)"
DIST="$ROOT/dist"
WORK="$ROOT/.build/pkg"
APP="${1:-$DIST/$APP_NAME.app}"

if [[ ! -d "$DIST/$APP_NAME.app" ]]; then
    echo "No packaged app yet; running release build…"
    "$ROOT/Scripts/release.sh"
fi

if [[ ! -d "$APP" ]]; then
    echo "App not found at: $APP" >&2
    echo "Run ./Scripts/release.sh first, or pass an app path." >&2
    exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK" "$DIST"

echo "Building component package…"
pkgbuild \
    --component "$APP" \
    --install-location "/Applications" \
    --identifier "com.galaxycontrol.app" \
    --version "$VERSION" \
    --ownership recommended \
    "$WORK/component.pkg"

# productbuild does not expand build settings, so substitute the version.
sed "s/__VERSION__/$VERSION/g" "$ROOT/Installer/Distribution.xml" > "$WORK/Distribution.xml"

SIGN_ARGS=()
if [[ -n "${PKG_SIGN_IDENTITY:-}" ]]; then
    SIGN_ARGS=(--sign "$PKG_SIGN_IDENTITY")
fi

echo "Building product archive…"
productbuild \
    --distribution "$WORK/Distribution.xml" \
    --resources "$ROOT/Installer" \
    --package-path "$WORK" \
    ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} \
    "$DIST/GalaxyControl-$VERSION.pkg"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    if [[ -z "${PKG_SIGN_IDENTITY:-}" ]]; then
        echo "NOTARY_PROFILE is set but the package is not signed; skipping notarization." >&2
    else
        echo "Submitting for notarization…"
        xcrun notarytool submit "$DIST/GalaxyControl-$VERSION.pkg" \
            --keychain-profile "$NOTARY_PROFILE" \
            --wait
        xcrun stapler staple "$DIST/GalaxyControl-$VERSION.pkg"
    fi
fi

(
    cd "$DIST"
    shasum -a 256 "GalaxyControl-$VERSION.pkg" > "GalaxyControl-$VERSION.pkg.sha256"
)

echo
echo "Package:"
ls -lh "$DIST/GalaxyControl-$VERSION.pkg"
pkgutil --check-signature "$DIST/GalaxyControl-$VERSION.pkg" || true
echo
cat "$DIST/GalaxyControl-$VERSION.pkg.sha256"
