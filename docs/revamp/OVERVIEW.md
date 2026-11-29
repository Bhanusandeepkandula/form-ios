# Overview page and weekly plan

Owner: overview agent. Researched and verified 2026-11-29.

## What it is

`OverviewView(onAskCoach:)` (ios/FORM/Overview) is a canvas page: greeting by time of day and name, this week's plan progress (percent done, distance, active energy and steps so far, a tick track, "View plan"), a paged row of pastel insight cards, streaks with a month dot calendar, and short research reads that open with their sources. `OverviewPlanView` shows the plan: progress ring, week goal, each day (targets, a progress bar from real data, today highlighted, past days "Done", "Lighter day" or "No data"), a note about next week, three diet tips and the disclaimer.

Engine (FormCore, pure, tested in `OverviewTests.swift`): `OverviewContext`, `OverviewPlanner` (guardrails), `OverviewWeekProgress`, `OverviewPlanWriter` (AI request, schema, validation, templates), `OverviewInsights` (cards), `OverviewStreak`, `OverviewTips`.

## How the plan is made

1. **Context.** The last 4 full weeks before Monday: daily steps, Apple exercise minutes (FORM workouts fill days Health has none), distance, active energy, sleep, water, protein, weigh-ins, hourly steps for 14 days, plus profile facts and safety flags (age, sex, height, clearance, pregnancy, eating-disorder history, kidney) and FORM's energy and protein ranges from `EnergyPlanner`. Missing days are left out, never zero.
2. **Guardrails decide every number** (`OverviewPlanner.make`):
   - Steps: the person's 4-week daily average (needs 7+ days) plus about 10 %, rounded down to 100, capped at 10,000 (8,000 from age 60). At or above the cap the plan holds the average. Fewer than 7 days: grow what there is, never above a 4,000 starter.
   - Active minutes: the 4-week weekly average plus 10 % (at least +10 min), capped at 300 a week; at 300 or more it holds. No data: 60 min starter.
   - One easier day on the person's quietest weekday (60 % of the average day's steps, no minutes target). Two strength days, two and four days later, only when cleared for exercise; otherwise those are walking and mobility days. Clinician limits: hold the current level, no strength.
   - Sleep 7 to 9 h (7 to 8 h from 65, 8 to 10 h under 18). Water: the Water page's goal, never below EFSA's adequate intake share from drinks (80 % of 2.0 L women, 2.5 L men, +300 ml in pregnancy). Energy and protein: FORM's existing ranges and rules (docs/DECISIONS.md §3); energy is dropped with eating-disorder history, protein with kidney disease.
   - Distance: steps times the person's own metres per step from Apple Health (7+ days), else 0.415 × height, else 0.75 m. Always an estimate.
3. **The AI only writes words.** `OverviewPlanWriter.body` sends the targets, a few 4-week averages and the flags (no names, no raw samples) to the Responses API with a strict JSON schema (`overview_plan`: week_title, goal, 7 days of title and reason, upcoming_note, 3 diet_tips), `store: false`. `parse` checks every field: length, no links, em dashes removed, and **any number not chosen by the guardrails sends that field back to FORM's template text**. Diet tips carry no numbers with eating-disorder history.
4. **When.** Rewritten on a new week (Monday) or when the targets change (profile edit, demo switch), or on demand (toolbar button). The AI is tried at most once an hour unless asked. Cached as JSON in Application Support with complete file protection, excluded from backup.
5. **Without AI** (no key, server mode, no consent for health data, offline, sample data) the plan uses FORM's templates. The disclaimer says which: "Plan written with AI from your Apple Health data. Not medical advice." or "Plan written by FORM from your Apple Health data. Not medical advice."

## Insight cards (shown only with enough data)

| Card | Needs | Says |
|---|---|---|
| Today vs your usual | today's hourly steps and 5+ earlier days in 28 | steps so far against the average by the same hour, line chart |
| Weekly steps capsules | any step data this week | days at the step goal, "View summary" sheet |
| Average steps | 4+ days in each of the last two 7-day windows | average and percent change, bars |
| This year vs last | 30+ days in each year to date | daily average and the difference |
| Water | 3+ logged days in the last 7 | average litres on logged days |
| Sleep | 5+ nights in 14 | average, spread (SD, min), nights in range |
| Protein days | protein target and 3+ logged days in 7 | days at or above the lower target |

