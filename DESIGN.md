---
version: 3.0.0
name: FORM
description: "Bold and sporty, native iOS. A saturated blue canvas carries the day's numbers in white; white panels (deep navy in dark mode) hold the detail. Yellow-green marks progress and the primary action on the blue; blue marks it inside panels. Signal orange flags what needs a look. Apple text styles, SF Pro Rounded numerals, real Liquid Glass on controls."
lineage: "v1 copied GO Club's look wholesale. v2 used the brief's near-black/lime palette, which read as a generic AI look. v3 (owner's direction, 2026-11-29) returns to GO Club's colour energy (blue canvas, yellow-green, orange) while keeping v2's native glass, Apple typography, minimal copy and no eyebrows. FORM keeps its own name, mark and copy."
platform: "iOS 18.0+ SwiftUI. Liquid Glass APIs on iOS 26+ behind #available, with bordered fallbacks."
---

## 1. Principles
1. **Native first.** System navigation with large titles, system tab bar, system sheets, pickers and toggles. Liquid Glass comes from Apple's APIs, never imitated with blur.
2. **Blue, then panels.** Each screen opens with its most important numbers in white on the blue canvas, then groups detail in white panels. Panels never nest.
3. **Numbers lead.** The largest thing on a screen is a real number from the user's data.
4. **Honest data.** Every value shows its kind: Measured, Estimate, Planned, Projection or Missing. Missing is a dash, never zero.
5. **One accent per surface.** Yellow-green on the blue, blue inside panels: progress, selection, the primary action. Orange means "have a look" and is never used to shame.
6. **No eyebrows, minimal words.** No uppercase or letter-spaced labels anywhere. One short line beats a paragraph; cut any sentence the screen works without.

## 2. Colour (`Palette` and `SurfaceTone` in `ios/FORM/DesignSystem/Tokens.swift`)
Two surfaces, and every component reads which one it is on (`.tone(.canvas)` / `.tone(.panel)`), so a gauge or row picks the right colours automatically.

**Canvas** (the blue screen)
| Token | Light | Dark | Use |
|---|---|---|---|
| `canvas` | `#3124F6` | `#2419D6` | Screen background, onboarding |
| text | white | white | Primary; secondary at 80 %, tertiary at 72 % |
| `canvasTrack` | `#5A63F6` | `#4A4FE6` | Tracks, ticks, dividers |
| `volt` | `#EEFF3A` | `#EEFF3A` | Progress, selection, primary button |
| `onVolt` | `#0B0A1F` | `#0B0A1F` | Text on volt |
| `attentionOnCanvas` | `#FFC4A3` | `#FFC4A3` | Over target on the blue |

**Panel** (white blocks on the blue)
| Token | Light | Dark | Use |
|---|---|---|---|
| `surface` | `#FFFFFF` | `#12102F` | Panel background |
| `elevated` | `#F1F1F8` | `#1C1A44` | Tracks, tags, unselected |
| `hairline` | `#E4E4EE` | `#2A2850` | Dividers, ticks |
| `ink` / `inkSecondary` / `inkTertiary` | `#0B0A1F` / `#5A5975` / `#6B6A86` | `#F5F5FA` / `#ABAACB` / `#8988AC` | Text |
| `panelAccent` | `#3124F6` | `#EEFF3A` | Progress and selection inside panels |
| `attention` | `#BF3F0A` | `#FF7A45` | Over target, warnings |

Measured contrast: white on canvas 7.7, secondary 5.4, tertiary 4.6; volt on canvas 7.0; ink on volt 17.6; attention-on-canvas 5.0; ink on panel 19.5; inkSecondary 6.7; inkTertiary 5.2; panel accent 7.7 (light) / 16.7 (dark); attention 5.3 / 7.1. No gradients.

## 3. Typography, Apple text styles
Built on `Font.TextStyle`, so Dynamic Type, optical sizes and tracking come from the system. No manual tracking, no forced case, no fixed point sizes on text (display numerals scale through `@ScaledMetric(relativeTo:)`).
| Role | Style | Weight | Design |
|---|---|---|---|
| Screen title | native navigation large title | system | SF Pro |
| `largeTitle` (onboarding titles) | Large Title | Bold | SF Pro |
| `title` | Title 2 | Bold | SF Pro |
| `sectionTitle` (panel titles) | Title 3 | Semibold | SF Pro |
| `headline` | Headline | system | SF Pro |
| `body` | Body | Regular | SF Pro |
| `callout` | Subheadline | Regular | SF Pro |
| `footnote` | Footnote | Regular | SF Pro |
| `caption` | Caption 1 | Medium | SF Pro |
| `numeralHero` | 60pt scaled with Large Title | Semibold | SF Pro Rounded, monospaced digits |
| `numeralLarge` | Large Title | Semibold | SF Pro Rounded, monospaced digits |
| `numeralMedium` | Title 2 | Semibold | SF Pro Rounded, monospaced digits |
| unit beside a numeral | one step down | Medium | SF Pro Rounded, `inkSecondary` |

