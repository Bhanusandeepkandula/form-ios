#!/usr/bin/env python3
"""Build ios/FORM/Resources/FoodDB.sqlite, the app's offline food database.

Sources (see README.md for versions, licences and attribution):
  - USDA FoodData Central (CC0): FNDDS 2021-2023 survey foods, SR Legacy, Foundation Foods.
  - Open Food Facts (ODbL), products sold in India only.

Python 3 standard library only. Downloads go to /tmp/fooddb-downloads and are reused on
later runs. The Open Food Facts export is streamed and filtered on the fly; only the
India rows (and only the columns used here) are cached, never the whole file.

Usage: python3 tools/fooddb/build_fooddb.py [--refresh-off]
"""
import argparse
import csv
import datetime
import gzip
import http.client
import json
import os
import re
import sqlite3
import sys
import time
import urllib.request
import zipfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(REPO, "ios", "FORM", "Resources", "FoodDB.sqlite")
ALIASES_CSV = os.path.join(HERE, "aliases.csv")
DL = "/tmp/fooddb-downloads"
UA = "FORM-fooddb-builder/1.0 (offline food database build script)"
MAX_BYTES = 15 * 1024 * 1024

FDC = "https://fdc.nal.usda.gov/fdc-datasets/"
USDA_ATTRIBUTION = "Source: USDA FoodData Central"
# (source, zip file, top-level JSON key, human name, version)
USDA_SETS = [
    ("usda_fndds", "FoodData_Central_survey_food_json_2024-10-31.zip", "SurveyFoods",
     "USDA FoodData Central, Survey Foods (FNDDS 2021-2023)", "2024-10-31"),
    ("usda_sr", "FoodData_Central_sr_legacy_food_json_2018-04.zip", "SRLegacyFoods",
     "USDA FoodData Central, SR Legacy", "2018-04"),
    ("usda_foundation", "FoodData_Central_foundation_food_json_2026-10-29.zip", "FoundationFoods",
     "USDA FoodData Central, Foundation Foods", "2026-10-29"),
]

OFF_URL = "https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz"
OFF_CACHE = os.path.join(DL, "off_india.tsv.gz")      # India rows, needed columns only
OFF_CACHE_META = os.path.join(DL, "off_india.json")
OFF_ATTRIBUTION = ("Contains data from Open Food Facts, available under the "
                   "Open Database License (ODbL)")
OFF_COLS = ["code", "product_name", "brands", "quantity", "categories_en", "countries_tags",
            "energy-kcal_100g", "energy_100g", "proteins_100g", "carbohydrates_100g",
            "fat_100g", "fiber_100g", "completeness", "last_modified_t"]

SCHEMA = """
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE food (
  id INTEGER PRIMARY KEY,
  source TEXT NOT NULL,
  source_id TEXT NOT NULL,
  name TEXT NOT NULL,
  brand TEXT,
  kcal REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL, fat REAL NOT NULL, fibre REAL,
  is_liquid INTEGER NOT NULL DEFAULT 0,
  category TEXT
);
CREATE TABLE portion (food_id INTEGER NOT NULL REFERENCES food(id), label TEXT NOT NULL, grams REAL NOT NULL);
CREATE TABLE barcode (code TEXT PRIMARY KEY, food_id INTEGER NOT NULL REFERENCES food(id));
CREATE VIRTUAL TABLE food_fts USING fts5(name, aliases, tokenize = 'unicode61 remove_diacritics 2');
CREATE INDEX portion_food ON portion(food_id);
"""

# USDA nutrient ids
KCAL, KCAL_ATWATER_SPECIFIC, KCAL_ATWATER_GENERAL = 1008, 2048, 2047
PROTEIN, CARBS, FAT, FAT_NLEA, FIBRE = 1003, 1005, 1004, 1085, 1079

