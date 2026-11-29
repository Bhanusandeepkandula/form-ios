#!/usr/bin/env python3
"""Write the FastAPI OpenAPI schema to contracts/openapi.json (or --check that it is current)."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))
os.environ.setdefault("ENV", "development")
os.environ.setdefault("DATABASE_URL", "sqlite://")

from app.main import create_app  # noqa: E402

OUT = BACKEND.parent / "contracts" / "openapi.json"


def main() -> int:
    spec = create_app().openapi()
    spec["servers"] = [{"url": "https://api.form.example", "description": "Production (set the real host)"},
                       {"url": "http://localhost:8000", "description": "Local docker compose"}]
    text = json.dumps(spec, indent=2, sort_keys=False) + "\n"
    if "--check" in sys.argv:
        ok = OUT.exists() and OUT.read_text() == text
        print("openapi.json is current" if ok else "openapi.json is stale, run scripts/export_openapi.py")
        return 0 if ok else 1
    OUT.write_text(text)
    print(f"wrote {OUT} ({len(spec['paths'])} paths, {len(spec['components']['schemas'])} schemas)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
