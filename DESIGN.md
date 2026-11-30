---
version: 4.0.0
name: FORM
description: "Saturated colour canvas, white sheets rising from the bottom, huge Space Grotesk numerals, tall capsule charts, round glass controls and flat pastel insight cards. Eight colour themes, and a separate app icon choice. Simple: three tabs, one tracker per page."
lineage: "v1 copied GO Club wholesale. v2 went near-black and lime and read as generic. v3 brought back GO Club's colour energy with Apple type. v4 (owner's direction, 2026-11-29) adopts GO Club's design language (layout rhythm, Space Grotesk, white sheets on colour, capsule charts, pastel cards) while every name, mark, illustration and sentence stays FORM's own."
platform: "iOS 18.0+ SwiftUI. Liquid Glass on iOS 26+ behind #available with flat fallbacks. Adaptive from compact iPhone to the foldable's inner display."
---

## 1. Principles
1. **Simple.** Three tabs (Today, Coach, You). Each tracker is one page with one hero, one number, one action. Deep features live under their tracker.
2. **Colour, then a white sheet.** The canvas carries the hero chart and its chips; a white sheet rises from the bottom (40pt top corners) with the number, the action, three stats, at most three pastel cards and one list. Nothing else.
3. **Numbers lead.** The largest thing on a screen is a real number from the person's data.
4. **Honest data.** Measured, Estimate, Planned, Projection or Missing on every value. Missing is a dash or a dashed stub, never zero.
5. **Accent follows the surface.** The canvas accent (volt on Cobalt) only ever draws on the canvas. Anything on white (sheets, menus, alerts, keyboard toolbars, the tab bar) uses `panelAccent`. No app-wide canvas tint.
6. **Kind and brief.** Short warm copy, a little cheeky, never shaming. Sentence case, no eyebrows, no em dashes, no colons joining clauses.

## 2. Colour (`ThemeTokens.swift`, `Tokens.swift`)
Eight themes (`ThemeID`), persisted in the App Group (`form.theme`). Panels are shared; the canvas family changes. The theme never changes the app icon (see App icons below). Every pair is measured on BOTH canvas stops (WCAG 2.x) with `scripts/measure_themes.py`.

| Theme | Canvas light / dark | Canvas end light / dark | On canvas | Accent light / dark (on accent) | panelAccent light / dark | Night / night accent |
|---|---|---|---|---|---|---|
| Cobalt (default) | `#3124F6` / `#2B1FD0` | `#2A16D2` / `#170A52` | white | `#EEFF3A` / same (ink) | `#3124F6` / `#EEFF3A` | `#100C52` / `#C7B8FF` |
| Daylight | `#EEF3FF` / `#10204E` | `#F8F4FF` / `#0A0F2A` | ink / white | `#1A5FE0` (white) / `#8AB4FF` (ink) | `#1A5FE0` / `#8AB4FF` | `#0A1230` / `#8AB4FF` |
| Sun (new) | `#FFD23F` / `#8A3C00` | `#FFE070` / `#6A0E1C` | ink / white | `#3124F6` (white) / `#FFD23F` (ink) | `#3124F6` / `#FFD23F` | `#24080A` / `#FFD23F` |
| Ember | `#FF5A1F` / `#9E1424` | `#FF4F3A` / `#480826` | ink / white | ink (white) / `#FFE1CF` (ink) | `#C2410C` / `#FF8A5B` | `#24040E` / `#FF8A5B` |
| Berry | `#C2106A` / `#9A0C5E` | `#A60D78` / `#48105E` | white | `#A6FFD9` mint / same (ink) | `#C2106A` / `#FF8EC0` | `#22062A` / `#FF8EC0` |
| Jade | `#16C47F` / `#06684A` | `#2DD3A0` / `#03292E` | ink / white | ink (white) / `#B8FFDC` (ink) | `#0B7A50` / `#5BE3A9` | `#021E1C` / `#5BE3A9` |
| Lagoon (new) | `#0E6B73` / `#0A5A68` | `#0B5866` / `#0A1E46` | white | `#FFB59A` coral / same (ink) | `#0E6B73` / `#6FD8D2` | `#02142A` / `#6FD8D2` |
| Midnight | `#111114` / `#000000` | `#15132A` / `#0E0B26` | white | `#EEFF3A` / same (ink) | `#3124F6` / `#EEFF3A` | `#000000` / `#C7B8FF` |

