---
version: 1.0.0
name: FORM — Club
description: "An electric, sporty, native iOS language for a transformation coach. Full-bleed cobalt canvas for the moments that matter (today, the plan, the milestone); calm white or ink sheets for everything you read or log. Heavy lowercase headlines that end in a full stop. Very large tabular numerals with small units. Two signal colours used sparingly: volt for progress, flare for what needs attention. Data drawn as capsules, rulers and hairlines — never decorative."
reference: "Design language studied from GO Club: Steps + Water (Arkade Club, App Store id6739782103, 2025 App Store Awards finalist) — 9 App Store screenshots reviewed 2026-11-29. FORM borrows the language (cobalt canvas, volt capsules, tick rulers, hairline histograms, lowercase full-stop voice). It does NOT copy GO Club's name, logo, mascot, stickers, illustrations, copy or screen layouts."
platform: "iOS 18.0+ (SwiftUI). iOS 26+ adds Liquid Glass on controls via availability gates."
---

## Project overrides
- The master brief asked for a lime-on-green dark palette. The owner replaced it on 2026-11-29 with a GO Club–style language. This card supersedes §4 palette of the master brief; its accessibility, state and anti-decoration rules still apply.

## 1. Principles
1. **Hero, then sheet.** One cobalt hero per screen carries the single most important number. Everything else sits on a sheet below it. Never two heroes.
2. **Numbers are the typography.** The biggest thing on a screen is a real number from the user's data — never a slogan.
3. **Honest data.** Every value shows its kind: measured, estimated, planned, projected or missing. Missing is a dash, never zero.
4. **Two signals only.** Volt means progress toward a target. Flare means look here. If both appear, flare wins attention.
5. **Native first.** System navigation, SF Pro, SF Symbols, standard sheets, Liquid Glass only on controls.
6. **Kind voice.** lowercase headlines that end in a full stop. No shame, no exclamation marks in health contexts.

## 2. Colour (role tokens)
| Token | Light | Dark | Use |
|---|---|---|---|
| `heroCanvas` | `#3021FB` | `#2418E0` | Full-bleed hero, onboarding canvas, primary brand |
| `heroCanvasDeep` | `#1F14B8` | `#160E8F` | Bottom of hero gradient (vertical, subtle) |
| `heroTrack` | `#5A63F6` | `#4A4FE6` | Unfilled capsule/track on hero |
| `onHero` | `#FFFFFF` | `#FFFFFF` | Text and fills on hero |
| `onHeroSecondary` | `#FFFFFF` @ 80% | `#FFFFFF` @ 80% | Secondary text on hero (5.3:1 measured) |
| `canvas` | `#F2F2F7` | `#07061A` | App background under sheets |
| `sheet` | `#FFFFFF` | `#14132E` | Content surfaces |
| `sheetRaised` | `#F6F6FB` | `#1D1C3D` | Wells inside a sheet (inputs, segmented) |
| `hairline` | `#E3E3EC` | `#2A2950` | Dividers, ruler ticks on sheet |
| `ink` | `#0B0A1F` | `#F6F6FB` | Primary text on sheet |
| `inkSecondary` | `#5D5C78` | `#A9A8C8` | Secondary text |
| `inkTertiary` | `#6E6D88` | `#8584A8` | Axis labels, units (≥ 4.99:1 measured) |
| `volt` | `#EEFF3A` | `#EEFF3A` | Progress fills, primary CTA fill |
| `onVolt` | `#0B0A1F` | `#0B0A1F` | Text on volt (always ink, never white) |
| `flare` | `#FF4F1F` | `#FF6A3D` | Attention, over-target, warnings, streak at risk |
| `aqua` | `#3FA9FF` | `#5DB8FF` | Hydration fills only — never text (2.5:1 on white) |
| `fresh` | `#1FD67A` | `#3BE38E` | Measured / synced / privacy-safe confirmations |
| `estimate` | `ink` @ 45% hatched | same | Estimated values (dotted stroke or 45° hatch) |
| `projection` | `onHero`/`ink` dashed 4-3 | same | Projections and targets |

Measured contrast (WCAG): white/hero 7.7, ink/volt 17.6, volt/hero 6.9, ink/sheet 19.5, inkSecondary 6.4 (light) / 7.9 (dark), flare/white 3.3 (large text only).

Rules: volt never carries white text. Flare text on white only at ≥ 17pt semibold. No gradients except the hero's vertical cobalt→deep and chart area fades at ≤ 24% opacity.

## 3. Typography (SF Pro — system)
One style = font + size + weight + tracking + case. Call sites never set tracking or case.
| Style | Font | Size / relativeTo | Weight | Tracking | Case |
|---|---|---|---|---|---|
| `display` | SF Pro Display | 44 / largeTitle | heavy | -1.6 | lowercase voice (content written lowercase) |
| `title` | SF Pro Display | 28 / title | bold | -0.8 | sentence |
| `headline` | SF Pro Text | 17 / headline | semibold | -0.2 | sentence |
| `body` | SF Pro Text | 17 / body | regular | 0 | sentence |
| `callout` | SF Pro Text | 15 / callout | medium | 0 | sentence |
| `caption` | SF Pro Text | 13 / caption | medium | 0 | sentence |
| `label` | SF Pro Text | 11 / caption2 | semibold | +2.2 | UPPERCASE (`S T E P S` feel) |
| `numeralHero` | SF Pro Display | 76 / largeTitle | bold | -3.0 | monospaced digits |
| `numeralLarge` | SF Pro Display | 44 / title | bold | -1.6 | monospaced digits |
| `numeralMedium` | SF Pro Display | 28 / title2 | semibold | -0.8 | monospaced digits |
| `unit` | SF Pro Text | 0.42 × numeral | medium | 0 | lowercase (`kg`, `kcal`, `g`) |
All numerals use `.monospacedDigit()` and animate with `.contentTransition(.numericText())`. Everything scales with Dynamic Type; hero numerals cap at `.accessibility2` and wrap units below.

