#!/usr/bin/env bash
set -euo pipefail

# Build Galaxy Control and its widget extension for local use.
# Set SIGN_WITH_TEAM=1 to let Xcode use your configured signing identity
# instead of producing an unsigned build.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ ! -f "GalaxyControl/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" ]]; then
    echo "Generating app icon…"
    swift Scripts/generate_icon.swift
fi

if command -v xcodegen >/dev/null 2>&1; then
    echo "Regenerating Xcode project…"
    xcodegen generate >/dev/null
fi

SIGNING_ARGS=()
if [[ "${UNSIGNED:-0}" == "1" ]]; then
    SIGNING_ARGS=(CODE_SIGNING_ALLOWED=NO)
elif [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
    SIGNING_ARGS=(CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates)
fi

echo "Building Debug…"
xcodebuild \
    -quiet \
    -project GalaxyControl.xcodeproj \
    -scheme GalaxyControl \
    -configuration Debug \
    -derivedDataPath .build/xcode \
    ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"} \
    build

APP=".build/xcode/Build/Products/Debug/Galaxy Control.app"
if [[ ! -d "$APP" ]]; then
    echo "Build finished but $APP was not found." >&2
    exit 1
fi

echo
echo "Built: $APP"
echo "Run:   open \"$APP\""
