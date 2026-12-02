# FORM test report, 2 December 2026

Build: `revamp/v4` working tree (Debug on simulator, Release on Sandeep's iPhone 17 Pro Max).
Simulators: FORM Agent 1 and 2 (iPhone 17 Pro, iOS 26.3). Screenshots: `screens/` (numbered `NNN-name.png`, index in `screens/index.tsv`).

## 1. KPIs at a glance

| KPI | Result |
|---|---|
| UI tests run | 52 |
| UI tests passed | **33 (63%)** |
| UI tests failed | **19** (2 more were flaky: passed on rerun) |
| Unit tests (FormCore) | **581 / 581 pass** |
| Screens reviewed | 243 |
| UI/UX issues found | **112**: 21 Major, 65 Minor, 26 Nit |
| Functional bugs fixed today | 14 (section 4) |
| Live AI accuracy tests | Not run yet (key stored, section 8) |

## 2. Latency and performance

| Metric | Measured | Target | Status |
|---|---|---|---|
| Cold launch, new user: dark screen before anything moves | **1.60 s** | < 0.8 s | Fail |
| Cold launch, new user: tap to first usable screen | **2.6 s** | < 1.5 s | Fail |
| Cold launch with sample data: dark screen | **3.43 s** | < 0.8 s | Fail |
| Cold launch with sample data: tap to usable | **3.9 s** | < 1.5 s | Fail |
| Launch flash (black to theme blue in one frame) | brightness 38 to 68 in 33 ms | smooth fade | Fail |
| Main thread freeze at launch / app resume (phone, Debug) | 945 ms | < 250 ms | Fail |
| Splash animation hitches after fix (phone) | 4 single-frame drops | 0 | Improved |
| Home page idle CPU (weather + floating plane) | 15–20% forever, now **0%** after 12 s | 0% | Fixed |
| Phone thermal state during tests | Nominal | Nominal | Pass |
| UI test average duration | 73 s (max 349 s) | | |
| Accessibility audit | Timed out once, passed on rerun | stable | Flaky |

Simulator Debug builds are slower than Release, so launch times on the phone's Release build will be lower. They still need fixing: the dark hold and the flash are design issues, not speed.

## 3. Launch and splash issues

1. **Long dark hold (1.6 s).** The launch screen is near black, and the splash then holds still while the first screen builds. *Fix:* make the launch colour the default theme canvas, and build less on first frame.
2. **Black-to-blue flash.** The launch colour is near black, and the splash jumps to the theme blue in one frame. *Fix:* match the launch colour to the canvas, or fade over 300 ms.
3. **Status bar blinks.** The clock and icons vanish for about 1.5 s during the hold, then return.
4. **Ghosting at the end.** The FORM mark and stickers fade out over the next screen, so both show at once for about 0.2 s. *Fix:* fade the splash content first, then the background.
5. **Data pops in late.** Today shows "–", "0%" and empty bars, then fills in about 0.5 s later, shifting the layout. *Fix:* placeholders with the final size, or load before the reveal.

## 4. Functional bugs found and fixed today (on the phone)

| # | Bug | Fix |
|---|---|---|
| 1 | Coach recipe card never appeared (text only) | Card required for recipe requests; output cap raised; low reasoning effort |
| 2 | Coach answered with Apple's on-device model ("see a doctor…" junk) | OpenAI whenever it can be used; on-device only offline or without a key |
| 3 | Create with AI ignored "chicken" (gave fish, egg, tuna) | Request comes first; preferences only fill gaps |
| 4 | Cuisine mislabelled ("Mediterranean-inspired" Indian dish) | Prompt rule: cuisine names the dish |
| 5 | Meal describe dropped items and misread "boiled leg" | Standard model, medium effort, dictation rule, never drop items |
| 6 | "4 rotis" shown as 3.5 × 40 g, rice "0.5 × 206 g" | The person's count and weight win |
| 7 | Old wrong answers served from cache | Cache keyed by prompt version |
| 8 | Photo scan: missed foods, wrong names, errors | Standard model, high-detail image, 6,000-token cap, no silent on-device guess |
| 9 | Home page heats the phone (endless animations) | Weather and plane rest after about 10 s |
| 10 | Splash stutter at launch | Waits for the main thread to settle |
| 11 | Page switch flash and weird motion | Plain slide, card moves with the page |
| 12 | Coach bottom row: message bar clipped, too much padding, hides on hold | Fixed; hides by scroll direction, edge bounce ignored |
| 13 | Coach row sat between message bar and keyboard | Hidden while typing |
| 14 | Muddy icon colours (Energy / Protein) | Same solid accent circle |

## 5. Major UI/UX issues (21)

| Screens | Issue | Suggested fix |
|---|---|---|
| #003, 019, 020, 029, 057, 066, 069, 073, 077, 080, 081–084, 089–091, 126, 131, 139–147, 161–172, 200–219 | Scrolled content runs under the status bar with no blur, so the clock sits on numbers and titles | One shared top scroll-edge material for all scrolling screens |
| #152, 160 | You/Settings title collides with the clock ("Sett2:01ngs") | Same as above |
| #153, 154 | Food and Water sheets: day strip and "Completed" sit under the clock and battery | Respect the top safe area in sheets |
| #008 | History: the "Goal met" card overlaps the title and back button | Material nav bar |
| #058, 059, 010, 006 | Weight units mixed: lb on Overview, kg on History ("147.9 kg" vs "325 lb") | Use the person's unit everywhere |
| #010 | History weight "Down 44 kg": wrong calculation | Fix the delta |
| #154 | Water: "3 days streak" vs "6 of 7 days" vs "140% of goal" disagree | One source for all three |
| #042, 065, 028 vs 020, 018 | Plan disagrees: Recipes says Fish curry, Today says Pesarattu and palak dal | One plan source |
| #043, 052, 062, 004 | Sample data shows today's steps as "–" and "0%" | Seed today's sample steps |
| #134, 138, 148–151 | Streaks "Today" meter looks full at 0 steps | Dim the unfilled bars |
| #134–137, 149 | Streaks footnote and last calendar row hidden under the tab bar | Bottom inset |
| #081, 082, 089, 090, 126, 139–146 | "Last weigh-in in 5 hours" reads as future | "5 hours ago" |
| #081–130 | Overview layouts L0–L5 look identical | Check the setting is applied |
| #167–172, 083, 084, 093, 131, 147 | "0-day streak" next to five ticked days; style switch shows no change | Explain the reset; check the style setting |
| #223–225, 201–202 | Alarm rings at 2:16, outside its 3:03–3:33 window | Ring inside the window, consistent sample data |
| #223, 224, 200–202 | Ringing alarm Live Activity has no Stop or Snooze | Add buttons |
| #173–183 | Glute bridge demo: figure face-down while the text says on your back; glutes not highlighted | Re-pose and highlight |
| #173–199 | Exercise sheets: chart shows through above the sheet; stacked sheet title peeks out | Dim the presenter, no stacked sheets |

## 6. Minor and Nit (91), grouped

- **Floating "Sample data" pill** covers content on almost every screen (#002, 008, 019, 021, 043, 057, 082, 133, 153, 161–172), sometimes twice (#154). Dock it in the header.
- **No bottom inset** under the floating tab bar or Create with AI button (#002, 009–013, 024, 074, 133, 161–166), and onboarding content under Continue (#031, 035, 036).
- **Data and copy:**
  - carbs and fat show "– g" next to 1,610 kcal (#021, 046, 153)
  - "$77 of $50 budget" (#020, 027, 029, 069)
  - meal prep "167 min" (#025, 153)
  - "1 days" and "1 sets" (#006, 058)
  - raw USDA IDs shown to the person (#015)
  - Sleep 6h 24m vs 6h 25m (#044)
  - Food target 2,300 vs 2,200–2,400 (#062)
- **Charts:**
  - uneven y-axis ticks (1.2k, 3.8k, 8.8k) (#043, 155)
  - Food axis up to 4.0k (#021)
  - History bars all look full (#009, 012)
  - weight x-axis "…" (#081)
- **Contrast:**
  - orange flame on orange (#134)
  - Recipes search field (#133)
  - exercise tags (#180–199)
  - Live Activity paused time and Stop button (#209–217)
- **Live Activities:**
  - spinning glyph reads as loading (#200, 204, 212, 216)
  - unlabelled countdowns (#204–207)
  - Island too wide (#231)
  - theme colours differ from the app (#220–243)
  - rest timer not taken from the exercise (#238–240)
- **Exercise demos:**
  - several share the same animation (#173–179)
  - wrong muscle icons (#180–199)
  - wall exercises face away from the wall (#174, 188)
  - raw slugs as labels (#179)
- **Dark mode:** pastel cards glare on the dark sheet (#043–056).
- **Tests captured the wrong screen** (labels shifted by one): #039–041, 043–047, 048–050, 063. Fix the tests so You and dark Settings get real screenshots.

## 7. UI test failures (19)

| Group | Tests | Likely cause | User impact |
|---|---|---|---|
| Today page markers | TodayJourney ×2, Water ×2, Training ×3, LogMeal ×3, Tour 01/05/06/12 | Tests can't find `steps.page`, `nutrition.page`, `overview.progressPager`. By hand, `-tab food` opens Food correctly | Probably none (marker or test). Needs a baseline run to confirm |
| Coach | CoachFlow 01/03, CoachScreens 01/03 | Coach redesign (bar moved to the bottom, two Cancel buttons); no-key screen not shown on a simulator with an old key; stub reply path | Check: the no-key screen must still appear |
| Recipes | NutritionScreens 02 | Recipe card tap target not found | Check |
| Coach bottom row (new test) | CoachBarScroll | Row hides correctly; return-after-lift still fails in the simulator | Under fix |

## 8. Not done yet

- **Live AI accuracy** (coach recipe card, meal describe, photo scan) with the `openai-test` key. Revoke the key afterwards.
- Remaining phones: SaiKumar's and Shashank's iPhones were never available.
- Fixes for sections 3, 5 and 6 (only the bugs in section 4 are fixed).
