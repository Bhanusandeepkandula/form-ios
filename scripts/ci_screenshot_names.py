#!/usr/bin/env python3
"""Renames exported XCTest attachments to their human names using manifest.json and prints a
Markdown summary for the GitHub job page. Usage: ci_screenshot_names.py <export-dir>"""
import json, pathlib, shutil, sys

root = pathlib.Path(sys.argv[1])
manifest = root / "manifest.json"
named = []
if manifest.exists():
    data = json.loads(manifest.read_text())
    for test in data if isinstance(data, list) else [data]:
        for att in test.get("attachments", []):
            src = root / att.get("exportedFileName", "")
            name = att.get("suggestedHumanReadableName") or att.get("name") or src.name
            if src.exists():
                dest = root / (pathlib.Path(name).stem + src.suffix)
                if dest != src:
                    shutil.move(src, dest)
                named.append(dest.name)
else:
    named = sorted(p.name for p in root.iterdir() if p.is_file())

print("## Screenshots\n")
print(f"{len(named)} attachments exported (download the `screenshots` artifact):\n")
for n in sorted(named):
    print(f"- `{n}`")
audit = next(root.glob("accessibility-audit*"), None)
if audit and audit.suffix in {".txt", ""}:
    print("\n## Accessibility audit\n\n```\n" + audit.read_text()[:4000] + "\n```")
