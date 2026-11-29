# Visual hierarchy, text sizes and haptics (IPA 3.1)

Owner feedback: our screens had no visual hierarchy, too many font weights and too many font
sizes compared with GO Club's Water and Steps pages. Rule from the owner: follow Apple's iOS
rules (Human Interface Guidelines) for text sizes, visual hierarchy and text hierarchy.

References (open with Read): GO Club water `b2746726-image.png`, GO Club steps
`8c272471-image.png`, our old cluttered water `779ad3f5-image.png`, all in
`/root/.claude/uploads/8ccd6553-18c2-5eb5-aa61-f62a93d2db36/`.

## 1. Type ramp (`ios/FORM/DesignSystem/Typography.swift`)

Space Grotesk at the iOS Dynamic Type default sizes. Every size scales with Dynamic Type.

| Role | iOS style | Size | Weight | Use |
|---|---|---|---|---|
| `numeralHero` | (data) | 88 | Bold | THE one hero number of a screen, on the canvas |
| `numeralLarge` | (data) | 44 | Bold | the big number on a white sheet |
| `numeralMedium` | Title 2 | 22 | Semibold | values in a row of facts or stats |
| `largeTitle` (`display` alias) | Large Title | 34 | Bold | screen title, onboarding headline |
| `title` | Title 1 | 28 | Bold | sheet title |
| `sectionTitle` | Title 2 | 22 | Semibold | section and card titles |
| `headline` | Headline | 17 | Semibold | row titles, buttons |
| `body` | Body | 17 | Regular | paragraphs, chat text |
| `subheadline` (`callout` alias) | Subheadline | 15 | Regular | secondary line under a title |
| `footnote` | Footnote | 13 | Regular | metadata, timestamps, sources |
| `caption` | Caption 1 | 12 | Regular | chart axes, tiny labels. Nothing smaller |

- Three weights only: Bold, Semibold, Regular. No Medium, no Light, no `.fontWeight` or `.bold()`
  at call sites. Units (`Numeral` unit) are Semibold at a smaller ramp size.
- No raw `.font(.system(size:))`, `.font(.title3)` and similar for TEXT. Use `.textStyle(...)`.
  SF Symbols may use `.font(.body)`, `.font(.title2)` etc. (symbols follow the text they sit
  beside: same text style as the adjacent label).
- Hierarchy comes from size and colour, not weight: `tone.ink` for primary, `tone.ink2` for
  secondary, `tone.ink3` for tertiary. Never use opacity hacks on text for hierarchy.
- Do not invent sizes. If a design needs a size not in the table, use the nearest role.

## 2. Hierarchy rules (every screen)

1. One hero per screen (one `numeralHero` OR one chart/illustration that dominates).
2. At most 4 text roles on screen at once, plus the hero numeral. Typical set:
   `largeTitle` or `title`, `headline`, `subheadline`, `footnote`.
3. At most 2 text weights visible besides numerals.
4. One accent-filled element per screen (the primary action). Everything else neutral glass or plain.
5. Labels and units are secondary colour, values are primary colour.
6. Chips, cards and lists do not stack above the fold on tracker pages. Extras move below the
   fold, into the Summary/Trends sheet, or into a tap-through.
7. Consistent spacing rhythm from `Space` tokens (no magic numbers). Group with spacing, not boxes.
8. Touch targets at least 44 x 44 pt. Minimum text 12 pt (Caption 1). Everything supports
   Dynamic Type through accessibility sizes (layouts wrap or stack, never clip).
9. Contrast at least 4.5:1 for text (DESIGN.md measured pairs). Never accent text on glass.
10. Copy: short, sentence case, no em dashes.

## 3. Tracker page anatomy (GO Club parity)

Top bar: period pill (left) and one round glass button (right) only. Hero (chart or bottle)
about 60% of the screen. One row of up to 3 facts (value `numeralMedium`, label `caption`
in ink2) with thin vertical rules. White sheet: ONE `numeralLarge` number with unit, a short
`subheadline` label, the action pill, then ONE content block (stats row or slider). Tracker
switching uses small page dots, not an icon row.

