# Nutrition UX v4: research, patterns adopted, final flow

Owner's ask (2026-11-29): better nutrition UI, proper illustrations, a clear step-by-step logging flow, the best of the leading apps, in GO Club's language. This file records what the leading apps do, what FORM adopts and why, and the final flow.

## 1. Findings

| App | What it does well | What to avoid | Source |
|---|---|---|---|
| MacroFactor | Measures logging speed as discrete actions (taps, selections) per common task and designs to the minimum. Its AI "describe" lets you type or speak a meal and matches it to common foods. Photo with no extra input is its fastest path. Skipping meal grouping saves a tap per meal. | Speed claims are its own benchmark. | [Fastest food logger 2025](https://macrofactor.com/fastest-food-logger-2025/), [How to log food](https://help.macrofactorapp.com/en/articles/215-how-to-log-food-in-macrofactor), [MyNetDiary 7-day test](https://www.mynetdiary.com/which-calorie-tracker-app-is-the-fastest.html) |
| Cal AI | Photo first: snap, then adjust the serving right on the results screen. | Users report portions that jump 1 to 1.5 with no explanation of what a portion is, and refine that just reruns the guess; roughly ±20 % accuracy. | [App Store](https://apps.apple.com/us/app/-/id6480417616), [review roundup](https://justuseapp.com/en/app/6480417616/cal-ai-calorie-tracker/reviews), [Macaron review](https://macaron.im/cs/blog/cal-ai-calorie-tracker-review-2026) |
| Lose It! | Voice ("Say It") and photo ("Snap It") logging that maps every food on a plate to frequently logged items; the company reports 3.5x faster logging. | Company-reported numbers. | [Press release](https://www.newswire.com/news/lose-it-finds-ai-powered-logging-boosts-weight-loss-success-and-22557702), [App Store](https://apps.apple.com/us/app/lose-it-calorie-counter/id297368629) |
| MyFitnessPal | Meal Scan, barcode, voice log, Quick Add next to Meal Scan, and history of previous entries. Users confirm foods and portions after a scan. | Upsells and clutter around the log step are a common complaint. | [Meal Scan](https://blog.myfitnesspal.com/meal-scan/), [Quick Add help](https://support.myfitnesspal.com/hc/en-us/articles/39985611667341), [2025 release](https://www.webull.com/news/12377891991156736) |
| HealthifyMe | Indian dishes with Indian serving sizes (katori, chapati), photo recognition trained on Indian food. | Katori size varies between homes (120 to 200 ml); every app struggles with portion estimation. | [App Store (IN)](https://apps.apple.com/IN/app/id943712366), [TechCrunch](https://techcrunch.com/2023/09/21/khosla-backed-healtifyme-introduces-ai-powered-image-recognition-for-indian-food/), [HealthifyMe blog](https://www.healthifyme.com/blog/easy-ways-to-measure-portion-sizes/), [Indian food database guide](https://miracuves.com/blog/indian-food-database-nutrition-app/) |
| Bevel, Foodvisor | AI prepares an entry from a photo or description, but nothing is added until you review and confirm. Foodvisor lets you correct a misidentified food before logging. | Photos miss oil, toppings and sauces. | [Bevel help](https://help.bevel.health/en/articles/11247745), [TechCrunch on Foodvisor](https://techcrunch.com/2019/10/14/foodvisor-automatically-tracks-what-you-eat-using-deep-learning/), [Foodvisor review](https://macaron.im/playbook/foodvisor-review) |
| Yazio, Lifesum | A clean at-a-glance daily summary (calories, macros, water). Lifesum's widgets open straight into a meal. | A critique of Lifesum: a big coloured header with no purpose pushes the numbers down; upsell screens after each add. | [Yazio showcase](https://screensdesign.com/showcase/yazio-calorie-counter-diet), [Lifesum critique](https://blog.prototypr.io/app-review-how-lifesum-could-be-a-better-app-8da2d1c54242), [Lifesum widgets](https://shortyawards.com/13th/lifesum-draft) |

Not found in this pass: an authoritative source on Noom's colour system, and independent tap counts for any AI describe flow. macrofactor.com could not be fetched from this session (network allow-list); its claims above come from search snippets.

## 2. Patterns FORM adopts, and why

1. **One entry, several ways in.** One field you type into ("2 roti", "dal") with Scan a photo and Add by hand as big illustrated tiles beside it, then Favourites and Recent under it. Every leading app converges on this; MacroFactor shows that fewer decisions per log is what keeps people logging.
2. **Repeat in one tap.** Every favourite and recent row has a round plus that logs the same amount again into the chosen meal (MacroFactor, MyFitnessPal history). A typed leading number ("2 roti") pre-fills the portion.
3. **Portions as pictures, in household units.** Four big illustrated choices (Small, Regular, Large, Double) drawn at the helping's size, over katori, cup, roti, piece, glass and grams chips, with an exact stepper for anyone who weighs. This answers Cal AI's "what is 1.5 of a portion" complaint and HealthifyMe's katori problem: the unit and the grams are always visible ("About 150 g cooked").
4. **Review before saving.** Nothing is logged until "Look right?" is confirmed (Bevel, Foodvisor, MyFitnessPal): energy, protein, carbs and fat, the effect on today against the target range, the meal, favourite, and where the numbers came from (USDA FoodData Central id, "not yet verified"). Photo scans keep their own editable review with ranges and the oil question, because photos can't see oil.
5. **The plan is one tap.** If the meal slot has a planned meal, "Ate it" logs it and "Other amount" sizes it in plates.
6. **A calm success moment.** A full-sheet "Lunch logged" with the illustration, today's total, a success haptic, Done and Undo. No upsell, no ad, no extra screen (Lifesum's complaint).
7. **Numbers first on the daily view.** GO Club's page anatomy: capsule bars with the daily target as a dashed line, two chips (daily kcal range, protein), then the white sheet with the hero number, "Food · Today", Log meal, three macro stats with what is left, at most three pastel insight cards and today's meals with dish art. The kitchen (recipes, plan, groceries, pantry, prep, eating out) sits in one grouped list below. Nothing else.
8. **Honesty kept.** Planned is never eaten; estimates carry "Estimate"; scans store a range midpoint flagged as an estimate; carbs and fat show a dash until a food with full nutrients is logged (scans and quick adds carry energy and protein only).
9. **Indian food first-class.** Dish art and keyword matching cover sambar, upma, poha, paratha, biryani, paneer, chole, rajma, khichdi, pongal, vada, chapati with curry, plus Telugu names already in the catalog (pesarattu, pappu, perugu, kura). The search hint suggests the Telugu or Hindi name.

Deliberately not adopted now: AI text describe and voice (needs a text-to-items endpoint from the AI agent; the field is ready for it), barcode scanning (needs a product database FORM does not have; inventing values would break the honest-data rule), multi-item text parsing.

## 3. The FORM flow (GO Club language)

Daily view, Today pager, Food page:
1. Canvas (theme colour) with the period pill (Day, Week, Month) and tracker switcher. Tall capsule bars of kcal per day (Week and Month show kcal a day), today highlighted, daily target as a dashed line, missing days as "no data", never zero.
2. Hero chips: daily kcal range, protein eaten of range.
3. White sheet rising: huge kcal eaten, "Food · Today", Estimate tag when it is, the "+ Log meal" pill.
4. Protein, carbs, fat with "40 g left", "in range" or "above range".
5. Up to three pastel insight cards (pistachio good, peach have a look, sky info), each a short data sentence and an optional action.
6. Today's meals with dish illustrations, slot and kcal, Planned or Estimate tags; tap a planned meal to log it. With nothing logged, the empty-plate illustration and one line.
7. Kitchen list: Add today's plan (when there is one), Scan a meal, Recipes, Weekly plan, Groceries, Pantry, Meal prep, Restaurant estimate. Each opens as a sheet.
8. Pull up for a food fun fact.

Logging sheet (white, 40pt corners), three steps shown as step capsules:
1. **What did you eat?** Meal chips (Breakfast, Lunch, Snack, Dinner, preset by the time of day). The planned meal for the slot as a lemon card with "Ate it" and "Other amount". The type-to-search field. Tiles: Scan a photo, Add by hand. Favourites and Recent with a one-tap plus. While typing: Yours, Recipes, Foods. No match: the search-bowl illustration, one line and the two tiles.
2. **How much?** Dish art and name, unit chips, four big illustrated helpings with kcal, exact stepper with the grams line. "Next, 420 kcal".
3. **Look right?** Dish art, portion, big kcal with Estimate tag, protein/carbs/fat, today's bar against the target (range bracket, "above your range" in the attention colour, never shaming), meal and favourite rows, the source line. "Log lunch".
4. **Logged.** Meal-logged illustration, "Lunch logged", kcal, today's total, success haptic and VoiceOver announcement, Done, Undo.

Taps to log: a recent or favourite again = 2 (open sheet, plus); the plan = 2 (open, Ate it); a searched food = type + 4 (result, helping, Next, Log); a photo = open, Scan, Take a photo, shutter, Save estimate.

Scan (inside the sheet or on its own): scan-plate illustration, "Snap your plate", one honest line, Take a photo and Choose from library at the bottom; working state with the photo and status; the editable review (grams per food, oil and sauce questions, ranges); then the same success screen when it came from the log sheet.

Keyboard (brief §3.3): every step scrolls with interactive keyboard dismissal and tap-to-dismiss; the search field submits as Search; Add by hand chains name → energy → protein with previous/next and Done in the keyboard bar; bottom actions sit in the safe-area bar so the keyboard never covers them.
