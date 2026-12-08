#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
STUDIO_URL="http://127.0.0.1:8765"

if lsof -i :8765 >/dev/null 2>&1; then
  echo "🍄 MycoAI Forge Studio draait al op $STUDIO_URL — browser wordt geopend..."
  open "$STUDIO_URL"
  exit 0
fi

PY_BIN="/Applications/Xcode.app/Contents/Developer/usr/bin/python3"
if [ ! -x "$PY_BIN" ]; then
  PY_BIN="$(command -v python3)"
fi

echo "🍄 MycoAI Forge Studio wordt gestart met $PY_BIN..."
exec "$PY_BIN" "$SCRIPT_DIR/forge_studio.py"
