# Contracts

Files the iOS app and the backend share. Generated files are committed so the app can be built without
running the server.

| File | What it is | How it is made |
|---|---|---|
| `openapi.json` | OpenAPI 3.1 schema of the FORM API (35 paths). Request and response models, error envelope, auth. | `backend/scripts/export_openapi.py` from the running app. `--check` fails when it is stale. |
| `foods_seed.json` | Staple foods with USDA FoodData Central per-100 g nutrients. | `backend/scripts/fdc_sync.py` |

## openapi.json

- Auth is HTTP bearer. Get tokens from `/v1/auth/apple` (or `/v1/auth/dev` in development).
- Every error response uses `ErrorResponse`: `{"error": {"code", "message", "request_id", "details"}}`.
- `POST /v1/coach/messages` is documented with the `CoachReplyOut` JSON body, which is what you get with
  `Accept: application/json`. The default response is a `text/event-stream`. Its event names and JSON shapes
  are in `backend/README.md` under "Coach streaming"; OpenAPI cannot describe SSE events.
- Lists return `Page` objects: `{"items": [...], "next_cursor": string | null}`.
- `GET /v1/media/{key}` (development file serving for signed URLs) is intentionally left out.

Regenerate after any API change:

```bash
cd backend && .venv/bin/python scripts/export_openapi.py
```

## foods_seed.json

Each food has `key`, `fdc_id`, `description`, `data_type`, `basis` (the state the values describe: `raw`,
`cooked` or `as_sold`), `per_100g` (`energy_kcal`, `protein_g`, `fat_g`, `carbs_g`, `fiber_g`, `sugars_g`,
`added_sugars_g`, `sodium_mg`, `saturated_fat_g`), `energy_basis`, `source`, `fetched_at`, `verified` and `notes`.

- Nutrient ids: 1008 energy, 1003 protein, 1004 fat, 1005 carbohydrate, 1079 fibre, 2000 sugars,
  1235 added sugars, 1093 sodium, 1258 saturated fat. When 1008 is missing (common in Foundation foods),
  energy falls back to 2048 (Atwater specific factors) then 2047 (Atwater general factors).
- A `null` nutrient means FDC does not report it for that food. It is not zero.
- `verified: true` foods were fetched live from FDC on 2026-11-29 (`fetched_at`), through two saved
  `/foods/search` responses because `DEMO_KEY` allowed only 10 requests that hour.
- `verified: false` foods (chana raw and cooked, whole milk, tomato) hold reference values that were not
  fetched live. The file's top level `verified` is `false` because of them. Refresh with a real key:

```bash
cd backend && USDA_FDC_API_KEY=... .venv/bin/python scripts/fdc_sync.py
```

- Moong and toor dal use whole mung bean and pigeon pea entries; split dehulled dal differs slightly.
- Data license: USDA FoodData Central is public domain (CC0 1.0).
