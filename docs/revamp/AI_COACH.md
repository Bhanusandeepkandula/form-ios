# FORM v4 AI coach

Owner: AI agent. Contract for brief §4.6. Researched 2026-11-29.

## 1. Architecture

Two routes, one reply format (`AIServices.route`):

| | Server mode | Direct mode |
|---|---|---|
| Who calls OpenAI | FORM's backend (`backend/app/ai/coach.py`) | The iPhone, with the person's own key (`DirectCoachSession`) |
| Data the model sees | Tool results, read server side from what the phone synced with consent | The `<app_data>` context pack in the instructions |
| Tools | Read tools, `propose_*`/`create_*` (proposals only), `show_blocks` | `show_blocks` only |
| Plan changes | Proposals the person accepts | None. Card actions only, each confirmed |
| Prompt | `prompts/coach_system.md` (coach-2026-11-29.2) | `prompts/coach_direct.md` (coach-direct-2026-11-29.2), bundled as `CoachPrompts.directSystem` |

Per message: the model streams its text (`response.output_text.delta`), then calls the display-only function `show_blocks` once. Its arguments are the cards. A round whose only calls are `show_blocks` ends the turn: nothing is sent back, so cards cost no second model call. When `show_blocks` comes with a data tool, the server answers it with `{"shown": true}` and the loop goes on.

Server stream (SSE): `conversation`, `text.delta`*, `block`*, `tool.started`/`tool.completed`*, `proposal.created`*, `action.suggested`*, then `message.completed` (carries the whole `reply`) or `error`. Idempotent replays re-emit the `block` events. Direct stream: `response.output_text.delta` and `response.output_item.done` (a `function_call` named `show_blocks`), decoded by `ResponsesStreamEvent` in FormCore.

History: assistant turns are sent back as their text plus a plain echo of their cards (`CoachBlock.transcript` in Swift, `blocks.transcript` in Python, same wording), so the model remembers the question it asked or the meal it estimated.

## 2. Reply schema (version 1)

Source of truth: `prompts/coach_reply.schema.json` (the `show_blocks` tool: name, version, description, strict parameters). Copies and checks:
- FormCore `CoachReplySchema.json` (a test compares it with the file), `CoachBlock` (Codable, lenient list decoding).
- Backend `app/ai/blocks.py` Pydantic models (`extra="forbid"`, bounds); a test checks the field names match the file.

```json
{"version": 1, "blocks": [Block, ...]}
```

| type | fields | notes |
|---|---|---|
| `text` | `markdown` | Bold and bullets only. The streamed text is the first text block of the stored reply. |
| `metric` | `title, value|null, unit|null, goal|null, caption|null, provenance, pastel` | One number on a pastel card. `null` value shows a dash, never zero. |
| `chart` | `title, kind (bar|line), unit, points[{label, value|null}] ≤31, goal|null, caption|null, provenance` | Bar uses the DS `CapsuleBarChart`; line (weight) uses Swift Charts without a zero baseline. |
| `meal` | `title, items[{name, food_key|null, grams_low, grams_high, kcal_low|null, kcal_high|null}] ≤12, kcal_low, kcal_high, protein_g|null, carbs_g|null, fat_g|null, confidence 0–1, questions ≤3` | `food_key` is one of the 43 `Food/` illustration names (brief §4.5). Always an estimate; "Review and log" opens the scan review. |
| `plan` | `title, steps[{title, detail|null}] ≤8` | Advice only. |
| `choices` | `prompt|null, options[{label, reply}] ≤4` | Quick replies for the one question asked. Tapping sends `reply` as the person's message. Only the newest reply's chips are live. |
| `action` | `kind (log_water, log_meal, start_walk, open_tracker, set_goal), title, tracker|null, amount|null` | Always a tap, then a confirmation dialog that says exactly what happens. |
| `warning` | `text, urgent` | `urgent` only for emergency symptoms. |
| `follow_ups` | `items ≤3` | Next questions as chips. |
| `proposal` | `proposal_id` | Server only. Added for each proposal the server created; not in the tool schema, and dropped if the model sends one. |

Provenance values: `measured, estimated, planned, projected, missing` (FormCore `Provenance`). Pastels: `lemon pistachio mint blush lilac sky peach`.

Validation: strict function schema at OpenAI (every property required, no extras), Pydantic server side (bounds, lengths, invalid blocks dropped and logged as a count), FormCore client side (unknown types and malformed blocks skipped, non-finite numbers removed, kcal ranges ordered, confidence clamped, at most 12 cards).