ALCOHOL_NAME = re.compile(r"alcohol|beer|wine|spirit", re.I)
ALCOHOL_CATEGORIES = {"Beer", "Wine", "Liquor and cocktails"}
BEVERAGE_CATEGORIES = {
    "Beverages", "Apple juice", "Baby juice", "Baby water", "Beer", "Bottled water",
    "Citrus juice", "Coffee", "Diet soft drinks", "Diet sport and energy drinks",
    "Enhanced water", "Flavored milk, lowfat", "Flavored milk, nonfat",
    "Flavored milk, reduced fat", "Flavored milk, whole", "Flavored or carbonated water",
    "Formula, prepared from powder", "Formula, ready-to-feed", "Fruit drinks", "Human milk",
    "Liquor and cocktails", "Milk shakes and other dairy drinks", "Milk, lowfat",
    "Milk, nonfat", "Milk, reduced fat", "Milk, whole", "Nutritional beverages",
    "Other diet drinks", "Other fruit juice", "Plant-based milk", "Smoothies and grain drinks",
    "Soft drinks", "Sport and energy drinks", "Tap water", "Tea", "Vegetable juice", "Wine",
}
BEVERAGE_WORD = re.compile(r"\b(milk|juice|tea|coffee|drink|beverage|lassi|buttermilk)s?\b", re.I)
# Dry or solid forms that share a beverage's name or category (coffee powder, tea leaves, ...).
# Solid foods that share a beverage word (coffee cake, buttermilk biscuits, milk chocolate candy).
SOLID_FOOD = re.compile(
    r"\b(candy|candies|bars?|cakes?|cookies?|biscuits?|dough|bread|pudding|cheese|"
    r"custard|pie|sauce|gravy|dessert|frozen novelt\w*)\b", re.I)
# Dry forms of beverages (coffee powder, tea leaves), unless the name says it was made up as a drink.
DRY_FORM = re.compile(
    r"\b(powder|powdered|dry|dried|granules|crystals|leaves|beans|ground|mix|"
    r"unprepared|not reconstituted)\b", re.I)
MADE_UP = re.compile(r"\b(prepared with|made with|diluted|(?<!not )reconstituted)\b", re.I)
OFF_VOLUME = re.compile(r"\d\s*(ml|cl|dl|l|ltr|lt|litres?|liters?)\b", re.I)


def log(*a):
    print(*a, flush=True)


# ---------------------------------------------------------------- downloads

def download(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        log(f"  reuse {path}")
        return path
    log(f"  download {url}")
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=120) as r, open(path + ".part", "wb") as f:
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
    os.replace(path + ".part", path)
    return path


def remote_gz_lines(url):
    """Yield the lines of a remote .gz file as bytes, without saving it.

    If the connection drops, the download resumes with an HTTP Range request and the same
    decompressor carries on, so a 1.5 GB stream does not restart from zero."""
    pos, tries, buf = 0, 0, b""
    state = {"d": zlib.decompressobj(31), "last_modified": None, "total": None}

    def inflate(chunk):
        out = []
        while chunk:
            if state["d"].eof:                       # concatenated gzip members
                state["d"] = zlib.decompressobj(31)
            out.append(state["d"].decompress(chunk))
            chunk = state["d"].unused_data if state["d"].eof else b""
        return b"".join(out)

    while True:
        headers = {"User-Agent": UA}
        if pos:
            headers["Range"] = f"bytes={pos}-"
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120) as r:
                if pos and r.status != 206:
                    raise RuntimeError("server ignored the Range header; cannot resume")
                if not pos:
                    state["last_modified"] = r.headers.get("Last-Modified")
                    state["total"] = int(r.headers.get("Content-Length") or 0)
                    yield state                      # first item: response metadata
                next_report = pos + (100 << 20)
                while True:
                    chunk = r.read(1 << 20)
                    if not chunk:
                        break
                    pos += len(chunk)
                    if pos >= next_report:
                        next_report += 100 << 20
                        log(f"    OFF stream: {pos >> 20} / {state['total'] >> 20} MB")
                    buf += inflate(chunk)
                    lines = buf.split(b"\n")
                    buf = lines.pop()
                    for line in lines:
                        yield line
            break
        except (OSError, http.client.HTTPException) as e:
            tries += 1
            if tries > 8:
                raise
            log(f"    OFF stream interrupted at {pos >> 20} MB ({e}); resuming")
            time.sleep(5 * tries)
    if buf:
        yield buf


