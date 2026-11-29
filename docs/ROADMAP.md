# Roadmap & known limitations

## Phases (from the master brief)
1. **Repo, design system, engine, onboarding, Today, Journey** — this slice.
2. HealthKit depth (sleep, HR/HRV, anchored sync, background delivery), nutrition logging (text, portions, raw/cooked), body measurements, offline sync queue.
3. FastAPI backend: auth, OpenAI Responses proxy with structured outputs, tool calls, expiring proposals, spending caps; coach chat.
4. Food scan (vision with review), USDA-verified recipes for the Andhra/Telugu rotation, groceries on $50/week, Sunday/Wednesday prep mode, recipe images (illustrative label).
5. Workout execution (sets, rest timer, RPE, pain, Live Activity), progression, recovery.
6. Notifications, widgets (small/medium/lock screen), Live Activities, App Intents.
7. Privacy/security hardening, accessibility pass, performance (Instruments/MetricKit on device).
8. TestFlight → App Store readiness.

## Known limitations of this slice (honest list)
- Nothing was compiled in the authoring environment (Linux, no Swift toolchain reachable). The first real compile happens on GitHub's macOS runner; expect a fix-up round.
- HealthKit reads are implemented but not verified on a physical device; the simulator has no step data.
- Nutrition tab shows targets only; recipes wait for USDA-verified data. Coach tab is an honest offline state until the backend exists. Training shows week one with done-ticks, not set-by-set execution.
- The quick "add" on Today logs a 200 kcal estimated snack — a placeholder for the real logging flow (phase 2), clearly labelled as an estimate.
- Profile edits cover activity, clearance and kidney status; full re-onboarding edits are phase 2. Plan revisions/undo history are not yet versioned.
- Weight chart y-axis is fitted to data ± 2 kg (honest for weight), not zero-based, by design.