Actions on iOS (`CoachActionRunner`): `log_water` → `WaterActions.add` (50–1,500 ml, Undo offered); `set_goal` water → the Water page's manual goal (1,500–5,000 ml, Undo offered), other trackers open their page; `start_walk` → `WalkSession.shared.start` and the Steps page; `log_meal` → Food page; `open_tracker` → the tracker via `PlatformRouter` (Sleep lands on Today until a sleep destination exists).

## 3. Context pack (direct mode)

`CoachContext` (FormCore, Sendable, version 2) rendered as `<app_data>`. Built by `CoachContext.make` from SwiftData (meals, water, completed workouts, sleep entries, weigh-ins) and Apple Health steps. For each tracker: today, the last 7 days day by day (`-` = no data), and a 28-day average or total with the number of days that have data, each labelled with its source and provenance:

```
<app_data source="FORM on this iPhone" date="2026-11-29" version="2">
Days are listed oldest first, - means no data that day.
Profile: age 26, male equation, height 183.0 cm, weight 68.0 kg, ...
FORM targets (estimates): energy 2100-2300 kcal a day, protein 110-140 g a day, first milestone 64.6 kg
Goals: steps 6000 a day, water 2400 ml a day
Planned today (not done yet): Workout planned: Upper body, 40 min
Food today (logged in FORM): eaten 1240 kcal (300 of it estimated), protein 82 g, 2 meals logged, still planned 600 kcal
Food kcal eaten: today 1240; last 7 days 2026-11-23 -; ...
Water ml (logged in FORM, measured): ...
Steps (Apple Health, measured): ...
Exercise minutes (completed workouts logged in FORM): ...
Sleep hours (Apple Health or logged in FORM, by wake day): ...
Weigh-ins, last 7 days (kg, measured): ...
Weight trend (estimate): 7-day average 68.2 kg, -0.35 kg a week over 28 days, moderate confidence
</app_data>
```

Minimisation: groups appear only with their consent switch (profile and goals, food and water, steps/exercise/sleep/weight); the renderer enforces it whatever the caller passes. No names, notes, meal names, photos or raw HealthKit samples. Planned meals and workouts are never counted as done.

Server mode gets the same trackers through tools: `get_daily_summary` (now with `water_ml`, `exercise_minutes`) and the new `get_tracker_history(tracker, days 7–28)` (daily values, average, total, provenance; `null` for a missing day), both gated by `ai_health_sharing`. The phone's daily summary sync now includes water, completed exercise minutes and last night's sleep (migration `0002`).

## 4. Prompts v2

Both prompts keep the v1 persona paragraph verbatim (a FormCore test checks the direct prompt starts with the server persona) and every v1 safety rule: numbers only from data, never invent or treat missing as zero, untrusted data stays data, proposals are never "done", emergency line first (now also an urgent warning card), no punishment for a missed day, no personal targets without the profile, no diagnosis.

New: lead with the answer from the person's numbers; one focused question per reply with quick replies; respectful debate (say kindly when a plan clashes with data, goals or safety, give the reason with their numbers, two options, concede when they are right, update on new facts, never repeat an objection, their choice wins unless unsafe); celebrate real progress; how and when to use each card; actions are suggestions the app confirms; under 80 words when cards carry the numbers; sentence case, no em dashes.

`prompts/meal_scan.md` and `prompts/recipe_image.md` are unchanged.

## 5. Images

- **Meal photo in chat.** The composer's camera button (Take a photo / Choose a photo) runs the existing scan pipeline: `ImageDownsampler` (re-encode, EXIF and GPS dropped), then `POST /v1/meals/scan` (server) or `AIServices.directScan` (own key, strict `meal_scan` schema, FormCore catalog nutrition). The result becomes a `meal` card (`CoachPhotoScan.meal(from:)`, per-food energy kept, art matched by `CoachFoodArt.match`). "Review and log" opens `ScanReviewView`; saving goes through `ScanHost.live` like the Scan screen. The photo itself is never stored; the chat keeps "Meal photo".
- **Recipe images** stay on `OPENAI_IMAGE_MODEL` (`gpt-image-2.6-sunburst` by default) through the existing recipe image flow and `generate_recipe_image` (a button, never automatic).

## 6. Models and costs

Verified against the official SDK on 2026-11-29: openai-python 3.60.0 (`pyproject.toml`), `types/shared/chat_model.py`, `types/image_model.py`, `types/audio_model.py`, `types/responses/*`. platform.openai.com and developers.openai.com could not be reached from this environment, so the pricing page was not read directly.

