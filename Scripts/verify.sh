#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

"$ROOT/Scripts/test.sh"
echo
"$ROOT/Scripts/build.sh"
echo
echo "Verification complete."
