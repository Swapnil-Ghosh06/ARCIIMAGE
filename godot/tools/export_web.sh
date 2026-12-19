#!/bin/sh
# Web export plus the Rust brain: godot/tools/export_web.sh  (run from anywhere)
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PKG="$ROOT/crates/web/pkg"
OUT="$ROOT/godot/export/web"
if [ ! -f "$PKG/arcii_web_bg.wasm" ]; then
  echo "Missing $PKG/arcii_web_bg.wasm. Build it first: cd web && npm run wasm" >&2
  exit 1
fi
mkdir -p "$OUT"
touch "$ROOT/godot/export/.gdignore" # keep Godot from importing exported files
godot --headless --path "$ROOT/godot" --export-release "Web" export/web/index.html
cp "$PKG/arcii_web.js" "$PKG/arcii_web_bg.wasm" "$OUT/"
rm -f "$OUT"/*.import
echo "exported to $OUT"
