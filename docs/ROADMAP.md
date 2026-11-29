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

## v4 revamp (branch `revamp/v4`, 2026-11-29)
Brief: `docs/revamp/V4_BRIEF.md`; design-system API: `docs/revamp/DS_API.md`; coach: `docs/revamp/AI_COACH.md`; nutrition UX: `docs/revamp/NUTRITION_UX.md`.
Built by nine area agents and integrated: themes and icons, Space Grotesk, 3 tabs, Today pager (Steps, Water, Food, Exercise, Sleep), You, new onboarding, food and scene illustrations, coach cards, tracker widgets and Live Activities.

## Status
Verified in the authoring environment (Linux, Swift 6.2.1), 2026-11-29:
- FormCore engine: 403 Swift Testing tests in 51 suites pass.
- `swiftc -parse` passes for all 192 Swift files in the app, widget extension, watch app and UI tests.
- Backend: 92 tests pass; `contracts/openapi.json` is current; the Python engine reference golden files are current.
- `scripts/check_asset_names.py`: every Food/, Logging/, Scenes/, IconPreview/ and app-icon name used in code exists in the asset catalog.
Not yet verified: anything that needs Apple's SDK. SwiftUI views, SwiftData, HealthKit, WidgetKit, ActivityKit, App Intents and the UI tests only compile and run on the macOS runner, and the v4 code has never been compiled there.

## Known limitations
- The v4 iOS app, widget extension, watch app and UI tests have never been compiled. Expect a round of compile fixes on the first CI run; the UI tests were rewritten for the new tabs and pages without being run.
- Step goal is a constant (6,000, `DailyInsights.defaultStepGoal`); Profile has no step-goal field. The coach can only set the water goal.
- Walk Live Activity: ending it from the Lock Screen stops the in-app walk on the next pedometer update; with Live Activities off the walk keeps counting until you tap End walk.
- Exercise widgets show a daily goal of 150/7 ≈ 21 minutes (the plan is weekly). Exercise and sleep widget values update when their pages load.
- Water is in ml only (no oz). The water history chart was removed from the Water page (History still has it).
- Food: carbs and fat are known only for catalog, recipe and demo entries; scans and add-by-hand carry energy and protein. No multi-item text parsing, voice or barcode. Meals are saved to Apple Health as energy and protein when sharing is allowed.
- Sleep: each Log sleep save writes a new Health sample (editing a night twice leaves two there); FORM-written workouts and nights are not recovered from Health after a reinstall.
- Onboarding no longer asks for cuisines, budget or sleep times (Profile defaults: bedtime 2:00, wake 9:00, budget 50).
- Launch screen is always Cobalt (asset colours cannot follow the runtime theme). Berry, Ember and Jade icons use a plum or white bar instead of the theme accent; owner review wanted.
- Icon Composer `.icon` bundles not made (need macOS); layered SVGs are in `design/brand/icons/`.
- Backend: run `alembic upgrade head` on deploy (migration 0002). Model prices in `budget.py` are placeholders until checked on the live pricing page. `mock_openai.py` emits text only, no cards.
- Account deletion does not yet revoke the Sign in with Apple token server-side. App Review may ask for it.
- PRIVACY.md needs legal review before publishing, especially whether HealthKit-derived summaries may go to OpenAI.