Measured minimums over both stops, light / dark (text on canvas · accent on canvas · on-accent on accent · panelAccent on its panel): Cobalt 7.74 · 7.00 · 17.6 · 7.74 / 9.50 · 8.60 · 17.6 · 16.7; Daylight 17.5 · 5.03 · 5.59 · 5.59 / 15.7 · 7.51 · 9.33 · 8.62; Sun 13.5 · 5.36 · 7.74 · 7.74 / 7.70 · 5.33 · 13.5 · 12.5; Ember 5.97 · 5.97 · 19.5 · 5.18 / 8.14 · 6.56 · 15.7 · 7.75; Berry 5.87 · 5.01 · 16.6 · 5.87 / 8.11 · 6.93 · 16.6 · 8.48; Jade 8.57 · 8.57 · 19.5 · 5.37 / 6.80 · 5.95 · 17.1 · 11.2; Lagoon 6.23 · 3.66 · 11.4 · 6.23 / 7.85 · 4.61 · 11.4 · 10.7; Midnight 18.1 · 16.4 · 17.6 · 7.74 / 19.2 · 17.4 · 17.6 · 16.3. Attention on canvas is 4.5:1 or better and every data series 3:1 or better on both stops of every theme.

**Canvas gradient** (`ThemeCanvasBackground`, `ThemeColors.canvasEnd`): canvas at the top, canvas end at the bottom, a soft linear shift. The end always moves away from the on-canvas text (deeper under white text, lighter under ink), so a pair that passes on the flat canvas passes on the whole gradient. Flat under Increase Contrast. Drawn by `ScreenScroll`; other canvases can adopt it.

Secondary text and muted bars on a canvas are the on-canvas colour at the measured minimum opacity over both stops (secondary 4.5:1 / muted 3:1): Cobalt 0.72/0.52 (dark 0.67/0.54), Daylight 0.57/0.45 (0.52/0.42), Sun 0.60/0.46 (0.73/0.57), Ember 0.77/0.56 (0.73/0.59), Berry 0.85/0.63 (0.74/0.60), Jade 0.66/0.50 (0.78/0.60), Lagoon 0.80/0.55 (0.72/0.55), Midnight 0.46/0.34 (0.53/0.43), every night canvas 0.47/0.35. Dark opacities sit above the measured minimum (secondary +0.04, muted +0.08) so bars read clean, not muddy. Dark canvases are saturated two-tone gradients with a visible hue shift (never brown, olive or grey). Pastel themes, dark (canvas → end · secondary/muted): Peach `#8A2438`→`#2E0E32` 0.69/0.54, Mint `#07584C`→`#0A2A5C` 0.69/0.54, Lavender `#3C1C8E`→`#15125A` 0.59/0.47, Sky `#0A4C60`→`#0B2468` 0.64/0.50, Lemon `#8A5000`→`#6A1440` 0.80/0.61, Rose `#8A0E4C`→`#3A1268` 0.68/0.55, Sage `#145430`→`#0A3A3E` 0.66/0.51, Sorbet `#952F22`→`#34102E` 0.73/0.57. No fainter third tier on a canvas.

**App icons** (You > Appearance > App icon, `AppIconChoice`, all free): a separate choice from the theme. Classic is the Strength and Small steps stickers on the six original theme colours; Gradients (Sunset, Aurora, Neon, Candy) and Subtle (Sand, Sky, Lilac, Graphite) put the same stickers on gradient fields. Generated by `scripts/make_app_icons.py`. Onboarding alone sets the Classic icon matching the first theme.

**Panels**: `surface` white, `elevated #F1F1F8`, `hairline #E4E4EE`, `ink #0B0A1F`, `inkSecondary #5A5975`, `inkTertiary #6B6A86`, `attention #BF3F0A`, `success #0F7B4A`. Dark: Cobalt keeps navy (`#12102F` / `#1C1A44` / `#2A2850`), the others near-black (`#16161C` / `#222229` / `#2E2E36`).

**Accent override** (You > Appearance > Accent colour, `AccentChoice`, App Group `form.accent`): "Theme default" or one of ten accents. It replaces `volt`/`onVolt` and `panelAccent`/`onPanelAccent` app-wide (widgets can read it; they do not yet). On-colours are chosen by measured WCAG contrast. `onPanelAccent` is white in light mode and ink in dark mode.