def fetch_off_india(refresh):
    """Stream the OFF export, keep rows whose countries_tags include en:india, cache them."""
    if not refresh and os.path.exists(OFF_CACHE) and os.path.exists(OFF_CACHE_META):
        log(f"  reuse {OFF_CACHE}")
        with open(OFF_CACHE_META) as f:
            return json.load(f)
    log(f"  stream {OFF_URL} (filtering to India while streaming)")
    lines = remote_gz_lines(OFF_URL)
    info = next(lines)
    header = next(lines).decode("utf-8").rstrip("\r").split("\t")
    idx = [header.index(c) for c in OFF_COLS]
    ci = header.index("countries_tags")
    scanned = kept = malformed = 0
    with gzip.open(OFF_CACHE + ".part", "wt", encoding="utf-8", newline="") as out:
        w = csv.writer(out, delimiter="\t", lineterminator="\n")
        w.writerow(OFF_COLS)
        for raw in lines:
            scanned += 1
            if b"en:india" not in raw:               # cheap pre-filter before decoding
                continue
            f = raw.decode("utf-8", "replace").rstrip("\r").split("\t")
            if len(f) != len(header):
                malformed += 1
                continue
            if "en:india" not in f[ci].split(","):
                continue
            w.writerow([f[i] for i in idx])
            kept += 1
    os.replace(OFF_CACHE + ".part", OFF_CACHE)
    lm = info["last_modified"]
    version = (datetime.datetime.strptime(lm, "%a, %d %b %Y %H:%M:%S %Z").strftime("%Y-%m-%d")
               if lm else datetime.date.today().isoformat())
    meta = {"url": OFF_URL, "last_modified": lm, "version": version,
            "rows_scanned": scanned, "rows_india": kept, "rows_malformed_skipped": malformed}
    with open(OFF_CACHE_META, "w") as f:
        json.dump(meta, f, indent=1)
    log(f"    scanned {scanned} rows, kept {kept} India rows, skipped {malformed} malformed lines")
    return meta


# ---------------------------------------------------------------- helpers

def tidy_name(desc):
    s = re.sub(r"\s+", " ", desc or "").strip()
    s = re.sub(r"\s*\(Includes foods for USDA's Food Distribution Program\)", "", s, flags=re.I)
    s = re.sub(r"\s+,", ",", s)
    s = re.sub(r",(?=\S)", ", ", s)
    if s.isupper():                       # a few SR names are all caps
        s = s.lower()
    return s[:1].upper() + s[1:]


def num(s):
    try:
        v = float(s)
    except (TypeError, ValueError):
        return None
    return v if v == v else None          # NaN -> None


def amount_str(a):
    a = num(a)
    if a is None:
        return "1"
    return str(int(a)) if a == int(a) else ("%g" % a)


def quality(kcal, p, c, f, tolerance, drops, src, alcohol_ok=False, off=False):
    """Apply the quality rules; return the rule name that drops the row, or None."""
    if None in (kcal, p, c, f) or min(kcal, p, c, f) < 0:
        rule = "missing or negative energy/macro"
    elif kcal > 902:
        rule = "kcal > 902"
    elif off and p + c + f > 102:
        rule = "protein+carbs+fat > 102 g"
    else:
        diff = abs(4 * p + 4 * c + 9 * f - kcal)
        rule = ("Atwater mismatch" if diff > tolerance * kcal and diff > 30 and not alcohol_ok
                else None)
    if rule:
        drops[(src, rule)] = drops.get((src, rule), 0) + 1
    return rule


