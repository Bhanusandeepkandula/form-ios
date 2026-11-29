---
version: 2.0.0
name: FORM
description: "Native iOS, FORM's own colours. Calm near-black green (or warm paper in light mode), one fresh lime accent for progress and the primary action, Apple's own type styles with SF Pro Rounded numerals, and real Liquid Glass on controls. Data is drawn as capsules, rulers and hairlines, never decoration."
lineage: "v1 borrowed GO Club's cobalt/volt palette and lowercase voice. v2 (2026-11-29, owner's direction) keeps only the data-viz ideas (ruler gauge, capsule columns, hairline histogram) and replaces colour, type and chrome with FORM's own palette from the product brief, Apple text styles and native Liquid Glass."
platform: "iOS 18.0+ SwiftUI. Liquid Glass APIs on iOS 26+ behind #available, with bordered fallbacks."
---

## 1. Principles
1. **Native first.** System navigation with large titles, system tab bar, system sheets, pickers and toggles. Liquid Glass comes from Apple's APIs, never imitated with blur.
2. **Summary, then panels.** Each screen opens with its most important numbers on the canvas, then groups detail in panels. Panels never nest.
3. **Numbers lead.** The largest thing on a screen is a real number from the user's data.
4. **Honest data.** Every value shows its kind: Measured, Estimate, Planned, Projection or Missing. Missing is a dash, never zero.
5. **One accent.** Lime (dark) / forest (light) means progress, selection or the primary action. Amber means "have a look" and is never used to shame.
6. **No eyebrows, minimal words.** No uppercase or letter-spaced labels anywhere. One short line beats a paragraph; cut any sentence the screen works without.

## 2. Colour (role tokens, `Palette` in `ios/FORM/DesignSystem/Tokens.swift`)
| Token | Light | Dark | Use |
|---|---|---|---|
| `canvas` | `#F7F8F4` | `#101310` | App background |
| `surface` | `#FFFFFF` | `#1B211C` | Panels, unselected choices |
| `elevated` | `#EEF1EA` | `#252D25` | Tracks, wells, tags |
| `hairline` | `#E1E6DC` | `#2E372F` | Dividers, ruler ticks |
| `ink` | `#172018` | `#F5F7F2` | Primary text |
| `inkSecondary` | `#566055` | `#A5ADA4` | Secondary text, units |
| `inkTertiary` | `#687266` | `#8B9489` | Axis labels, inactive symbols |
| `accent` | `#45693C` | `#C5EF86` | Progress fills, selection, primary button tint |
| `onAccent` | `#FFFFFF` | `#101310` | Text and symbols on accent |
| `attention` | `#A4570F` | `#F2B35E` | Over target, safety notices |

Canvas, surface, elevated, ink, secondary and accent come from the product brief; the rest are derived. Measured WCAG contrast on `surface`: ink 16.7 / 15.2, inkSecondary 6.6 / 7.1, inkTertiary 5.0 / 5.2, accent 6.3 / 12.5, attention 5.3 / 8.9, onAccent on accent 6.3 / 14.3 (light / dark). No gradients.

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
1. **RulerGauge**, headline title and status on one row, numeral + "of range" below, then the bar: accent capsule (eaten), 45° hatch (estimated part), dashed outline (planned, not eaten), hairline ticks (remaining), two ink brackets (target range), attention segment past the upper bound.
2. **CapsuleColumns**, 7 capsules on `elevated` tracks; past days `inkSecondary`, today `accent`; tap shows the value.
3. **HairlineHistogram**, 30 thin capsule bars, target band in accent at 35 %, over-range bars in attention.
4. **WeightTrendChart**, weigh-ins as faint dots, 7-day average as a 3pt accent line, milestone as a dashed rule, projection as an accent cone at 14 %.
5. **BigStat**, numeral + unit, footnote label, provenance tag.
6. **ChoiceRow / ChoiceChip**, `surface` when unselected, `accent` fill with `onAccent` text and check when selected.
7. **Panel**, section title (Title 3 semibold) above a `surface` block with 24pt continuous corners.
8. **Notice**, calm inline message; attention variant tints amber at 14 %.
9. **ProvenanceTag**, Caption, sentence case ("Estimate"), on `elevated`.
10. **ContentStateView**, loading, empty, offline and error states for every async section.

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
- GO Club's cobalt/volt palette, logo, mascot, illustrations or copy.
- Nested panels, gradients, emoji as icons, decorative rings.
- An estimate shown as measured, or a projection shown as a promise.
