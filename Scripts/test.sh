#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "Running GalaxyControlCore tests…"
swift test --package-path Packages/GalaxyControlCore