def usda_is_liquid(name, category):
    if category in ALCOHOL_CATEGORIES or name.lower().startswith("alcoholic beverage"):
        return True
    beverage = category in BEVERAGE_CATEGORIES or bool(BEVERAGE_WORD.search(name.split(",")[0]))
    if not beverage or SOLID_FOOD.search(name):
        return False
    return bool(MADE_UP.search(name)) or not DRY_FORM.search(name)


def usda_portions(source, food):
    out = []
    for p in food.get("foodPortions") or []:
        g = num(p.get("gramWeight"))
        if g is None:
            continue
        if source == "usda_fndds":
            label = (p.get("portionDescription") or "").strip()
            low = label.lower()
            # "Guideline amount per ..." rows are coding aids (e.g. milk per cup of cereal), not portions
            if not label or "quantity not specified" in low or low.startswith("guideline amount"):
                continue
        else:
            unit = ((p.get("measureUnit") or {}).get("name") or "").strip()
            mod = (p.get("modifier") or "").strip()
            amt = amount_str(p.get("amount", p.get("value")))
            if unit == "RACC":
                label = "1 serving (FDA reference)"
            elif unit and unit != "undetermined":
                label = f"{amt} {unit}" + (f", {mod}" if mod else "")
            elif mod:
                label = f"{amt} {mod}"
            else:
                continue
        out.append((re.sub(r"\s+", " ", label), g))
    return out


# ---------------------------------------------------------------- loaders

def load_usda(drops, counts):
    foods = []
    for source, fname, key, _, _ in USDA_SETS:
        path = download(FDC + fname, os.path.join(DL, fname))
        with zipfile.ZipFile(path) as z:
            data = json.loads(z.read(z.namelist()[0]))[key]
        counts[(source, "read")] = len(data)
        for fd in data:
            v = {}
            for n in fd.get("foodNutrients") or []:
                nid, amt = (n.get("nutrient") or {}).get("id"), n.get("amount")
                if nid is not None and amt is not None and nid not in v:
                    v[nid] = float(amt)
            kcal = next((v[i] for i in (KCAL, KCAL_ATWATER_SPECIFIC, KCAL_ATWATER_GENERAL) if i in v), None)
            p, c = v.get(PROTEIN), v.get(CARBS)
            f = v.get(FAT, v.get(FAT_NLEA))
            fibre = v.get(FIBRE)
            name = tidy_name(fd.get("description"))
            category = ((fd.get("foodCategory") or {}).get("description")
                        or (fd.get("wweiaFoodCategory") or {}).get("wweiaFoodCategoryDescription"))
            alcohol = bool(ALCOHOL_NAME.search(name)) or category in ALCOHOL_CATEGORIES
            if quality(kcal, p, c, f, 0.25, drops, source, alcohol_ok=alcohol):
                continue
            portions, seen = [], set()
            for label, g in usda_portions(source, fd):
                g = round(g, 2)
                if not (0 < g <= 2000):
                    drops[(source, "portion grams outside (0, 2000]")] = \
                        drops.get((source, "portion grams outside (0, 2000]"), 0) + 1
                    continue
                k = (label.lower(), g)
                if k not in seen:
                    seen.add(k)
                    portions.append((label, g))
            foods.append({
                "source": source, "source_id": str(fd["fdcId"]), "name": name, "brand": None,
                "kcal": round(kcal, 1), "protein": round(p, 2), "carbs": round(c, 2),
                "fat": round(f, 2), "fibre": None if fibre is None or fibre < 0 else round(fibre, 2),
                "is_liquid": int(usda_is_liquid(name, category)), "category": category,
                "portions": portions, "barcode": None,
            })
    return foods