| Accent | Accent (on accent, contrast) | panelAccent light (on white · white on it) | panelAccent dark (on `#16161C` · on `#12102F`) |
|---|---|---|---|
| Electric blue | `#2563EB` (white 5.17) | `#2563EB` 5.17 | `#7FA6FF` 7.55 · 7.71 |
| Violet | `#8B5CF6` (ink 4.60) | `#6D3BE8` 6.10 | `#B39BFF` 7.76 · 7.93 |
| Hot pink | `#FF3D9A` (ink 5.93) | `#C8106A` 5.62 | `#FF3D9A` 5.48 · 5.60 |
| Coral | `#FF6B5A` (ink 6.96) | `#C2321C` 5.57 | `#FF6B5A` 6.44 · 6.58 |
| Tangerine | `#FF8A1F` (ink 8.27) | `#A34A00` 5.94 | `#FF8A1F` 7.64 · 7.81 |
| Sunflower | `#FFD21F` (ink 13.45) | `#8A5A00` 5.93 | `#FFD21F` 12.43 · 12.70 |
| Lime | `#B6F23A` (ink 14.62) | `#4A7A00` 5.15 | `#B6F23A` 13.51 · 13.81 |
| Mint | `#3DEBB0` (ink 12.72) | `#0B7A50` 5.37 | `#3DEBB0` 11.76 · 12.02 |
| Teal | `#14C8C8` (ink 9.40) | `#0B6E70` 6.04 | `#14C8C8` 8.69 · 8.88 |
| Ice | `#8FE3FF` (ink 13.55) | `#0B6A9A` 5.93 | `#8FE3FF` 12.52 · 12.80 |

Ink on every dark panelAccent is 4.6:1 or better. The canvas accent against each theme's canvas is not guaranteed (for example, Electric blue on Cobalt), so these accents are for fills under their on-colour, not for text on the canvas.

**Tinted glass buttons** (You > Appearance, `form.tintedGlass`, off by default): `PrimaryButton`, the tracker action pill, the Create with AI button, round glass controls (`GlassIconButton`, `.controlGlass`) and the floating bar use Photos-style glass (`TintedGlass`): Liquid Glass tinted with the surface accent at 55 % (85 % at Increase Contrast), a 0.5pt white rim and a soft shadow, with the on-accent label. Before iOS 26 it is ultra thin material under the accent. Reduce Transparency draws the solid accent, the measured pair. In dark mode the floating bar and the Coach circle sit on a dark layer (white 0.08 at 60 %) with a deeper shadow whether the toggle is on or off, so a pale card behind them cannot tint the glass.

**Pastels** (insight cards, same in light and dark, always ink text): lemon `#FFF59A`, pistachio `#D4F7A8`, mint `#C9F5E0`, blush `#FFD9E6`, lilac `#E3DCFF`, sky `#D4ECFF`, peach `#FFE1CF`.

**Surface tones.** Every component reads `\.surfaceTone` (`.canvas`, `.panel`, `.night`) and picks `ink ink2 ink3 accent onAccent track hairline muted attention unselected background` itself, so a chart works on the canvas, the Sleep night canvas and a white sheet.

**Gradients** (canvas only, never under body text on panels): the canvas gradient above, streak glow (accent 55 % from the top, warm `#FF6A2B` 45 % from bottom-left), Sleep dusk (night canvas, 12 % lighter at the top), app icons. Pastel cards stay flat.

## 3. Typography: Space Grotesk
Bundled static TTFs (OFL): `SpaceGrotesk-Regular`, `-Medium`, `-SemiBold`, `-Bold`, registered in the app and the widget extension. Every role is `Font.custom(name, size:, relativeTo:)`, so Dynamic Type scales it.

| Role | iOS style | Weight | Size |
|---|---|---|---|
| `numeralHero` | (data) | Bold | 88 |
| `numeralLarge` | (data) | Bold | 44 |
| `numeralMedium` | Title 2 | SemiBold | 22 |
| `largeTitle` (`display` alias) | Large Title | Bold | 34 |
| `title` | Title 1 | Bold | 28 |
| `sectionTitle` | Title 2 | SemiBold | 22 |
| `headline` | Headline | SemiBold | 17 |
| `body` | Body | Regular | 17 |
| `subheadline` (`callout` alias) | Subheadline | Regular | 15 |
| `footnote` | Footnote | Regular | 13 |
| `caption` | Caption 1 | Regular | 12 |

Sizes are Apple's Dynamic Type defaults. Three weights only (Bold, SemiBold, Regular); never `.fontWeight`, `.bold()` or raw sizes on text. Numerals use monospaced digits and roll with `.numericText()`. Units sit a ramp step down in SemiBold, same colour. Tracking -1 % only on numerals 44pt and up. No forced case.

### Hierarchy rules
The rules, the tracker anatomy, the haptics map and the per-screen checklist live in `docs/revamp/HIERARCHY.md`. In short: one hero per screen; at most four text roles plus the hero numeral and two text weights visible at once; hierarchy from size and `ink` / `ink2` / `ink3`, never from extra weights or opacity; one accent-filled element; extras below the fold or in a sheet; every touch plays exactly one `Haptics` call.

