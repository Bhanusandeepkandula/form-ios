# Build brief for parallel agents (phases 2 to 8)

Product brief: `/root/.claude/uploads/0b25a803-7835-5cd8-b00e-e96034851394/50456c73-FORM_Master_Development_Prompt.md` (read the sections for your area).
Design: `DESIGN.md` (v3). Decisions and researched facts: `docs/DECISIONS.md`. Read both before writing UI.

## Hard rules
- **Ownership.** Only create or edit files inside the paths your task lists. Never edit shared files:
  `ios/project.yml`, `ios/FORM/App/*`, `ios/FORM/Shell/*`, `ios/FORM/Persistence/*`, `ios/FORM/DesignSystem/*`,
  `ios/FORM/Services/HealthKitService.swift`, `ios/Packages/FormCore/Package.swift`, existing FormCore files, `.github/*`, `README.md`, `DESIGN.md`.
  If you need a change there, describe it exactly in your final report under **Integration needed** (file, code to add).
- **No git commits.** Other agents work in the same checkout. The lead integrates and commits.
- **No compiler here.** There is no Swift toolchain in this container; iOS code first compiles on GitHub's macOS runner. Write conservative, current SwiftUI (iOS 18 minimum, Swift 6 strict concurrency, Xcode 27 / iOS 27 SDK). Gate iOS 26 APIs with `if #available(iOS 26.0, *)`. Re-read every file you write for type errors, missing imports, `@MainActor` isolation and closure types before you finish.
- **Swift 6 patterns that compile:** `@MainActor @Observable final class` for models; store closures as `@MainActor () -> Void`; no `static let` of non-Sendable types (use computed `static var`); `@State` classes with a default value only (no assignment in `init`); SwiftData `@Model final class` with `@Attribute(.unique) var id: UUID`.
- **Pure logic goes in FormCore** (`ios/Packages/FormCore/Sources/FormCore/<YourArea>*.swift`, Foundation only, `public`, `Sendable`), with Swift Testing tests in `ios/Packages/FormCore/Tests/FormCoreTests/<YourArea>Tests.swift`. Keep file names prefixed by your area so nothing collides.
- **Honest data.** Never invent measurements. Estimates carry `Provenance.estimated`; missing is `nil`. Planned meals/workouts are never counted as done. Food values must cite a source (USDA FoodData Central fdcId); values not fetched live are marked `verified: false`.
- **Safety beats deadlines.** No starvation, no compensatory exercise, no doubling missed sessions, no AI diagnosis. Emergency symptoms show the standard urgent-care line.

## Design system (use it, don't restyle)
- Colours via `@Environment(\.surfaceTone) private var tone` then `tone.ink`, `tone.ink2`, `tone.ink3`, `tone.accent`, `tone.onAccent`, `tone.attention`, `tone.track`, `tone.hairline`, `tone.unselected`, `tone.muted`. Screens sit on the blue canvas (`ScreenScroll` sets `.tone(.canvas)`), detail sits in `Panel(title:subtitle:) { }` (sets `.tone(.panel)`). Inside a panel built by a parent view, prefer `.foregroundStyle(.primary/.secondary/.tertiary)` or a child `View` struct that reads `tone` itself. Static tokens: `Palette.*`, `Space.*`, `Radius.*`, `Size.*`, `Motion.*`.
- Type: `.textStyle(.largeTitle | .title | .sectionTitle | .headline | .body | .callout | .footnote | .caption | .numeralHero | .numeralLarge | .numeralMedium)`. Numbers via `Numeral(value:unit:style:)`. No `.font(.system(size:))` on text, no tracking, no uppercase.
- Components available: `ScreenScroll`, `Panel`, `RulerGauge`, `CapsuleColumns`, `HairlineHistogram`, `WeightTrendChart`, `BigStat`, `ProvenanceTag`, `Notice(text:isAttention:)`, `ContentStateView`, `ChoiceRow`, `ChoiceChip`, `FlowLayout`, `FieldLabel`, `PrimaryButton`, `SecondaryButton`, `GlassIconButton`, `.bottomBar { }`, `.formNavigationSubtitle(_:)`, `DemoBanner`, `Format.number/compact/range`.
- Screens: `NavigationStack { ScreenScroll { summary } content: { Panel… } .navigationTitle("…") .toolbarColorScheme(.dark, for: .navigationBar) }`. Toolbar buttons use plain symbols (`plus`, not `plus.circle`).
- **Copy (unslop-ui):** sentence case everywhere including buttons; no em dashes (use a period or comma; en dash only in ranges like 2,200–2,400); no colons joining two clauses; no eyebrow labels; no decorative icons; one short line beats a paragraph; empty states say what to do next in one plain sentence.
- Motion: springs from `Motion`, `.contentTransition(.numericText())` on numbers, respect `accessibilityReduceMotion`. Every interactive element ≥ 44pt and has an accessibility label; give testable controls an `accessibilityIdentifier`.

## Existing code to read first
`ios/FORM/App/AppModel.swift` (profile, plan, demo mode), `ios/FORM/Persistence/Logs.swift` (SwiftData `WeightLog`, `MealLog`), `ios/Packages/FormCore/Sources/FormCore/*` (engine), `ios/FORM/Today/TodayView.swift` and `ios/FORM/Journey/JourneyView.swift` (reference screens).

## Final report (your last message)
1. Files created (paths).
2. What works and how you verified it (tests run, reasoning checks). Say plainly what is unverified.
3. **Integration needed**: exact edits for shared files (SwiftData models to register in `Store.models`, tab or navigation wiring, `project.yml` targets/entitlements/Info.plist keys, `AppModel` additions).
4. Known gaps.