def load_off(drops, counts):
    rows = []
    with gzip.open(OFF_CACHE, "rt", encoding="utf-8", newline="") as f:
        r = csv.DictReader(f, delimiter="\t")
        for row in r:
            counts[("off", "read")] = counts.get(("off", "read"), 0) + 1
            code = (row["code"] or "").strip()
            name = re.sub(r"\s+", " ", row["product_name"] or "").strip()
            if not code.isdigit():
                drops[("off", "missing or non-numeric barcode")] = drops.get(("off", "missing or non-numeric barcode"), 0) + 1
                continue
            if len(name) < 3 or re.fullmatch(r"[\d\s\-]+", name) or name == code:
                drops[("off", "name missing, < 3 chars or only a barcode")] = \
                    drops.get(("off", "name missing, < 3 chars or only a barcode"), 0) + 1
                continue
            kcal = num(row["energy-kcal_100g"])
            if kcal is None:
                kj = num(row["energy_100g"])
                kcal = kj / 4.184 if kj is not None else None
            p, c, fat = num(row["proteins_100g"]), num(row["carbohydrates_100g"]), num(row["fat_100g"])
            if quality(kcal, p, c, fat, 0.20, drops, "off", alcohol_ok=bool(ALCOHOL_NAME.search(name)), off=True):
                continue
            fibre = num(row["fiber_100g"])
            if fibre is not None and (fibre < 0 or fibre > 100):
                fibre = None
            brand = re.sub(r"\s+", " ", row["brands"] or "").strip() or None
            cats = [x.strip() for x in (row["categories_en"] or "").split(",")]
            category = next((x for x in cats if x and not re.match(r"^[a-z]{2}:", x)), None)
            filled = sum(x is not None for x in (fibre, brand, category)) + bool(row["quantity"].strip())
            rows.append({
                "source": "off", "source_id": code, "name": name, "brand": brand,
                "kcal": round(kcal, 1), "protein": round(p, 2), "carbs": round(c, 2),
                "fat": round(fat, 2), "fibre": None if fibre is None else round(fibre, 2),
                "is_liquid": int(bool(OFF_VOLUME.search(row["quantity"] or ""))),
                "category": category, "portions": [], "barcode": code,
                "_rank": (filled, num(row["completeness"]) or 0, num(row["last_modified_t"]) or 0),
            })
    # Deduplicate by barcode, keeping the most complete row.
    best = {}
    for row in rows:
        cur = best.get(row["barcode"])
        if cur is None or row["_rank"] > cur["_rank"]:
            best[row["barcode"]] = row
    dups = len(rows) - len(best)
    if dups:
        drops[("off", "duplicate barcode")] = dups
    # Most complete first, so a size trim drops the least complete rows.
    return sorted(best.values(), key=lambda r: r["_rank"], reverse=True)


def load_aliases(foods):
    """Map aliases.csv rows to USDA foods. Each match must hit exactly one food."""
    by_id = {f["source_id"]: f for f in foods if f["source"].startswith("usda")}
    usda = list(by_id.values())
    errors, applied = [], 0
    with open(ALIASES_CSV, newline="", encoding="utf-8") as fh:
        for line_no, row in enumerate(csv.DictReader(fh), start=2):
            match = (row.get("match") or "").strip()
            words = [a.strip() for a in (row.get("aliases") or "").split("|") if a.strip()]
            if not match or not words:
                errors.append(f"line {line_no}: empty match or aliases")
                continue
            if match.lower().startswith("fdc:"):
                hit = [by_id[match[4:]]] if match[4:] in by_id else []
            else:
                m = match.lower()
                hit = [f for f in usda if m in f["name"].lower()]
            if len(hit) != 1:
                names = "; ".join(f'{f["name"]} (fdc:{f["source_id"]})' for f in hit[:6])
                errors.append(f"line {line_no}: '{match}' matches {len(hit)} foods {names}")
                continue
            target = hit[0].setdefault("aliases", [])
            for w in words:
                if w.lower() not in (x.lower() for x in target):
                    target.append(w)
            applied += 1
    if errors:
        sys.exit("aliases.csv errors:\n  " + "\n  ".join(errors))
    return applied


# ---------------------------------------------------------------- build

