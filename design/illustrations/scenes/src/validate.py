"""Checks scene SVGs against the Xcode-safe subset (brief 2.4) and the 25 KB budget. python3 validate.py <dir-or-files>"""
import glob, os, sys
import xml.etree.ElementTree as ET
ALLOWED = {"svg", "path", "rect", "circle", "ellipse", "polygon", "line", "g", "defs", "linearGradient", "radialGradient", "stop"}
BANNED_ATTRS = {"class", "style", "filter", "mask", "clip-path", "href", "{http://www.w3.org/1999/xlink}href"}
files = [f for a in sys.argv[1:] for f in (sorted(glob.glob(os.path.join(a, "**/*.svg"), recursive=True)) if os.path.isdir(a) else [a])]
bad = 0
for f in files:
    errs = []
    size = os.path.getsize(f)
    if size >= 25 * 1024: errs.append(f"{size} bytes >= 25 KB")
    root = ET.parse(f).getroot()
    if not root.get("viewBox"): errs.append("no viewBox")
    for el in root.iter():
        tag = el.tag.split("}")[-1]
        if tag not in ALLOWED: errs.append(f"element <{tag}>")
        for k in el.attrib:
            if k in BANNED_ATTRS: errs.append(f"attribute {k} on <{tag}>")
            if "url(" in el.attrib[k] and not el.attrib[k].startswith("url(#"): errs.append("external url")
    print(("FAIL " if errs else "ok   ") + f"{size:6d}  {os.path.basename(f)}" + ("  " + "; ".join(sorted(set(errs))) if errs else ""))
    bad += bool(errs)
print(f"{len(files)} files, {bad} failing"); sys.exit(1 if bad or not files else 0)
