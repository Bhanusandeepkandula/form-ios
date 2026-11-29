# FORM API

FastAPI service behind the FORM iOS app. It owns sign in, the AI coach (OpenAI Responses API with tools),
plan change proposals, meal photo scans, recipe nutrition from USDA FoodData Central, recipe photo jobs,
weekly reports, export and account deletion. Health records stay on the phone by default; the server only
sees minimised daily summaries the person chooses to sync.

The OpenAI key exists only on the server. It is never sent to the app, logged or returned in errors.

## Run it

### Docker compose (API, PostgreSQL, Redis)

```bash
cd infra
docker compose up --build          # http://localhost:8000/docs
```

Optional MinIO for S3 style storage (the API creates the private bucket itself):

```bash
STORAGE_ENDPOINT=http://minio:9000 docker compose --profile s3 up --build
```

Secrets go in the repository root `.env` (git ignored): `OPENAI_API_KEY`, `JWT_SECRET`, `USDA_FDC_API_KEY`.
The compose file defaults to `ENV=development`, which enables the development login.

Behind a TLS-intercepting proxy, build the image with the proxy CA as a BuildKit secret (it never lands in a layer):

```bash
docker build --secret id=extra_ca,src=/path/to/ca.crt -f infra/Dockerfile -t form-api .
```

### Without Docker

```bash
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
export ENV=development
.venv/bin/alembic upgrade head                      # SQLite at backend/.data/form.db unless DATABASE_URL is set
.venv/bin/uvicorn app.main:create_app --factory --reload
```

No OpenAI key? Run the mock in another terminal and point the API at it. It streams short replies,
calls one tool when a message mentions "targets", and returns 1 px images.

```bash
.venv/bin/python scripts/mock_openai.py --port 8799
OPENAI_API_KEY=sk-mock OPENAI_BASE_URL=http://127.0.0.1:8799/v1 .venv/bin/uvicorn app.main:create_app --factory
```

### Tests and tools

```bash
.venv/bin/python -m pytest                                    # SQLite, no network
FORM_TEST_DATABASE_URL=postgresql://user@host:5432/form_test .venv/bin/python -m pytest   # same suite on PostgreSQL
.venv/bin/python scripts/export_openapi.py                    # writes contracts/openapi.json (--check in CI)
USDA_FDC_API_KEY=... .venv/bin/python scripts/fdc_sync.py     # refresh contracts/foods_seed.json
```

## Environment

Every variable is listed in `backend/.env.example`. The important ones:

| Variable | Default | Notes |
|---|---|---|
| `ENV` | `production` | `development` enables `POST /v1/auth/dev`. Outside development, `JWT_SECRET` must be 32+ chars. |
| `DATABASE_URL` | SQLite file | `postgresql://...` in production (psycopg 3 driver is added automatically). |
| `REDIS_URL` | empty | Rate limits. Falls back to in-memory if empty or unreachable. |
| `OPENAI_API_KEY` | empty | Empty means AI routes return `503 ai_not_configured`. |
| `OPENAI_COACH_MODEL` | `gpt-6.2-sol` | Coach chat. |
| `OPENAI_REASONING_MODEL` | `gpt-6.2-astra` | Used when the app sends `"deep": true`. |
| `OPENAI_VISION_MODEL` | `gpt-6.2-sol` | Meal scans. |
| `OPENAI_CHEAP_MODEL` | `gpt-6-luna` | The "Lite" model: used when the app sends `"lite": true`, and automatically once 80 % of a cap is spent. |
| `OPENAI_IMAGE_MODEL` | `gpt-image-2.6-sunburst` | Recipe photos. |
| `AI_MONTHLY_BUDGET_USD` | `10` | Global monthly cap. `AI_USER_MONTHLY_BUDGET_USD` sets a per-user cap (defaults to the global one). |
| `STORAGE_ENDPOINT` | empty | S3 compatible endpoint. Empty stores files on disk with HMAC signed URLs. `STORAGE_PUBLIC_ENDPOINT` is the host the phone can reach. |
| `USDA_FDC_API_KEY` | `DEMO_KEY` | Sent as `X-Api-Key`, never in a URL. |

Model prices live in the `ai_model_prices` table, seeded by the first migration with placeholder values
marked `verified = false`. Update the rows from the live OpenAI pricing page before launch. A model with no
row is charged at the highest configured rate so the caps stay safe.

## How the iOS app calls it