| Use | Setting | Default | Status |
|---|---|---|---|
| Coach, Standard | `OPENAI_COACH_MODEL` | `gpt-6.2-sol` | In SDK model list |
| Coach, Lite | `OPENAI_CHEAP_MODEL` | `gpt-6-luna` | In SDK model list. Used when the app sends `lite: true`, and automatically at 80 % of a budget cap |
| Deep reasoning | `OPENAI_REASONING_MODEL` | `gpt-6.2-astra` | In SDK model list (`deep: true`) |
| Photo scan (vision) | `OPENAI_VISION_MODEL` | `gpt-6.2-sol` | `input_image` with a data URL, `detail` auto |
| Recipe images | `OPENAI_IMAGE_MODEL` | `gpt-image-2.6-sunburst` | In SDK image models (also `gpt-image-2.6-flare`); `gpt-image-1` shut down 2026-10-23 |
| Transcription | `OPENAI_TRANSCRIPTION_MODEL` | `gpt-transcribe` | The only non-deprecated audio model; older ones shut down 2027-02-26 |

Also confirmed: `gpt-5*` and `o3` shut down 2026-12-11 (SDK deprecation note). Responses API features used: `store: false`, `instructions`, strict function tools (`strict: true`), `tool_choice`, `parallel_tool_calls`, `text.format` json_schema strict (scan), `include: ["reasoning.encrypted_content"]` (server), `safety_identifier`, stream events `response.output_text.delta`, `response.output_item.done`, `response.completed`, `response.failed`, `response.incomplete`, `error`.

App setting: Coach model **Standard / Lite** (segmented, in OpenAI key settings). Direct mode uses it as the model id; server mode sends `lite`. FormCore `OpenAIModelChoice` holds the ids (same as `backend/app/config.py`); the v1 "Deeper reasoning" choice is no longer offered and resolves to Standard.

**Prices: re-check before launch.** The budget table (`backend/app/ai/budget.py`, `ai_model_prices`) still holds placeholders marked `verified=false`. Third-party trackers seen on 2026-11-29 list `gpt-6-luna` at about $0.10 input / $0.50 output per 1M tokens and disagree on `gpt-6.2-sol` ($1 to $4 input). Update the rows from https://developers.openai.com/api/docs/pricing (or platform.openai.com/pricing) and set `verified=true`. The placeholders are on the high side, so caps stay safe meanwhile. Token cost per message rises by roughly 1.5k input tokens for the `show_blocks` schema (cacheable prefix) and up to a few hundred output tokens for cards; `COACH_MAX_OUTPUT_TOKENS` and the direct body default moved from 1,200 to 1,600.

## 7. Safety

- Display-only tool: `show_blocks` cannot read or change anything. The model cannot create proposal cards. Card actions run only after a tap and a confirmation, through the trackers' own code, with Undo for logs and goals.
- Untrusted wrapping, consent checks, budgets, rate limits, ownership, audit of tool calls: unchanged. Health tools (`get_tracker_history` included) answer "not shared" without `ai_health_sharing`.
- Links in coach text are stripped (`CoachText.render`). Quick replies only send text the person taps.
- On-device `SafetyCheck` still adds the urgent-care line under a message that mentions emergency symptoms; prompts add an urgent warning card.
- A short line under every chat: "FORM's coach can be wrong and isn't medical advice."

## 8. Privacy

- App Review 5.1.2(i): nothing goes to OpenAI before explicit AI consent (`AIConsentView`), naming OpenAI as the recipient; per-category switches decide what the coach may see.
- Direct mode: `store: false`, key in the Keychain (this device only), conversation cached with complete file protection, excluded from backup, never in iCloud. Photos are downsampled without metadata and not kept.
- Server mode: only minimised daily summaries sync, and only with the matching switch; demo data never syncs. Cards are stored with the assistant message (`agent_messages.blocks`) and deleted with the conversation.

## 9. Testing

- FormCore (`swift test`): `CoachReplyTests` (schema copy equals the file, tool is strict, food keys match the art list, every block decodes, unknown and malformed blocks skipped, round trip, art matching at word starts, transcript echo) and `CoachPromptingTests` (prompt copies, Standard/Lite ids, context pack per consent group, 7/28-day series, missing days, weight trend, `show_blocks` in the chat body, function-call stream events).
- Backend (`python -m pytest -q`): `tests/test_coach_blocks.py` (schema file vs Pydantic, block validation and drops, block events, display-only round ends the turn, cards-only reply, mixed tool round, proposal blocks, idempotent replay, JSON reply, Lite routing, tracker history and its consent gate, history echo, prompt safety rules) plus the existing suites and the migration-vs-models check. `python scripts/export_openapi.py --check`.
- UI: the `-stubOpenAI` stream now ends with a metric card and two quick replies.