Case: sentence case everywhere, buttons and menus included. No em dashes; end the sentence or use a comma. En dashes only in ranges (2,200–2,400). No colons joining two clauses. Numbers roll with `.contentTransition(.numericText())`.

## 4. Liquid Glass (iOS 26+)
- Tab bar, navigation bar and toolbar items: system, so they are glass automatically.
- Primary action: `.buttonStyle(.glassProminent)` tinted `accent`, label `onAccent`, capsule, `.controlSize(.large)`.
- Secondary action: `.buttonStyle(.glass)`. Icon buttons: `.glass` + `.buttonBorderShape(.circle)` with an unenclosed symbol (`chevron.left`, `plus`, never `plus.circle`).
- Bottom actions: `.safeAreaBar(edge: .bottom)` (scroll-edge blur), not an overlay.
- Never glass inside scrolling content (rows, chips, panels).
- Fallbacks before iOS 26: `.borderedProminent` / `.bordered`, `safeAreaInset`.

## 5. Components
1. **RulerGauge.** Headline title and status on one row, numeral + "of range" below, then the bar: accent capsule (eaten), 45° hatch (estimated part), dashed outline (planned, not eaten), hairline ticks (remaining), two ink brackets (target range), attention segment past the upper bound.
2. **CapsuleColumns.** 7 capsules on `elevated` tracks; past days `inkSecondary`, today `accent`; tap shows the value.
3. **HairlineHistogram.** 30 thin capsule bars, target band in accent at 35 %, over-range bars in attention.
4. **WeightTrendChart.** Weigh-ins as faint dots, 7-day average as a 3pt accent line, milestone as a dashed rule, projection as an accent cone at 14 %.
5. **BigStat.** Numeral + unit, footnote label, provenance tag.
6. **ChoiceRow / ChoiceChip**, translucent white (canvas) or `elevated` (panel) when unselected, `accent` fill with `onAccent` text and check when selected.
7. **Panel.** Section title (Title 3 semibold) above a `surface` block with 28pt continuous corners.
8. **Notice.** Calm inline message; attention variant tints orange at 18 %.
9. **ProvenanceTag.** Caption, sentence case ("Estimate"), on `elevated`.
10. **ContentStateView.** Loading, empty, offline and error states for every async section.

11. **SymbolTile.** The only icon container: an SF Symbol (hierarchical) in a rounded square tinted at 12 % (panel) or 18 % (canvas).
12. **StatTile / TileGrid.** Symbol, one rounded numeral, a two-word label, optional thin progress bar. Two columns.
13. **QuickActionRow.** Three or four actions, one word each, symbol above label, on Liquid Glass (iOS 26) or a canvas track.
14. **InsightCard.** A decision computed from data: headline says what to do (six words or fewer), evidence gives the number behind it, optional sparkline. Kinds: good (success), watch (attention), info (accent). At most three per screen, ranked by impact. Not enough data shows a short "log 3 days" state, never filler.
15. **RingStack.** Concentric data rings (energy, protein, movement) using the series colours, with a legend of value / target. Rings always carry data.
16. **HeroCard.** Volt card with a large symbol and one call to action (next meal, today's session).
17. **FoodArt.** Flat vector dish illustrations (SVG, vector-preserved) by category, always labelled "Illustration" on recipe pages.

### Tab landing pattern
Every tab opens with the same rhythm on the blue canvas: hero (rings or one big number) → quick actions → up to three insight cards → one chart → lists. Words are labels, not sentences.

Spacing: 4 · 8 · 12 · 16 · 24 · 32 · 48, gutter 20. Radii by role: panel 24, well 16, chip 12, capsule. Touch targets ≥ 44pt.

## 6. Motion (springs; Reduce Motion respected)
| Moment | Animation |
|---|---|
| Number change | `.numericText()` + `.snappy` |
| Gauge / capsule fill | `.spring(duration: 0.6, bounce: 0.15)`, 40 ms stagger |
| Onboarding step | `.push(from: .trailing)` forward, `.leading` back, `.smooth(0.45)` |
| Selection | `.bouncy` scale + `.sensoryFeedback(.selection)` |
| Plan reveal | count-up → gauges fill → panels rise, one success haptic |
Reduce Motion: pushes become fades, count-ups and staggers are skipped, haptics stay.

## Never
- Eyebrow/kicker labels, letter-spaced uppercase labels, lowercase-everything voice.
- Imitation glass (blur + border + shadow), glass on scrolling content, pre-enclosed symbols in glass buttons.
- GO Club's logo, mascot, sticker art, illustrations or copy.
- Nested panels, gradients (one soft fill inside a food illustration is the only exception), emoji as icons, rings that don't carry data.
- An estimate shown as measured, or a projection shown as a promise.