Base URL: `http://localhost:8000` locally (from the simulator; from a phone use the Mac's LAN address or a
tunnel), production host in `contracts/openapi.json` `servers`. Every route except `/healthz` and
`/v1/auth/*` needs `Authorization: Bearer <access_token>`.

### Conventions

- JSON in and out, UTF-8, timestamps are ISO 8601 UTC (`2026-11-29T02:22:12.606380Z`), dates are `YYYY-MM-DD`.
- Send `X-Request-ID` if you have one; every response echoes `X-Request-ID`. Quote it in bug reports.
- Errors always use one envelope, with a stable `code` to switch on:

```json
{"error": {"code": "proposal_not_pending", "message": "This proposal is already accepted.",
           "request_id": "9d7b422205784e8da4a3a214c6481c82", "details": {"status": "accepted"}}}
```

  Common codes: `validation_error` (422, `details` lists `{loc, msg, type}`), `unauthorized`, `missing_token`,
  `invalid_token`, `token_expired` (401, refresh then retry), `consent_required` (403, `details.consent` names it),
  `not_found` and `*_not_found` (404, also returned for other users' ids), `stale_revision` (409),
  `proposal_expired` (410), `payload_too_large` (413), `unsupported_image` (415), `rate_limited` (429 with
  `Retry-After`), `ai_budget_exceeded` (429, `details.scope` is `user` or `global`, `details.resets_at`),
  `ai_invalid_output` (502), `ai_not_configured`, `ai_unavailable`, `ai_timeout`, `upstream_unavailable` (503).
- Lists are cursor paginated: `?limit=20&cursor=...` returns `{"items": [...], "next_cursor": "..." | null}`.
- `Idempotency-Key` (8 to 128 chars of `A-Z a-z 0-9 - _ : .`) is honoured on `POST /v1/recipes`,
  `POST /v1/recipes/{id}/image`, `POST /v1/meals/scan` and `POST /v1/coach/messages`. Reuse the key when you
  retry after a timeout; the stored response comes back with `Idempotent-Replayed: true` and no second AI charge.
  The same key with a different body is `422 idempotency_key_reused`. Keys live 24 hours.
- Limits: JSON bodies 256 KB, photo uploads 8 MB, 120 requests per minute per user, 12 AI requests per minute.

### Sign in

1. Use `ASAuthorizationAppleIDProvider` with a random nonce. Set `request.nonce = sha256(rawNonce)`.
2. `POST /v1/auth/apple` with `{"identity_token": "<JWT from Apple>", "nonce": "<rawNonce>", "full_name": "Ravi"}`
   (`full_name` only on first sign in, when Apple provides it).
3. The response, also returned by `/v1/auth/refresh` and `/v1/auth/dev`:

```json
{"access_token": "eyJ...", "token_type": "bearer", "expires_in": 900,
 "refresh_token": "s0bdlU3j...", "refresh_expires_in": 2592000,
 "user_id": "ede66b20-32c5-4333-bdfb-1213606aac76", "is_new_user": true}
```

4. Keep both tokens in the Keychain. On `401 token_expired`, call `POST /v1/auth/refresh` with
   `{"refresh_token": "..."}`. Each refresh token works once; the response has a new one. Presenting an old one
   revokes the whole session (`refresh_token_reused`) and the user signs in again. Serialize refreshes so two
   requests never refresh with the same token.
5. Sign out: `POST /v1/auth/logout` with the refresh token (204).
6. Development builds can use `POST /v1/auth/dev` with `{"handle": "owner"}` when the server runs with `ENV=development`.

### Consent (check before any AI feature)

`GET /v1/consents` returns three flags with descriptions. Set one with `PUT /v1/consents/{kind}` and `{"granted": true}`.

| Kind | Unlocks |
|---|---|
| `ai_processing` | Coach, meal scan and recipe photos (data goes to OpenAI). Without it these return `403 consent_required`. |
| `health_sync` | `PUT /v1/health/daily/{date}`. Withdrawing it deletes every synced summary. |
| `ai_health_sharing` | Coach tools may read synced health summaries. Without it they answer "not shared" and never guess. |

Sync a day with `PUT /v1/health/daily/2026-11-29` and only the fields you have, for example
`{"weight_kg": 149.6, "intake_kcal": 2280, "protein_g": 128, "steps": 6400, "sleep_minutes": 410, "water_ml": 1750, "exercise_minutes": 35,
"provenance": {"weight_kg": "measured", "intake_kcal": "manual"}}`. Missing stays missing (null), never zero.

### Coach streaming (`POST /v1/coach/messages`)

Request: `{"text": "Can you swap dinner tomorrow?", "conversation_id": null, "deep": false, "lite": false}`
(`lite` routes to `OPENAI_CHEAP_MODEL`, the app's "Lite" setting). Omit
`conversation_id` to start a conversation; send the one from the `conversation` event to continue it.
Send `Accept: text/event-stream` (the default). Errors found before streaming (consent, budget, rate limit,
unknown conversation) are normal JSON error responses with an HTTP status. Once the stream starts the status
is 200 and problems arrive as an `error` event.

Server-sent events, each `event: <name>`, `id: <n>`, `data: <one JSON object>`, blank line:

| Event | When | `data` |
|---|---|---|
| `conversation` | first, always | `{"conversation_id", "user_message_id", "assistant_message_id", "model", "prompt_version"}` (replays add `"replayed": true`) |
| `text.delta` | text arrives | `{"text": "next chunk"}`. Append chunks in order. |
| `block` | a card is ready | `{"block": Block}`, one card of the coach reply schema v1 (metric, chart, meal, plan, choices, action, warning, follow_ups). Unknown types: skip. See docs/revamp/AI_COACH.md. |
| `tool.started` | a tool runs on the server | `{"call_id", "name"}`. Show a quiet "checking your plan" state if you like. |
| `tool.completed` | tool finished | `{"call_id", "name", "ok": true, "error_code": null}` |
| `proposal.created` | coach proposed a change | `{"proposal": Proposal}` (shape below). Render a card with accept and reject. |
| `action.suggested` | coach offers an action | `{"type": "generate_recipe_image", "recipe_id": "..."}`. Show a button; nothing ran yet. |
| `message.completed` | last event on success | `{"assistant_message_id", "conversation_id", "text", "proposal_ids": [...], "reply": {"version": 1, "blocks": [...]}, "usage": {"input_tokens", "output_tokens", "cost_usd", "model_calls"}}`. `text` is the full reply; prefer it over the concatenated deltas. `reply` is the whole structured reply (text block first, then cards, proposal cards included). `text` can be empty when the reply is cards only. |
| `error` | last event on failure | `{"code", "message", "retryable"}`. Codes: `ai_timeout`, `ai_rate_limited`, `ai_upstream_error`, `ai_unavailable`, `ai_budget_exceeded`, `internal_error`. Keep the partial text, show the message. |

A real stream (deltas shortened):

```text
event: conversation
id: 1
data: {"conversation_id": "7330a21f-...", "user_message_id": "22ebc609-...", "assistant_message_id": "94e76b47-...", "model": "gpt-6.2-sol", "prompt_version": "coach-2026-11-29.1"}

event: tool.started
id: 2
data: {"call_id": "call_0", "name": "propose_meal_replacement"}

event: tool.completed
id: 3
data: {"call_id": "call_0", "name": "propose_meal_replacement", "ok": true, "error_code": null}

event: proposal.created
id: 4
data: {"proposal": {"id": "53178809-...", "kind": "meal_replacement", "status": "pending", ...}}

event: text.delta
id: 5
data: {"text": "I suggested egg bhurji for dinner. "}

event: message.completed
id: 6
data: {"assistant_message_id": "94e76b47-...", "conversation_id": "7330a21f-...", "text": "I suggested egg bhurji for dinner. Accept it if it works for you.", "proposal_ids": ["53178809-..."], "usage": {"input_tokens": 2200, "output_tokens": 280, "cost_usd": 0.0097, "model_calls": 2}}
```

Cancel by closing the connection. The partial reply is saved with status `cancelled`. To retry safely after a
dropped connection, resend with the same `Idempotency-Key`: a finished reply is replayed as a short stream
(`conversation`, one `text.delta`, any `block`, any `proposal.created`, `message.completed`) without calling the model again.

`Accept: application/json` returns one object instead:
`{"conversation_id", "user_message_id", "assistant_message_id", "text", "proposals": [Proposal], "suggested_actions": [...], "usage", "prompt_version", "model"}`.

History: `GET /v1/coach/conversations`, `GET /v1/coach/conversations/{id}/messages` (oldest first),
`DELETE /v1/coach/conversations/{id}`.

### Proposals

The coach never changes a plan. Every `propose_*` and `create_*` tool creates a proposal that waits for the
person. `GET /v1/proposals?status=pending` lists them.

```json
{
  "id": "53178809-75bd-4b53-9c6b-3bd48e38f5cf",
  "kind": "meal_replacement",
  "plan_kind": "meal_plan",
  "title": "Swap dinner on 2026-11-30 for Egg bhurji with 2 rotis",
  "status": "pending",
  "reason": "Lunch was light on protein.",
  "trigger": "coach_chat",
  "confidence": "moderate",
  "warnings": [],
  "changes": [
    {"path": "days.2026-11-30.dinner",
     "previous": null,
     "new": {"name": "Egg bhurji with 2 rotis", "items": [{"name": "eggs", "grams": 150.0}, {"name": "roti", "grams": 80.0}],
             "notes": "Cook with 1 tsp oil.", "provenance": "planned"}}
  ],
  "base_revision": 0,
  "result_revision": null,
  "expires_at": "2026-12-01T02:22:12.605739Z",
  "created_at": "2026-11-29T02:22:12.606380Z",
  "decided_at": null,
  "conversation_id": "7330a21f-25d2-4f75-90a0-eb9777ab72ef"
}
```

- `kind`: `meal_replacement`, `weekly_meal_plan`, `workout_adjustment`, `schedule_change`, `grocery_list`, `reminder`.
- `status`: `pending`, `accepted`, `rejected`, `expired`, `stale`.
- `changes` is the diff to show. `previous` is the value when the proposal was made; `new: null` removes the entry.
- `warnings` are plain sentences to show on the card, for example an over-budget grocery list or a beginner intensity note.
- `POST /v1/proposals/{id}/accept` returns `{"proposal": Proposal, "plan": {"kind", "revision", "data", "updated_at"}}`.
  It fails with `409 stale_revision` (plan changed since, `details` has both revisions), `410 proposal_expired`
  or `409 proposal_not_pending`. Ask the coach again in the first two cases.
- `POST /v1/proposals/{id}/reject` returns `{"proposal": Proposal, "plan": null}`.

### Plans

Plans are JSON documents with an integer revision: `meal_plan`, `workout_plan`, `schedule`, `pantry`, `grocery`.
Accepted proposals write to them, so the device should read them back. `GET /v1/plans/{kind}`,
`PUT /v1/plans/{kind}` with `{"base_revision": 3, "data": {...}}` (409 `stale_revision` if someone else wrote first),
`GET /v1/plans/{kind}/revisions` for history. Shapes the coach writes:

- `meal_plan`: `{"days": {"2026-11-30": {"breakfast" | "lunch" | "snack" | "dinner": {"name", "items": [{"name", "grams"}], "notes", "provenance": "planned"}}}}`
- `workout_plan`: `{"days": {"2026-11-30": {"title", "duration_min", "intensity": "rest|very_light|light|moderate", "exercises": [{"name", "sets", "reps"}], "provenance": "planned"}}}`
- `schedule`: `{"meal_time" | "workout_time" | "sleep_window" | "prep_day": {"<key>": {"time": "HH:MM"}}, "reminders": {"<id>": {"title", "local_date", "local_time", "repeat"}}}`
- `grocery`: `{"lists": {"2026-11-30": {"items": [{"name", "quantity", "unit", "estimated_cost_usd"}], "estimated_total_usd", "prices": "estimated"}}}`
- `pantry`: `{"items": {...}}` written by the device.

### Meal scan (`POST /v1/meals/scan`)

`multipart/form-data` with `image` (JPEG, PNG, WebP or HEIC, 8 MB max) and optional `note`. Send an
`Idempotency-Key`. Nothing is saved: show the candidates for review, ask the questions, then log the meal on the
device. Weights are ranges, nutrition is calculated from USDA data for matched foods and is `null` otherwise.

```json
{"scan_id": "20f82554e3724046bc01876f02b555d1", "status": "needs_review", "saved": false, "provenance": "estimated",
 "candidates": [{"name": "White rice", "food_key": "rice_white_cooked", "grams": {"low": 150.0, "high": 220.0},
                 "preparation": "steamed", "confidence": 0.7, "assumptions": ["assumed plain white rice"],
                 "may_contain_hidden_fat": false,
                 "estimated_nutrition": {"energy_kcal": {"low": 195.0, "high": 286.0}, "protein_g": {"low": 4.0, "high": 5.9},
                                         "carbs_g": {"low": 42.3, "high": 62.0}, "fat_g": {"low": 0.4, "high": 0.6},
                                         "fiber_g": {"low": 0.6, "high": 0.9}, "source": "USDA FDC 168878", "verified": true}}],
 "clarifying_questions": ["Was this cooked with oil, ghee or butter, or served with a sauce? About how much?"],
 "overall_confidence": 0.6, "notes": "Portion is an estimate.", "model": "gpt-6.2-sol", "prompt_version": "meal-scan-2026-11-29.1"}
```

If the model returns invalid JSON twice the answer is `502 ai_invalid_output`: offer manual logging.

### Foods and recipe nutrition

- `GET /v1/foods/search?q=chicken breast` searches Foundation and SR Legacy foods (cached 30 days). `source` is
  `fdc`, `fdc_cache` or `seed_fallback` when FDC is unreachable or rate limited.
- `GET /v1/foods/seed` returns the bundled staples from `contracts/foods_seed.json`; `GET /v1/foods/{fdc_id}` one food.
- `POST /v1/recipes/nutrition` with ingredients in grams, each with `food_key` or `fdc_id` and the `state` it was
  weighed in. If the state differs from the food data (`food.basis`), send `yield_factor` = cooked weight / raw
  weight, otherwise the answer is `422 yield_factor_required`. Totals, per serving, optional per 100 g cooked
  (`cooked_total_grams`), energy from macros at 4/4/9 with `energy_consistent`, and `missing_nutrients` (missing is
  null, never zero).

### Recipe photos

`POST /v1/recipes` (Idempotency-Key) creates a recipe. `POST /v1/recipes/{id}/image` with `{"variant": "thumbnail" | "card" | "detail" | "prep"}`
returns `202` with a job while generating, or `200` with `image_url` straight away when the same content was
generated before (content-hash cache, no second charge). Poll `GET /v1/images/jobs/{job_id}` every 2 to 3
seconds until `status` is `succeeded` (use `image_url`, valid for `url_expires_in` seconds, fetch a fresh one by
polling again) or `failed` (show the placeholder). Images are always `illustrative: true`; never show them as
evidence of what was eaten.

### Everything else

- `GET/PATCH /v1/profile` (send only changed fields, optional `base_revision` for conflict checks), `GET /v1/targets`.
- `GET /v1/coach/memory`, `POST` (a fact the person states), `PATCH /v1/coach/memory/{id}` (edit or `{"confirmed": true}`),
  `DELETE /v1/coach/memory/{id}`, `PATCH /v1/coach/memory` with `{"enabled": false}` to turn memory off.
  Memories the coach inferred have `source: "inferred"` and `confirmed: false` until the person confirms them.
- `GET /v1/reports/weekly?week_start=2026-11-30` deterministic weekly report from synced summaries.
- `POST /v1/data/export` downloads everything as JSON. `DELETE /v1/account?confirm=true` deletes the account
  and all data (204). Server side revocation of the Apple token (Apple's `auth/revoke` endpoint) is not built yet.
- `GET /healthz` for status pages.

## Design notes

- `app/ai/coach.py` runs up to `COACH_MAX_TOOL_ROUNDS` model calls per message. Tool outputs go back to the
  model as `function_call_output` items; the final round sets `tool_choice: none`. Calls use `store: false`.
- Tools (`app/ai/tools.py`) are strict JSON schema functions with Pydantic validation, scoped to the signed-in
  user, audited in `agent_tool_executions` with a consent snapshot. There is no SQL or free-form query tool.
- Untrusted text (user messages, meal notes, stored memory and user-authored records in tool output) is wrapped
  in `<untrusted_data source="...">` blocks; embedded closing tags are neutralised. The system prompt in
  `prompts/coach_system.md` explains the rule and carries a version string stored on every message.
- One retry policy (exponential backoff with jitter on timeouts, 429 and 5xx) wraps every OpenAI call; the SDK's
  own retries are off so attempts are not doubled. Streams retry only before the first chunk.
- Budget checks run before each model call with a worst-case estimate; usage and cost are recorded after each
  call. Account deletion keeps cost rows (without the user) so the global cap stays correct.
- Image jobs run as FastAPI background tasks in the API process. For heavier load, move `run_image_job` to a
  Redis queue worker; the job table already supports that.
