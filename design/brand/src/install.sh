#!/usr/bin/env bash
# Builds every icon asset from icons.py. Run from anywhere: bash design/brand/src/install.sh
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$SRC/../../.." && pwd)"
OUT="${TMPDIR:-/tmp}/form-icons"; rm -rf "$OUT"; mkdir -p "$OUT"
python3 "$SRC/icons.py" "$OUT" && python3 "$SRC/sheets.py" "$OUT"
python3 - "$OUT" <<'PY'
import json, sys; d = sys.argv[1]; j = json.load(open(f"{d}/jobs.json"))
j += [dict(src=f"{d}/concepts.html", out=f"{d}/concepts-board.png", w=1280, h=1010),
      dict(src=f"{d}/icon-sheet.html", out=f"{d}/icon-sheet.png", w=1060, h=1250)]
json.dump(j, open(f"{d}/jobs.json", "w"))
PY
NODE_PATH="$(npm root -g)" node "$SRC/render.js" "$OUT/jobs.json"
XC="$ROOT/ios/FORM/Resources/Assets.xcassets"
for T in Cobalt Daylight Ember Jade Berry Midnight; do
  SET="$XC/AppIcon-$T.appiconset"; [ "$T" = Cobalt ] && SET="$XC/AppIcon.appiconset"
  rm -rf "$SET"; mkdir -p "$SET"
  convert "$OUT/$T.png" -background white -alpha remove -alpha off "PNG24:$SET/Icon-1024.png"   # light must be opaque
  cp "$OUT/$T-dark.png" "$SET/Icon-Dark-1024.png"; cp "$OUT/$T-tinted.png" "$SET/Icon-Tinted-1024.png"
  cat > "$SET/Contents.json" <<'J'
{
  "images" : [
    { "filename" : "Icon-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "Icon-Dark-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ], "filename" : "Icon-Tinted-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
J
  P="$XC/IconPreview/$T.imageset"; rm -rf "$P"; mkdir -p "$P"
  convert "$OUT/$T.png" -alpha off -filter Lanczos -resize 180x180 "PNG24:$P/$T.png"
  printf '{\n  "images" : [ { "filename" : "%s.png", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' "$T" > "$P/Contents.json"
  L="$ROOT/design/brand/icons/$T"; mkdir -p "$L"
  cp "$OUT/$T-layer-1-background.svg" "$L/1-background.svg"; cp "$OUT/$T-layer-2-glyph.svg" "$L/2-glyph.svg"
  cp "$OUT/layer-3-highlight.svg" "$L/3-highlight.svg"; cp "$OUT/$T.svg" "$L/flattened.svg"
done
printf '{\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "provides-namespace" : true }\n}\n' > "$XC/IconPreview/Contents.json"
W="$ROOT/ios/FORMWatch/Resources/Assets.xcassets/AppIcon.appiconset"; rm -f "$W"/*.png
convert "$OUT/Cobalt.png" -alpha off "PNG24:$W/AppIcon-1024.png"
cp "$OUT/concepts-board.png" "$ROOT/design/brand/concepts.png"; cp "$OUT/icon-sheet.png" "$ROOT/design/brand/icon-sheet.png"
echo "icons installed"
