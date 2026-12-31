#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BEAM_RECORD_SOURCE_PATH=1 "$ROOT_DIR/scripts/build-app.sh"

if pgrep -x "Beam" >/dev/null 2>&1; then
    pkill -x "Beam" || true
    sleep 0.4
fi

rm -rf "/Applications/Beam.app"
cp -R "$ROOT_DIR/dist/Beam.app" "/Applications/Beam.app"
open "/Applications/Beam.app"
echo "Installed and launched /Applications/Beam.app (default hotkey: Option+Space)"