def write_db(path, foods, sources):
    if os.path.exists(path):
        os.remove(path)
    db = sqlite3.connect(path)
    db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;" + SCHEMA)
    now = datetime.datetime.now(datetime.timezone.utc)
    db.executemany("INSERT INTO meta VALUES (?, ?)", [
        ("version", now.strftime("%Y%m%d")),
        ("built_at", now.replace(microsecond=0).isoformat()),
        ("sources", json.dumps(sources, ensure_ascii=False)),
    ])
    portions = barcodes = 0
    for i, f in enumerate(foods, start=1):
        db.execute("INSERT INTO food VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                   (i, f["source"], f["source_id"], f["name"], f["brand"], f["kcal"], f["protein"],
                    f["carbs"], f["fat"], f["fibre"], f["is_liquid"], f["category"]))
        db.executemany("INSERT INTO portion VALUES (?,?,?)", [(i, l, g) for l, g in f["portions"]])
        portions += len(f["portions"])
        if f["barcode"]:
            db.execute("INSERT INTO barcode VALUES (?,?)", (f["barcode"], i))
            barcodes += 1
        db.execute("INSERT INTO food_fts(rowid, name, aliases) VALUES (?,?,?)",
                   (i, f["name"], " | ".join(f.get("aliases", []))))
    db.execute("INSERT INTO food_fts(food_fts) VALUES ('optimize')")
    db.commit()
    db.execute("PRAGMA journal_mode=DELETE")
    db.execute("VACUUM")
    db.close()
    return portions, barcodes


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--refresh-off", action="store_true",
                    help="re-stream the Open Food Facts export instead of reusing the cached India rows")
    args = ap.parse_args()
    os.makedirs(DL, exist_ok=True)
    drops, counts = {}, {}

    log("USDA FoodData Central")
    usda = load_usda(drops, counts)
    log("Open Food Facts (India)")
    off_meta = fetch_off_india(args.refresh_off)
    off = load_off(drops, counts)

    applied = load_aliases(usda)

    sources = [{"name": n, "version": v, "licence": "CC0 1.0 (public domain)", "url": FDC + fn,
                "attribution": USDA_ATTRIBUTION} for _, fn, _, n, v in USDA_SETS]
    sources.append({"name": "Open Food Facts (products sold in India)", "version": off_meta["version"],
                    "licence": "ODbL 1.0 (database), DbCL 1.0 (contents)", "url": OFF_URL,
                    "attribution": OFF_ATTRIBUTION})

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    tmp = OUT + ".tmp"
    off_kept = len(off)
    while True:
        portions, barcodes = write_db(tmp, usda + off[:off_kept], sources)
        size = os.path.getsize(tmp)
        if size <= MAX_BYTES or off_kept == 0:
            break
        # Too big: drop the least complete OFF rows (the list is sorted most complete first).
        per_row = max(1, size // max(1, len(usda) + off_kept))
        off_kept = max(0, off_kept - (size - MAX_BYTES) // per_row - 100)
        log(f"  {size / 1e6:.1f} MB is over the limit; retrying with {off_kept} OFF rows")
    os.replace(tmp, OUT)

    log("\nRows read / kept per source")
    kept = {}
    for f in usda + off[:off_kept]:
        kept[f["source"]] = kept.get(f["source"], 0) + 1
    for s in [u[0] for u in USDA_SETS] + ["off"]:
        log(f"  {s:16} read {counts.get((s, 'read'), 0):7}   kept {kept.get(s, 0):7}")
    if off_kept < len(off):
        log(f"  off trimmed for size: {len(off) - off_kept} least complete rows left out")
    log("\nDropped by quality rule")
    for (s, rule), n in sorted(drops.items()):
        log(f"  {s:16} {rule:45} {n:7}")
    log(f"\nAlias rows applied: {applied}")
    log(f"Portions: {portions}   Barcodes: {barcodes}   Foods: {len(usda) + off_kept}")
    log(f"Wrote {OUT}: {os.path.getsize(OUT) / 1e6:.2f} MB ({os.path.getsize(OUT)} bytes)")


if __name__ == "__main__":
    main()
