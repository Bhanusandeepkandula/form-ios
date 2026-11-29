#!/usr/bin/env python3
"""Refresh contracts/foods_seed.json from USDA FoodData Central.

Usage
  USDA_FDC_API_KEY=... python scripts/fdc_sync.py            # live: one batch request for pinned ids
  python scripts/fdc_sync.py --discover                       # live: search each staple (uses ~1 call each)
  python scripts/fdc_sync.py --import-search s1.json s2.json  # offline: rebuild from saved /foods/search responses

Foods fetched live (or imported from a saved live response) get verified=true with fetched_at.
Staples that could not be fetched keep the reference values below and are marked verified=false.
DEMO_KEY is heavily rate limited (10 requests per hour was observed on 2026-11-29), so prefer a real key.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

from app.services.fdc import NUTRIENT_FIELDS, FdcClient, parse_food  # noqa: E402

OUT = BACKEND.parent / "contracts" / "foods_seed.json"

# key, pinned SR Legacy fdcId, search query, state the values describe, note
STAPLES: list[tuple[str, int, str, str, str]] = [
    ("chicken_breast_raw", 171077, "chicken breast skinless boneless meat only raw", "raw", ""),
    ("chicken_breast_roasted", 171477, "chicken breast meat only cooked roasted", "cooked", ""),
    ("egg_whole_raw", 171287, "egg whole raw fresh", "raw", ""),
    ("rice_white_raw", 168877, "rice white long-grain regular raw enriched", "raw", ""),
    ("rice_white_cooked", 168878, "rice white long-grain regular enriched cooked", "cooked", ""),
    ("atta_whole_wheat_flour", 168893, "wheat flour whole-grain", "raw", "Whole wheat flour used for atta."),
    ("oats_dry", 173904, "cereals oats regular quick not fortified dry", "raw", ""),
    ("moong_dal_raw", 174256, "mung beans mature seeds raw", "raw", "Whole mung bean values; split dehulled moong dal differs slightly."),
    ("moong_dal_cooked", 174257, "mung beans mature seeds cooked boiled without salt", "cooked", "Whole mung bean values."),
    ("toor_dal_raw", 172436, "pigeon peas red gram mature seeds raw", "raw", "Whole pigeon pea values; split toor dal differs slightly."),
    ("toor_dal_cooked", 172437, "pigeon peas red gram mature seeds cooked boiled without salt", "cooked", "Whole pigeon pea values."),
    ("chana_raw", 173756, "chickpeas garbanzo bengal gram mature seeds raw", "raw", ""),
    ("chana_cooked", 173757, "chickpeas garbanzo bengal gram mature seeds cooked boiled without salt", "cooked", ""),
    ("curd_whole_milk", 171284, "yogurt plain whole milk", "as_sold", "Plain whole milk yogurt used for curd."),
    ("milk_whole", 171265, "milk whole 3.25% milkfat vitamin d", "as_sold", ""),
    ("cabbage_raw", 169975, "cabbage raw", "raw", ""),
    ("carrots_raw", 170393, "carrots raw", "raw", ""),
    ("onion_raw", 170000, "onions raw", "raw", ""),
    ("tomato_raw", 170457, "tomatoes red ripe raw year round average", "raw", ""),
    ("spinach_raw", 168462, "spinach raw", "raw", ""),
    ("banana_raw", 173944, "bananas raw", "raw", ""),
    ("peanut_oil", 171410, "oil peanut salad or cooking", "as_sold", ""),
    ("ghee", 171314, "butter clarified butter ghee", "as_sold", ""),
]

# Reference values (per 100 g) from USDA SR Legacy as recalled, used only when a live fetch was not possible.
# These are marked verified=false and must be refreshed with a real key before launch.
REFERENCE: dict[str, dict[str, float | None]] = {
    "chana_raw": {"energy_kcal": 378, "protein_g": 20.47, "fat_g": 6.04, "carbs_g": 62.95, "fiber_g": 12.2,
                  "sugars_g": 10.7, "added_sugars_g": None, "sodium_mg": 24, "saturated_fat_g": 0.603},
    "chana_cooked": {"energy_kcal": 164, "protein_g": 8.86, "fat_g": 2.59, "carbs_g": 27.42, "fiber_g": 7.6,
                     "sugars_g": 4.8, "added_sugars_g": None, "sodium_mg": 7, "saturated_fat_g": 0.269},
    "milk_whole": {"energy_kcal": 61, "protein_g": 3.15, "fat_g": 3.27, "carbs_g": 4.78, "fiber_g": 0.0,
                   "sugars_g": 5.05, "added_sugars_g": None, "sodium_mg": 43, "saturated_fat_g": 1.865},
    "tomato_raw": {"energy_kcal": 18, "protein_g": 0.88, "fat_g": 0.2, "carbs_g": 3.89, "fiber_g": 1.2,
                   "sugars_g": 2.63, "added_sugars_g": None, "sodium_mg": 5, "saturated_fat_g": 0.028},
}
REFERENCE_DESCRIPTIONS = {
    "chana_raw": "Chickpeas (garbanzo beans, bengal gram), mature seeds, raw",
    "chana_cooked": "Chickpeas (garbanzo beans, bengal gram), mature seeds, cooked, boiled, without salt",
    "milk_whole": "Milk, whole, 3.25% milkfat, with added vitamin D",
    "tomato_raw": "Tomatoes, red, ripe, raw, year round average",
}


def _entry(key: str, fdc_id: int, state: str, note: str, rec=None, fetched_at: str | None = None) -> dict:
    if rec is not None:
        per = {k: rec.per_100g.get(k) for k in NUTRIENT_FIELDS}
        return {"key": key, "fdc_id": rec.fdc_id, "description": rec.description, "data_type": rec.data_type,
                "basis": state, "per_100g": per, "energy_basis": rec.energy_basis,
                "source": "USDA FoodData Central", "fetched_at": fetched_at or rec.fetched_at, "verified": True,
                "notes": [n for n in [note, *rec.notes] if n]}
    ref = REFERENCE.get(key)
    return {"key": key, "fdc_id": fdc_id, "description": REFERENCE_DESCRIPTIONS.get(key, key), "data_type": "SR Legacy",
            "basis": state, "per_100g": ref or {k: None for k in NUTRIENT_FIELDS}, "energy_basis": "kcal_1008" if ref else None,
            "source": "USDA FoodData Central reference values, not fetched live", "fetched_at": None, "verified": False,
            "notes": [n for n in [note, "Not fetched live. Refresh with scripts/fdc_sync.py and a real key."] if n]}


def write(entries: list[dict], how: str) -> None:
    doc = {
        "schema_version": 1,
        "generated_by": "backend/scripts/fdc_sync.py",
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "method": how,
        "license": "USDA FoodData Central data is public domain (CC0 1.0).",
        "units": {"energy_kcal": "kcal", "sodium_mg": "mg", "other": "g", "per": "100 g of the food in the state given by basis"},
        "verified": all(e["verified"] for e in entries),
        "note": "Per-food verified flags are authoritative. verified=false entries are reference values to refresh.",
        "foods": entries,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    live = sum(e["verified"] for e in entries)
    print(f"wrote {OUT} with {len(entries)} foods ({live} verified, {len(entries) - live} reference)")


def from_saved_search(paths: list[str], fetched_at: str) -> None:
    by_id = {}
    for p in paths:
        for f in json.loads(Path(p).read_text()).get("foods", []):
            by_id[int(f["fdcId"])] = parse_food(f, fetched_at=fetched_at)
    write([_entry(k, i, s, n, by_id.get(i), fetched_at) for k, i, _, s, n in STAPLES],
          f"imported saved /foods/search responses fetched {fetched_at}")


def live(discover: bool) -> None:
    key = os.environ.get("USDA_FDC_API_KEY") or "DEMO_KEY"
    client = FdcClient(base_url=os.environ.get("USDA_FDC_BASE_URL", "https://api.nal.usda.gov/fdc/v1"), api_key=key)
    found = {}
    if discover:
        for k, i, q, s, n in STAPLES:
            try:
                foods, _, _ = client.search(None, q, page_size=5, data_types=["SR Legacy"])
            except Exception as exc:  # noqa: BLE001
                print(f"{k}: search failed ({getattr(exc, 'code', exc)})")
                continue
            match = next((f for f in foods if f.fdc_id == i), foods[0] if foods else None)
            if match:
                found[i] = match
    else:
        try:
            for rec in client.foods([i for _, i, _, _, _ in STAPLES]):
                found[rec.fdc_id] = rec
        except Exception as exc:  # noqa: BLE001
            print(f"batch fetch failed ({getattr(exc, 'code', exc)}); writing reference values")
    write([_entry(k, i, s, n, found.get(i)) for k, i, _, s, n in STAPLES], "live FDC fetch")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--discover", action="store_true")
    ap.add_argument("--import-search", nargs="+", metavar="JSON")
    ap.add_argument("--fetched-at", default=datetime.now(timezone.utc).isoformat(timespec="seconds"))
    a = ap.parse_args()
    if a.import_search:
        from_saved_search(a.import_search, a.fetched_at)
    else:
        live(a.discover)


if __name__ == "__main__":
    main()
