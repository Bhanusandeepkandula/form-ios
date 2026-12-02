# FoodDB: the app's offline food database

`build_fooddb.py` builds `ios/FORM/Resources/FoodDB.sqlite` from public food composition
data that is free to ship. It uses the Python 3 standard library only.

## Rebuild

```sh
python3 tools/fooddb/build_fooddb.py                # reuses files already in /tmp/fooddb-downloads
python3 tools/fooddb/build_fooddb.py --refresh-off  # also re-streams the Open Food Facts export
```

- Downloads go to `/tmp/fooddb-downloads/` (never into the repo) and are reused on later runs.
- The Open Food Facts export (about 1.5 GB gzipped) is streamed and filtered on the fly; only
  the rows sold in India, and only the columns the build uses, are cached as
  `off_india.tsv.gz`. The first run is network bound (roughly half an hour on a fast line);
  later runs take seconds.
- The script prints rows read and kept per source, how many rows each quality rule dropped,
  and the final file size. It writes to a temporary file, runs `VACUUM`, then replaces the
  output. If the file would exceed 15 MB it leaves out the least complete Open Food Facts rows
  and says how many.
- To change a USDA release, edit `USDA_SETS` at the top of the script (file names come from
  https://fdc.nal.usda.gov/download-datasets/).

## Sources

| Source | Version used | Licence | Download |
|---|---|---|---|
| USDA FoodData Central, Survey Foods (FNDDS 2021-2023) | FDC release 2024-10-31 | CC0 1.0 (public domain) | https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2024-10-31.zip |
| USDA FoodData Central, SR Legacy | April 2018 | CC0 1.0 (public domain) | https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip |
| USDA FoodData Central, Foundation Foods | FDC release 2026-10-29 | CC0 1.0 (public domain) | https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2026-10-29.zip |
| Open Food Facts, products whose `countries_tags` include `en:india` | nightly export, date stored in the database | ODbL 1.0 (database), DbCL 1.0 (contents) | https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz |

IFCT 2017, INDB and anything derived from them are deliberately not used.

The exact versions of a built file are in its `meta` table (`version`, `built_at`, and
`sources`, a JSON list of `{name, version, licence, url, attribution}`).

## Required attribution

Show these lines in the app (for example on an About or data sources screen):

- **USDA:** "Source: USDA FoodData Central"
- **Open Food Facts:** "Contains data from Open Food Facts, available under the Open Database
  License (ODbL)"

The Open Food Facts rows in `FoodDB.sqlite` form a derived database, so that subset must stay
under the ODbL (https://opendatacommons.org/licenses/odbl/1-0/). This script, together with
`aliases.csv`, is the published method for producing it from the public export (ODbL section
4.6). Product images are not included.

## What the build keeps

Every food row holds energy, protein, carbohydrate, fat and (when known) fibre per 100 g
(per 100 ml for Open Food Facts drinks).

- **USDA energy:** nutrient 1008 (kcal). For Foundation Foods without it, 2048 (Atwater
  specific), then 2047 (Atwater general). Fat falls back to 1085 (total fat, NLEA) when 1004
  is missing.
- **Names:** the USDA description, tidied (spacing, sentence case, the "Includes foods for
  USDA's Food Distribution Program" note removed). Open Food Facts rows use `product_name`
  and keep `brands` in `brand`.
- **Portions:** grams must be in (0, 2000]. SR Legacy and Foundation labels are built from
  amount + unit + modifier ("1 cup, chopped"); Foundation's RACC rows become
  "1 serving (FDA reference)". FNDDS uses `portion_description`, skipping
  "Quantity not specified" and the "Guideline amount per ..." coding rows.
- **is_liquid:** USDA beverage categories, or a name whose first part says milk, juice, tea,
  coffee, drink, beverage, lassi or buttermilk, minus dry forms (powder, leaves, instant
  "not reconstituted") and solid foods (coffee cake, buttermilk biscuits). Open Food Facts rows
  whose `quantity` is in ml, cl or l.

### Quality rules

- Drop rows with missing or negative energy, protein, carbohydrate or fat, or more than
  902 kcal per 100 g.
- Atwater check, est = 4 × protein + 4 × carbs + 9 × fat: drop USDA rows where
  |est − kcal| > 25 % of kcal and > 30 kcal, unless the name says alcohol, beer, wine or
  spirit (or the FNDDS category is beer, wine or liquor). Open Food Facts rows use 20 %.
  Because USDA carbohydrate is "by difference" (it includes fibre), this also drops some very
  high-fibre foods such as several ground spices.
- Open Food Facts only: drop rows whose protein + carbs + fat exceed 102 g per 100 g, rows
  without a numeric barcode, and names under 3 characters or made only of digits. Duplicate
  barcodes keep the most complete row.

## aliases.csv

Columns `match,aliases`. `match` is `fdc:<fdc_id>` or a case-insensitive substring of a USDA
name that must match exactly one food; the build stops with an error if it matches none or
several. `aliases` are `|`-separated extra search words (Indian English, Hindi, Telugu,
Tamil). They are stored in `food_fts.aliases` joined with `" | "`, so the app can split on
`|` and compare whole phrases.

Add an alias only when the record really is that food. Dishes map to FNDDS cooked-dish
records, single foods to SR Legacy. Some common foods have no faithful USDA record and are
left without an alias on purpose (for example poha, lassi, chole, egg curry, masala dosa and
jaggery); note that USDA's "Groundcherries (cape-gooseberries or poha)" is a fruit, not
flattened rice.
