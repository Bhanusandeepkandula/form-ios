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

## 4. Navigation

Native `TabView` only (no custom pill): Today, Overview, Recipes, You, with FILLED SF Symbols.
Coach is a separate round button detached to the side of the tab bar (iOS 26
`Tab(role: .search)`), and a normal tab before iOS 26. The system tab bar sets the bottom safe
area, so screens never add their own bottom padding for it. The Coach composer (attach, text
field, send) sits above the keyboard and is never covered by the tab bar.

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
