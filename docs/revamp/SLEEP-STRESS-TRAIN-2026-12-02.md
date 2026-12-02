# Sleep, stress, heart and training: plan (with or without a watch)

Sources: Loopr (github.com/datPascal/Loopr, MIT) read on 2 December 2026, and a map of what FORM has today.
Loopr runs mostly on raw data from a WHOOP band (beat-to-beat intervals every second). FORM gets Apple Health
data instead, so each idea below is rewritten for what an Apple Watch, or the phone alone, really records.

## Rule: cards follow the device

FORM checks, on the phone, which data exists in Health for the last 14 days (`DeviceCapabilities`):

| Level | How FORM knows | What shows |
|---|---|---|
| **Phone only** | No heart rate samples from a watch | Phone cards only. Watch cards are not shown, not greyed out, not "connect a watch" nags (one quiet line in Settings). |
| **Watch** | Heart rate samples whose source product type starts with "Watch" | Phone cards, plus heart, recovery, stress, zones, stages |
| **Watch with temperature** | `appleSleepingWristTemperature` samples (Series 8 or later, Ultra) | Plus the temperature line in the overnight check |
| **Other wearable** | Sleep stages or HRV from another app (Oura, Whoop, Garmin) | Same as Watch for the cards whose data is there |

Each card checks for its own data, not for a brand: a card shows when its inputs exist and hides otherwise.
Every card that needs history shows a learning state ("Learning your usual, 4 of 14 nights") instead of a fake number.

## What numbers FORM has

**Reads and uses:** sleep (stages when a watch records them), resting heart rate, HRV (SDNN), steps, distance,
flights, active energy, exercise minutes, workouts from other apps (type, minutes, kcal), phone sleep tracking
(movement, snoring, talking, phone use), night heart rate, breathing rate and oxygen (min and max only).

**Reads but barely uses:** VO2 max, walking heart rate, walking speed, step length, asymmetry, steadiness,
daylight, stand time, basal energy (raw cards only), sleep stages from a watch (no verdicts), night vitals
(no baseline), workout heart rate and distance (dropped on import), check-in mood, bedtime tags including stress.

**Asks for but never reads:** body fat, lean mass, waist, blood pressure, blood glucose, Health weigh-ins
(`weights(since:)` has no callers).

**Not asked for yet:** wrist temperature, mindful minutes, heart rate recovery, physical effort, high and low
heart rate events, cycle.

## Phases

W = needs a watch (or another wearable). P = works with the phone alone.

### S1. Device check (P) — first
- `DeviceCapabilities` in FormCore: phoneOnly, watch, watchTemperature, from source product types and sample counts.
- Read once a day and on Health permission change; stored on the phone.

### S2. Sleep (mostly P)
- **Sleep need and debt (P):** last 14 nights, each asleep minus goal. A missing night is a gap, never 0. Needs 3 nights.
  Within ±15 min says "Even". Behind: "Going to bed about X earlier each night this week would make it up",
  X = shortfall / 7 rounded to 5 min, 10 to 60.
- **Your sleep need (P):** 75th percentile of free nights (Saturday, Sunday mornings) in the last 28 days.
  Until then: "Sleep in on a free day to set this."
- **Regularity, out of 100 (P):** Sleep Regularity Index from minute-by-minute asleep or awake, over up to 29 back-to-back
  nights (needs 2). 80 or more very regular, 60 regular, 40 somewhat irregular, below irregular.
- **Bedtime and wake ranges (P):** "Most nights you went to bed between 23:10 and 23:50" (25th to 75th percentile, 5+ nights).
- **Tonight (P):** "Aim to be asleep by 23:05" = usual wake time − (goal + debt minutes). Needs 3 wake times.
- **What was different (P):** last night against the 28 days before: dinner time (45 min), bedtime (30 min), steps (2,000),
  alcohol, caffeine, late meal, stress tags. At most 3 lines; each factor needs 7 days. This is where food meets sleep.
