# Architecture & research decisions

Researched 2026-11-29. Each decision lists the evidence and what would change it.

## 1. Native SwiftUI, built in the cloud (no Mac)
- **Decision:** native SwiftUI, iOS 18.0 minimum, Liquid Glass gated with `#available(iOS 26, *)`.
- **Why:** the brief needs HealthKit, WidgetKit, Live Activities, App Intents, Swift Charts, all Swift-first. Expo/React Native would still need native modules for these and still needs Apple signing.
- **Build:** GitHub Actions `xcode-27` runner (Apple M1, macOS 27, Xcode 27.0–27.2; iOS 27.2 simulators). Fallbacks `macos-26` (Xcode 26.6) and `macos-15` selectable on manual runs.
- **Cost:** public repos run free; private repos use the plan's monthly allowance (Free $12 ≈ 190 macOS minutes at $0.062/min ≈ 10–15 runs). This repo is private because the development fixture is the owner's real health profile.
- **Phone install:** TestFlight via App Store Connect API key and cloud-managed signing, `docs/INSTALL_ON_IPHONE.md`.

## 2. Design language (v3, 2026-11-29)
- v1 copied GO Club's look. v2 switched to the brief's near-black/lime palette; the owner found it looked AI-generated (it is one of the most common generated looks). v3 returns to GO Club's colour energy and keeps v2's craft:
  - Blue canvas #3124F6 with white text, white panels with ink text, yellow-green #EEFF3A for progress on the blue and blue for progress inside panels, orange for attention. Every pairing measured; lowest is 4.6:1.
  - A `SurfaceTone` environment value (`.canvas` / `.panel`) lets each component pick the right colours, so the same gauge works on the blue and inside a panel.
  - Kept from v2: native Liquid Glass (system bars, `.glassProminent`, `.safeAreaBar`), Apple text styles with SF Pro Rounded numerals, sentence case, minimal copy, no eyebrows, no em dashes (unslop-ui rules).
  - Not taken from GO Club: name, logo, mascot, stickers, illustrations, copy.

## 3. Engine numbers
- Mifflin–St Jeor (Am J Clin Nutr 1990;51:241), resting energy estimate; × conventional activity factor.
- Calorie range: TDEE − 600…800 kcal (≤ 20 % / 27 % of TDEE), never below 1500 (men/unspecified) or 1200 (women), never faster than 1 % body weight/week. Healthy-BMI users get 300–500. Underweight, pregnancy/breastfeeding, eating-disorder history → no deficit, clinician.
- Protein: 1.45–1.65 g/kg of reference weight (weight at BMI 25 when BMI > 25), rounded to 10 g; provisional until kidney function is confirmed; withheld with kidney disease.
- Fixture check: BMR 2518, TDEE 3022, 2200–2400 kcal, 120–140 g, matches the brief. BMI is **44.8** with exact height (the brief's 44.9 used rounded height).
- BMI bands: WHO; optional Asian action points 23 / 27.5 / 32.5 / 37.5 (WHO Expert Consultation, Lancet 2004; NICE NG246). Waist-to-height 0.5 / 0.6 (NICE NG246).
- Trend: daily means → 7-day moving average (≥ 3 entries) → 28-day least-squares slope (≥ 8 days spanning ≥ 14). One day never moves the plan.
- Two implementations (Swift + Python) must agree on golden fixtures in CI.

## 4. Data & privacy
- Local-first. Profile is a JSON file with `completeUntilFirstUserAuthentication` protection, excluded from backup; logs in SwiftData with `cloudKitDatabase: .none`. App Review 5.1.3(ii) forbids personal health info in iCloud.
- HealthKit read denial is indistinguishable from no data (Apple docs), UI treats both as a neutral empty state.
- Sample data is flagged (`source = demo`, `isDemo`) and removed when leaving demo mode.
- AI: OpenAI key server-side only (phase 3). App Review 5.1.2(i) requires explicit permission before sharing personal data with third-party AI; HealthKit docs restrict disclosure to third parties providing a health/fitness service, the coach will use explicit opt-in and minimised summaries.
- SwiftData vs GRDB: research flagged SwiftData migration bugs reported on iOS 26.1. Kept SwiftData (brief's choice) behind small model types; revisit with GRDB if migrations misbehave on device.

## 5. Food data (phase 4)
- USDA FoodData Central (CC0) is the base. IFCT 2017 and INDB have no clear commercial licence → use only with written permission. Open Food Facts is ODbL (share-alike), keep in a separate table.
- OpenAI models current in SDK 3.60 (2026-11-26): `gpt-6.2-sol` (coach), `gpt-6.2-astra` (reasoning), `gpt-6-luna` (cheap), `gpt-image-2.6-*`, `gpt-transcribe`. `gpt-5`, `o3` shut down 2026-12-11. Prices must be re-checked on the live pricing page before launch. Re-verified 2026-11-29 against openai-python 3.60.0; Lite = gpt-6-luna (OPENAI_CHEAP_MODEL). Structured coach replies and model costs: docs/revamp/AI_COACH.md.