## 4. Space, shape, elevation
- Spacing scale: `xxs 4 · xs 8 · s 12 · m 16 · l 24 · xl 32 · xxl 48`. Screen gutter 20.
- Radii are deliberately different per role: `sheet 32` (continuous), `card 24`, `well 16`, `chip 12`, `capsule` (pill). Never one radius everywhere.
- Elevation: sheets cast `0 -8 32 rgba(11,10,31,0.10)` upward onto hero; nothing else has shadow. Dark mode: no shadows, use `sheetRaised`.
- Touch targets ≥ 44 × 44 pt. Primary CTA height 56.

## 5. Signature components
1. **HeroHeader** — cobalt canvas, eyebrow-free. Greeting (`caption`, onHeroSecondary) → hero numeral + unit → one-line context.
2. **RulerGauge** — the core metric bar. A volt capsule fills to the actual value; the remainder is drawn as hairline ticks to the target; scale labels (`0 · 600 · 1.2k …`) sit above in `inkTertiary`. Over target: the overflow segment turns flare. Estimated portion: hatched. Planned (not eaten yet): ghost capsule outline.
3. **CapsuleColumns** — 7 thick capsules (width 32–40, gap 10) with ghost tracks to the goal height; today filled volt (on sheet: hero-colour), past days white/ink, future days ghost only. Day initials below.
4. **HairlineHistogram** — 30–90 vertical 2pt hairlines ("barcode") for daily series; target as a dashed rule; selection shows a capsule tooltip.
5. **TrendLine** — weight: daily points as 4pt dots at 35%, 7-day moving average as 3pt line, 28-day trend band at 14%, projection as dashed range cone. Y axis never forced to zero for weight (honest domain = min/max ± 2 kg), always labelled.
6. **BigStat** — numeral + unit + `label` + provenance glyph (`checkmark.seal` measured, `wand.and.stars` estimated, `calendar` planned, `minus` missing).
7. **ChoiceChip / ChoiceRow** — onboarding selections. Selected = volt fill + ink text + `checkmark`; unselected = `sheetRaised`.
8. **PrimaryButton** — volt capsule, ink `headline`, 56pt. Secondary = glass (iOS 26) / `sheetRaised` capsule. Destructive = flare text.
9. **AddPill** — `+ add` capsule on sheet top-right (logging entry point).
10. **ContentStateView** — loading (skeleton capsules shimmer), empty (one line + action), offline (`wifi.slash`), error (retry). Every async screen renders through it.
11. **ProvenanceTag** — 11pt label chip: `MEASURED`, `ESTIMATE`, `PLANNED`, `PROJECTION`, `MISSING`.

## 6. Data-visualisation rules
- One chart answers one question; its title is the question's answer ("on track for 2,300 kcal.").
- Bars are capsules; lines are 3pt round-cap; points 4–6pt; grid lines `hairline` only on the value axis.
- Every chart: accessible summary (`accessibilityChartDescriptor` or label/value per mark), selection with haptic `.selection`, Reduce Motion → no draw-in.
- Distinguish actual vs estimate vs plan vs projection visually *and* in VoiceOver text.
- Time filters: `7d · 30d · 3m · 6m · 1y · all` as a capsule segmented control.
- No decorative rings, sparklines without axes, or fake hero metrics (craft floor).

## 7. Motion (springs only; respect Reduce Motion)
| Moment | Animation |
|---|---|
| Number changes | `.contentTransition(.numericText())` + `.snappy` |
| Gauge / capsule fill | `.spring(duration: 0.6, bounce: 0.15)`, staggered 40 ms per bar on first appear |
| Onboarding step change | `.asymmetric(insertion: .push(from: .trailing), removal: .push(from: .leading))` with `.smooth(duration: 0.45)`; back reverses |
| Choice selected | scale 0.96 → 1 `.bouncy`, `.sensoryFeedback(.selection)` |
| Plan reveal (value moment) | `PhaseAnimator` sequence: hero numeral counts up → gauges fill → milestone card rises (`.move(edge: .bottom).combined(with: .opacity)`) ; success haptic once |
| Navigation to detail | `.navigationTransition(.zoom(sourceID:in:))` from the tapped card (iOS 18) |
| Symbols | `.symbolEffect(.bounce, value:)` on log success; `.breathe` while syncing (iOS 18) |
Reduce Motion: replace pushes/zooms with `.opacity`, skip count-ups and staggers, keep haptics.

## 8. Voice
- headlines: `your plan is ready.` `today, so far.` `small steps. real change.`
- Never: "crush", "burn it off", "cheat meal", "earn your food", "!" on health data.
- Safety copy is plain and calm: "If you feel chest pain, faintness or severe breathlessness, stop and get urgent care."

## Never
- Nested cards. White text on volt. Text < 17pt on flare fills.
- Generic blue→purple gradients, gradient text, glass on content, emoji as icons.
- GO Club's logo, mascot, sticker art, illustrations or marketing copy.
- Showing an estimate as if it were measured, or a projection as a promise.