- **Sleep as a goal and streak (P):** add sleep to history goals.
- **Stage ranges (W):** deep, REM and core shares against your usual 25th to 75th percentile of 30 nights (needs 5).
- **Overnight heart rate line (W):** needs 30 min of heart rate and a quarter of the night.

### S3. Recovery (W, phone keeps today's check-in version)
- Keep FORM's three levels (no score). Replace the 28-day mean with a robust baseline: median and spread
  (1.4826 × median absolute deviation, with floors), today never in its own baseline.
- Inputs: HRV (SDNN, log scale), resting heart rate, breathing rate during sleep. Temperature is not in it.
- Each stat shows "Usual X to Y" (30 days, needs 14).
- **Overnight check (W):** resting heart rate, HRV, breathing rate, wrist temperature. Flag when 2 or more are outside
  your range (at least one not temperature); tell the person only on the second night in a row:
  "Your overnight readings have been outside your usual range for two nights." Opt-in, at most once per episode.
- Phone only: recovery stays sleep plus check-in (fatigue, soreness, mood), and mood starts counting.

### S4. Stress (W) and calm (P)
- **Watch:** Apple Watch records HRV only a few times a day, so FORM's stress is hourly from heart rate while still,
  against the same hour on your quiet days (28 days, needs 14 days), with HRV added when a reading exists.
  Workout hours, sleep and moving hours are left out. 65 or more "Higher than usual", 35 or less "Lower".
  Two higher hours in a row: "Stress stayed above your usual range for two hours. Take a breathing break."
- **Phone (P):** a 1-minute calm breathing session (6 breaths a minute), saved as mindful minutes in Health;
  "stress" bedtime tag fed into What was different. No stress number without a watch.

### S5. Heart (W)
- **Heart rate zones:** max = 208 − 0.7 × age (Tanaka), raised by a higher heart rate seen in a workout; zones by heart rate
  reserve (Karvonen) at 50/60/70/80/90 %, resting heart rate = median of 14 nights.
- **Heart rate recovery:** Health's one-minute recovery after workouts; "usual drop" after 5 workouts.
- **Cardio fitness:** VO2 max median of 42 days (3 readings on 3 days over 14 days), level by age and sex
  (FRIEND 2015 table): low, below average, above average, high.
- **Day-night dip:** how much lower heart rate is asleep than awake (10 % or more is typical).

### S6. Training load (W and P)
- **Load per session:** watch: heart-rate based (TRIMP from zones). Phone: minutes × effort 1 to 10 (session RPE),
  asked once after each workout.
- **Fitness and fatigue:** 42-day and 7-day smoothed load; "above what you're used to" when the 7-day is more than
  110 % of the 42-day. Shown after 14 days.
- **Weekly dose:** strength sessions, mobility sessions (P); Zone 2 minutes and hard minutes (W).
- **Hard sets per muscle a week** with a mark at 10 (P).
- **Personal bests:** estimated one-rep max (Epley), best by reps 1/3/5/8/10 (P). First time is a baseline, not a record.
- **Light week:** if recovery was low on 5 of the last 7 days, the week's strength sessions turn light, decided once (P/W).

### S7. Watch app (W)
- Live workout on the watch (`HKWorkoutSession`): heart rate, zone, zone alerts (warm-up 8 min, 30 s outside before a tap,
  at most 3), rest timer taps, heart rate recovery at the end.
- Breathing session on the wrist.
- Watch complications: sleep debt, recovery level.

### S8. Data FORM already asks for
- Health weigh-ins into the weight trend; body fat and waist into Body (P, any scale or app).
- Blood pressure and glucose from Health into the health journal, when present.
- Cycle (opt-in, manual): typical length, phases, next period; training notes by phase.

### S9. Links between things (after 30 days)
- Bedtime tags, late meals, caffeine after 14:00, alcohol and workouts against sleep and recovery, with a bootstrap
  interval and a minimum real difference (15 min of sleep, 5 ms HRV, 1 bpm). Only "clear" results are shown.

## Order of work
S1 → S2 → S3 → S5 → S4 → S6 → S8 → S7 → S9. S1 and S2 help everyone; S7 needs the watch target and a real watch to test.