Detail (`DesignSystem/Components/Tracker.swift`, API in `DS_API.md` section 4):

| Part | Spec |
|---|---|
| Top bar | `PeriodPill` (glass capsule, `headline`, selection haptic on change) left; page dots centre (7pt, current one a 17pt ink capsule, others `tone.hairline`; tap = `Haptics.selection()`; one adjustable VoiceOver element `tracker.switcher`); one 48pt round glass button right (tap haptic). |
| Hero | Gets 60% of the visible height (status bar to tab bar), so the sheet starts near 60% of the screen. A flexible hero (`.frame(maxHeight: .infinity)`) takes the free height; a fixed one sits at the foot, above the chips. Grows past 60% at accessibility sizes instead of clipping. |
| Hero chips | `HeroChips`, first 3 only, 1pt `tone.hairline` rules, symbol in the canvas accent, value `numeralMedium` ink, label `caption` ink2. A chip with an `action` is a button (tap haptic). Stacks at accessibility sizes. |
| Sheet headline | `TrackerHeadline`: `numeralLarge` + unit, `subheadline` label in ink2, action pill on the right: light glass, 1pt hairline, ink `headline` text, 44pt tall, press haptic. `.stop` (End walk) uses the attention colour for text and hairline. |
| Content block | ONE of: `TrackerStats` (up to 3, `numeralMedium` value, `caption` ink2 label, all one size) or a slider. Nothing else above the fold. |
| Extras | `extras:` builder, below the fold (the sheet fills the rest of the first screen). Cards, lists, reminders rows, banners. Prefer moving them into the summary or trends sheet. |
| Bottom | The white sheet runs behind the native tab bar to the bottom edge. No bottom padding for a floating pill; the tab bar's safe area keeps content clear. |

Text on a tracker page: `numeralHero` (only if the hero is a number), `numeralLarge`, `numeralMedium`,
`headline` (pill), `subheadline`, `caption`. Weights: Bold numerals, SemiBold values and pill, Regular labels.

### Water before/after

Before (`779ad3f5-image.png`): tracker icon row on top, a small tumbler, a "Handle tumbler >" link,
"18" and "%" in two weights and colours, an "of 4.0 L" chip, a heavy cobalt Add, three stats in
three sizes ("9:40 AM" larger than the others), a mint "Log 3 days" card, a "Today" list with
Summary and Undo, and a Reminders row, all on the main page.

