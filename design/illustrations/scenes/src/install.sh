#!/usr/bin/env bash
# Generates, validates and installs every scene. bash design/illustrations/scenes/src/install.sh
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$SRC/../../../.." && pwd)"
DEST="$ROOT/design/illustrations/scenes"; XC="$ROOT/ios/FORM/Resources/Assets.xcassets/Scenes"
rm -f "$DEST"/*.svg; python3 "$SRC/scenes.py" "$DEST"
python3 "$SRC/validate.py" "$DEST"
rm -rf "$XC"; mkdir -p "$XC"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "provides-namespace" : true }\n}\n' > "$XC/Contents.json"
for f in "$DEST"/*.svg; do
  n="$(basename "$f" .svg)"; mkdir -p "$XC/$n.imageset"; cp "$f" "$XC/$n.imageset/"
  printf '{\n  "images" : [ { "filename" : "%s.svg", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "preserves-vector-representation" : true }\n}\n' "$n" > "$XC/$n.imageset/Contents.json"
done
T="${TMPDIR:-/tmp}/form-scenes"; rm -rf "$T"; mkdir -p "$T"; cp "$DEST"/*.svg "$T/"
bash "$SRC/contact.sh" "$T" "$ROOT/design/illustrations/scenes-contact-sheet.png"
echo "scenes installed: $(ls "$XC" | grep -c imageset)"