Streak: consecutive days at the Steps page goal (6,000), today counts once reached; longest from the loaded history; steps left today; month dots (met, below, no data, today, upcoming), each a different shape.

## Sources (verified 2026-11-29)

| Claim used | Source | Verified |
|---|---|---|
| Mortality risk falls with steps until about 8,000 to 10,000 a day under 60 and 6,000 to 8,000 at 60+; 15 cohorts, 47,471 adults | Paluch AE et al. *Daily steps and all-cause mortality: a meta-analysis of 15 international cohorts.* Lancet Public Health 2022;7(3):e219-e228. https://pubmed.ncbi.nlm.nih.gov/35247352/ (open access: https://pmc.ncbi.nlm.nih.gov/articles/PMC9289978/) | Yes, abstract figures match |
| Adults 150 to 300 min moderate (or 75 to 150 vigorous) a week, plus muscle strengthening on 2+ days | Bull FC et al. *World Health Organization 2020 guidelines on physical activity and sedentary behaviour.* Br J Sports Med 2020;54(24):1451. https://pmc.ncbi.nlm.nih.gov/articles/PMC7719906/ | Yes |
| Adults should sleep 7 or more hours a night regularly | Watson NF et al. *Recommended amount of sleep for a healthy adult: a joint consensus statement of the AASM and SRS.* Sleep and J Clin Sleep Med, 2015. https://pubmed.ncbi.nlm.nih.gov/25979105/ | Yes. **Adjusted:** AASM/SRS gives 7+ h, not "7 to 9"; the 7 to 9 h range (7 to 8 h at 65+, 8 to 10 h for teens) comes from the NSF panel below |
| 7 to 9 h for adults 18 to 64, 7 to 8 h at 65+ | Hirshkowitz M et al. *National Sleep Foundation's sleep time duration recommendations: methodology and results summary.* Sleep Health, 2015. https://pubmed.ncbi.nlm.nih.gov/29073412/ | Yes |
| Adequate total water intake 2.0 L/day women, 2.5 L/day men (drinks plus food water); about +300 ml pregnancy, +700 ml lactation; food supplies about 20 to 30 % | EFSA NDA Panel. *Scientific Opinion on Dietary Reference Values for water.* EFSA Journal 2010;8(3):1459. doi:10.2903/j.efsa.2010.1459. https://www.efsa.europa.eu/en/press/news/nda100326 | Yes for 2.0/2.5 L. The 20 to 30 % food share is from a 2016 Br J Nutr discussion of the opinion; FORM uses 80 % from drinks (the higher, safer drink target) |
| "Increase about 10 % a week" | Buist I et al. *No effect of a graded training program on the number of running-related injuries in novice runners: a randomized controlled trial.* Am J Sports Med 2008;36(1):33-39. https://research.rug.nl/en/publications/no-effect-of-a-graded-training-program-on-the-number-of-running-r/ | **Adjusted:** the trial found a 10 %-rule programme did not reduce injuries versus a standard programme. FORM keeps 10 % as a cautious ceiling for gradual progression (WHO 2020 also advises starting small and increasing gradually), and the in-app read says it is a rule of thumb, not proven |
| Protein above about 1.6 g/kg/day adds little to resistance-training gains in fat-free mass | Morton RW et al. *A systematic review, meta-analysis and meta-regression of the effect of protein supplementation on resistance training-induced gains in muscle mass and strength in healthy adults.* Br J Sports Med 2018;52:376-384. https://pubmed.ncbi.nlm.nih.gov/28698222/ | Yes (breakpoint 1.62 g/kg/day, for fat-free mass, not an upper limit) |
| Energy and protein ranges, safety rules | docs/DECISIONS.md §3 (Mifflin-St Jeor, deficit caps, clinician cases) | Existing FORM rules, unchanged |

Stride 0.415 × height is a common walking rule of thumb; FORM prefers the person's own Apple Health distance per step and labels distance an estimate either way.

## Safety

No starvation or compensatory exercise: the plan never adds work after a lighter day and never shames ("Lighter day", "No data"). Not cleared: walking and mobility only. Clinician limits: hold, no progression. Pregnancy and under-18: a note to check with a clinician. Eating-disorder history: no calorie numbers or weight in the plan or prompt. Kidney disease: no protein target or protein card. Sample data never goes to an AI.
