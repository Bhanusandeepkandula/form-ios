# Roadmap & known limitations

## Phases (from the master brief)
1. **Repo, design system, engine, onboarding, Today, Journey**, this slice.
2. HealthKit depth (sleep, HR/HRV, anchored sync, background delivery), nutrition logging (text, portions, raw/cooked), body measurements, offline sync queue.
3. FastAPI backend: auth, OpenAI Responses proxy with structured outputs, tool calls, expiring proposals, spending caps; coach chat.
4. Food scan (vision with review), USDA-verified recipes for the Andhra/Telugu rotation, groceries on $50/week, Sunday/Wednesday prep mode, recipe images (illustrative label).
5. Workout execution (sets, rest timer, RPE, pain, Live Activity), progression, recovery.
6. Notifications, widgets (small/medium/lock screen), Live Activities, App Intents.
7. Privacy/security hardening, accessibility pass, performance (Instruments/MetricKit on device).
8. TestFlight → App Store readiness.

## Status
All eight phases have code. What is verified so far: the FormCore engine (nutrition, training, recovery, reminders, review; tests pass on Linux Swift 6.x) and the backend (79 tests on SQLite and Postgres, Docker stack starts). Everything in the iOS app target is unverified until the first macOS CI run.

## Known limitations
- iOS app, widget extension and UI tests have never been compiled. Expect a round of compile fixes on the first CI run.
- No real OpenAI call yet (no key here). Model prices in the backend are placeholders until checked on the pricing page.
- Food values: catalog values are transcribed from USDA SR Legacy and marked unverified; `backend/scripts/fdc_sync.py` refreshes them with a free api.data.gov key. Grocery prices are labelled estimates.
- Account deletion does not yet revoke the Sign in with Apple token server-side (needs the authorization-code exchange). App Review may ask for it.
- Training preferences (gym or home, days, minutes, injuries) live in a Training settings sheet, not onboarding.
- Extra workouts from Apple Health are handled in the engine but not yet read from HealthKit.
- Scanned meals store the kcal midpoint; MealLog needs range fields to keep the estimate range.
- Not built: voice transcription, lab import from documents, a water log, undo for accepted proposals.
- PRIVACY.md needs legal review before publishing, especially whether HealthKit-derived summaries may go to OpenAI.