## 4. Shape, spacing, glass
Spacing 4 · 8 · 12 · 16 · 24 · 32 · 48, gutter 20. Radii: sheet 40 (top corners), card 28, tile 20, well 16, chip 12, capsule. Round glass controls 48pt, pills 44pt tall, touch targets ≥ 44pt.
- Tab bar, navigation bars, toolbars: system (glass on iOS 26).
- Canvas controls (period pill, trends button, quick actions): `.glassBackground(shape)`, Liquid Glass tinted with the on-canvas colour; flat translucent fill before iOS 26 and under Reduce Transparency.
- The sheet's action pill: light glass on white with a hairline and ink text (attention text and hairline for End/Stop).
- Never glass on scrolling rows, chips or cards.
- Grouped settings (GO Club style): a tinted `elevated` container holding a title and a white card; rows separated by 1pt dashed hairlines (4 on, 4 off), solid ink 30 % at Increase Contrast.

## 5. Components (`ios/FORM/DesignSystem/Components`, API in `docs/revamp/DS_API.md`)
1. **TrackerPage.** Canvas (night + dusk for Sleep) → top bar (period pill, page dots, one round glass button) → hero filling about 60% of the screen → one row of hero chips → white sheet (headline with its action pill, then ONE content block) → optional extras below the fold → pull-up fun fact. Two columns (hero left, sheet right) from 700pt wide.
2. **CapsuleBarChart.** Tall capsules growing from the baseline (30 ms stagger), past bars at the muted minimum, today full on-canvas ink (accent inside a panel), optional dashed goal line, four y-axis labels on the left, tap for a value bubble, per-bar VoiceOver values and an audio graph. Missing days are dashed stubs.
3. **TrackerHeadline / TrackerStats / HeroChips.** `numeralLarge` number + unit, a `subheadline` label in ink2 and one light glass action pill; up to three stats in one size (`numeralMedium` value, `caption` label); up to three canvas chips split by thin vertical rules (a chip can be a button). All stack at accessibility sizes.
4. **PastelCard.** Flat pastel, 28pt corners, ink text, a short witty data sentence.
5. **GroupedPanel / SettingsRow / DashedHairline.** Settings and lists.
6. **GlowBackground.** Streak and dusk glows.
7. v3 components keep their names and are restyled: `ScreenScroll` (canvas page with fun fact), `Panel`, `PrimaryButton`, `SecondaryButton`, `GlassIconButton` (48pt), `RulerGauge`, `CapsuleColumns`, `HairlineHistogram`, `WeightTrendChart`, `BigStat`, `ProvenanceTag`, `Notice`, `ContentStateView`, `ChoiceRow`, `ChoiceChip`, `StatTile`, `InsightCard` (now on a pastel), `RingStack`, `HeroCard`.

## 6. Behaviour
- **Pull-up fun fact.** `.funFactFooter(topic)` on any vertical scroll view. Push past the end (works on short pages too) and one true, kind fact scales and fades in on the surface behind the end of the content; a light haptic at 56pt; the next fact shows after each full reveal. Topics: steps, water, food, exercise, sleep, coach, you, general.
- **Keyboard.** Scroll views with fields dismiss interactively; a tap on empty background ends editing; numeric fields get a keyboard "Done" in `panelAccent`; `@FocusState` with `.submitLabel` chains; bottom actions use the safe area so the keyboard never covers them.
- **Adaptive.** Width comes from the container (`onGeometryChange`, `containerRelativeFrame`, `ViewThatFits`), never the device. Content max width 680, centred.

## 7. Motion (springs; Reduce Motion respected)
| Moment | Animation |
|---|---|
| Number change | `.numericText()` + `.snappy` |
| Capsule bars | grow from the baseline, `.spring(0.6, bounce 0.15)`, 30 ms stagger |
| Logging success | success haptic + brief bar bounce |
| Fun fact | scale 0.9 → 1 and fade with the pull, light haptic at the threshold |
| Selection | `.bouncy` + selection haptic |
Reduce Motion: no grow, bounce or confetti; haptics stay. Reduce Transparency: glass becomes solid. Increase Contrast: hairlines become solid.

## 8. Accessibility
Text 4.5:1, large text and chart marks 3:1, measured per theme. Never colour alone (status has a word or symbol). Dynamic Type to AX5: hero numbers scale down, stat rows and chips stack. Charts expose per-bar values ("Mon, 3,214 steps") and an audio graph. The tracker page dots are one adjustable element. Every control has a label and a 44pt target.

## Never
- Volt (or any canvas accent) on white, on glass over white, or as an app-wide tint.
- Eyebrow labels, letter-spaced uppercase, em dashes, decorative icons, emoji as icons.
- Imitation glass (blur + border + shadow), glass on scrolling content, pre-enclosed symbols in glass buttons.
- Gradients on panels or under body text; nested panels; more than three insight cards on a page.
- GO Club's logo, "GO" marks, racetrack rings, mascot, stickers, illustrations, 3D renders or copy.
- An estimate shown as measured, a projection shown as a promise, a missing day drawn as zero.