After: top bar = page dots and one round glass button (opens Today's summary). Bottle on the left
at 45% of the width (tap: add a whole bottle or change it), percent on the right in one weight
("%" a size smaller, same colour) over "Completed". Chips: Daily goal (tap to change), Consumed,
Streak. Sheet: the next drink's amount (`numeralLarge`), "Next drink", a light glass "+ Add", the
capsule slider. Today's drinks with Undo, the insight cards, Reminders and Trends moved to the
summary sheet. Haptics: Add = press, logged = success, undo and delete = warning, slider = selection
per step, bottle choice = selection.

## 4. Navigation

A Liquid Glass bar (Apple's `glassEffect`, ultra thin material before iOS 26) with four tabs,
Today, Overview, Recipes, You, in filled SF Symbols, and Coach as a separate round glass button
beside it, like Search in Apple's apps. iOS 27 no longer detaches a `.search` role tab, so the bar
is drawn by the app while the system `TabView` keeps selection and state. Coach opens as a
full-screen chat with a close button, so its composer never shares the bottom edge with the bar.
The bar hides while the keyboard is up.

## 5. Haptics (`ios/FORM/DesignSystem/Haptics.swift`)

Root cause of "no haptics": every tap used `.sensoryFeedback(..., trigger:)`, which only plays
when its view updates. Taps that dismiss a sheet, push a screen or switch a tab removed the view
first, so nothing played; most other controls had no haptic at all; and the few that worked
were the faintest kinds. Now `Haptics.*` is called first thing inside the action.

| Interaction | Call |
|---|---|
| Any button, row, icon button, link row, card tap, menu item | `Haptics.tap()` |
| Primary or deliberate action: Add, Log, Start, End, Save, Send, Done, Continue | `Haptics.press()` |
| Picking one of several: tab change, segmented control, picker, period pill, chip, page dot, chart bar scrub, toggle | `Haptics.selection()` |
| Logged, saved, goal reached, plan generated, recipe added | `Haptics.success()` (when the result lands, not on tap) |
| Delete, discard, destructive confirm, undo | `Haptics.warning()` |
| Request failed, invalid input | `Haptics.error()` |
| Stepper or slider value change | existing `.stepperFeedback(value)` or `Haptics.selection()` per step in `onChange` |

Rules: one haptic per touch (do not stack tap + success on the same tap; tap now, success when
the async result lands). No haptics during scrolling or on appear. Toggles: `onChange` of the
bound value calls `Haptics.selection()`. Keep existing `.sensoryFeedback` only where it reacts to
a value change on a view that stays on screen; replace tap-counter triggers with `Haptics`.

## 6. Per-screen checklist

For every screen and sheet you own:

- [ ] Only roles from section 1. No raw text fonts, no `.fontWeight`, no `.bold()`, no Medium.
- [ ] Count roles visible at once: at most 4 plus the hero numeral. Fix the extras.
- [ ] One hero, one accent element. Secondary text in ink2/ink3.
- [ ] Nothing stacked above the fold that the user did not come for. Move extras down or into a sheet.
- [ ] Spacing from `Space` tokens. Titles and their content grouped tightly, sections spaced widely.
- [ ] No manual bottom padding for the old floating pill.
- [ ] Every tappable element plays the right `Haptics` call (section 5).
- [ ] Dynamic Type: accessibility sizes stack or wrap; nothing clips or truncates the value.
- [ ] Copy without em dashes.

## 7. Voice input

Every free-text field (search, chat, describe a meal, notes, requests) gets
`VoiceInputButton(text: $binding)` (`ios/FORM/Voice/Dictation.swift`) at its trailing edge,
inside the field's background. Not on numeric, email, name or key fields.

## 8. Readability on coloured canvases

System controls (segmented `Picker`, `DatePicker`, `Toggle`, `Menu` labels) ignore the canvas
colour and draw black labels on Cobalt. Add `.readableSystemControls()` to every such control on
a canvas or night surface. Never put `Palette.ink` / `.primary` / `.secondary` text directly on a
canvas: use `tone.ink` / `tone.ink2` (or `Palette.onCanvas` / `onCanvasSecondary`). Every text and
icon must reach 4.5:1 against what is actually behind it (3:1 for large text and icons).

## 9. Layout and spacing (one rhythm everywhere)

All spacing comes from `Space` (4, 8, 12, 16, 24, 32, 48, gutter 20) and radii from `Radius`.

| Where | Value |
|---|---|
| Screen side margin | `Space.gutter` (20) on every screen, sheet and card row |
| Between sections (title + its content) | `Space.xl` (32) |
| Section title to its content | `Space.s` (12) |
| Between cards in a list or grid | `Space.m` (16) |
| Inside a card or panel | `Space.l - Space.xxs` (20) all round |
| Between rows inside a card | `Space.s` (12) vertical padding per row, hairline between |
| Label under a number | `Space.xxs` (4) |
| Icon to its text | `Space.xs` (8) |
| Bottom of a scroll view | clears the tab bar or bottom bar plus `Space.l` (24) |
| Card radius | `Radius.card` (28); small tiles `Radius.tile` (20); wells `Radius.well` (16); sheets `Radius.sheet` (40) |
| Touch targets | at least 44 x 44 pt |

Same element, same spacing, on every screen. No one-off magic numbers.
