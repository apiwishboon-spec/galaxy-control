#!/usr/bin/env bash
set -euo pipefail

# Produce a distributable build for local use and for the .pkg installer.
# The build is ad-hoc signed by default. Set DEVELOPMENT_TEAM to use automatic
# Xcode signing, or UNSIGNED=1 to disable signing.
# For public distribution, sign/notarize the result with your Developer ID.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Config/GalaxyControl-Info.plist)"
DIST="$ROOT/dist"
APP_NAME="Galaxy Control"
BUILD_DIR="$ROOT/.build/release"

if [[ ! -f "GalaxyControl/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" ]]; then
    swift Scripts/generate_icon.swift
fi

if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate >/dev/null
fi

SIGNING_ARGS=()
if [[ "${UNSIGNED:-0}" == "1" ]]; then
    SIGNING_ARGS=(CODE_SIGNING_ALLOWED=NO)
elif [[ -n "${CODE_SIGN_IDENTITY:-}" ]]; then
    SIGNING_ARGS=(
        CODE_SIGN_STYLE=Manual
        CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY"
        ENABLE_HARDENED_RUNTIME=YES
        OTHER_CODE_SIGN_FLAGS="--timestamp"
    )
    if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
        SIGNING_ARGS+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
    fi
elif [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
    SIGNING_ARGS=(CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates)
fi

echo "Building Release…"
xcodebuild \
    -quiet \
    -project GalaxyControl.xcodeproj \
    -scheme GalaxyControl \
    -configuration Release \
    -derivedDataPath "$BUILD_DIR" \
    ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"} \
    build

APP="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
if [[ ! -d "$APP" ]]; then
    echo "Build finished but $APP was not found." >&2
    exit 1
fi

rm -rf "$DIST"
mkdir -p "$DIST"
ditto "$APP" "$DIST/$APP_NAME.app"
ditto -c -k --sequesterRsrc --keepParent "$DIST/$APP_NAME.app" "$DIST/GalaxyControl-$VERSION.zip"

(
    cd "$DIST"
    shasum -a 256 "GalaxyControl-$VERSION.zip" > "GalaxyControl-$VERSION.zip.sha256"
)

echo
echo "Packaged:"
ls -lh "$DIST"
echo
cat "$DIST/GalaxyControl-$VERSION.zip.sha256"
