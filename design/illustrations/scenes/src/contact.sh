#!/usr/bin/env bash
# Renders every scene SVG in $1 at 2x and builds a contact sheet ($2) on white and on cobalt.
set -euo pipefail
D="$1"; SHEET="$2"; SRC="$(cd "$(dirname "$0")" && pwd)"
python3 - "$D" <<'PY'
import glob, json, re, sys
d = sys.argv[1]; jobs = []
for f in sorted(glob.glob(f"{d}/*.svg")):
    w, h = map(int, re.search(r'width="(\d+)" height="(\d+)"', open(f).read()).groups())
    jobs.append(dict(src=f, out=f[:-4] + ".png", w=w, h=h, transparent=True, scale=2))
json.dump(jobs, open(f"{d}/jobs.json", "w"))
PY
NODE_PATH="$(npm root -g)" node "$SRC/../../../brand/src/render.js" "$D/jobs.json"
montage -label '%t' $(ls "$D"/*.png | grep -v '/_') -tile 6x -geometry 360x300+8+8 -background white -pointsize 16 "$D/_white.png"
montage $(ls "$D"/*.png | grep -v '/_' | head -6) -tile 6x -geometry 240x200+6+6 -background '#3124F6' "$D/_cobalt.png"
convert "$D/_white.png" "$D/_cobalt.png" -gravity center -background white -append "$SHEET"
