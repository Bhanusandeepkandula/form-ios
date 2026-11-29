# FORM v4 revamp: shared brief for parallel agents

Branch `revamp/v4` in `/home/user/form-ios`. Read this whole file, then `DESIGN.md` (v3, which v4 replaces where this file says so), `docs/AGENT_BRIEF.md` (hard rules still apply) and `docs/DECISIONS.md`.

## 0. Owner's direction (2026-11-29, overrides DESIGN.md v3 where they conflict)

The owner reviewed the app on their iPhone and wants:
1. **GO Club's design language, feel and font.** Saturated colour canvas, white sheets rising from the bottom, huge numerals, tall capsule bar charts, round glass controls, pastel insight cards with short witty data sentences, editorial illustrations, soft gradients ("they used white and some gradient"). Typeface: **Space Grotesk** (GO Club's face, verified by rendering; OFL licence, free to bundle).
2. **Simple.** "The app has too much going on." Minimal UI, minimal flow, **minimal nav bar icons** (3 tabs, not 5). Super clean, with GO Club's white sheets on the blue canvas. (Voice dictation turned "GO Club" into "Google" in some of the owner's messages: every "Google design" means GO Club's design. The owner wants it to match GO Club, not Google.)
2b. **Nutrition first-class.** Better nutrition UI with proper illustrations and a clear step-by-step logging flow; research how the best nutrition apps do it and take the best of the best, expressed in the GO Club language.
3. **Every tracker in one app:** steps, water, food/calories, exercise, sleep, plus the AI coach.
4. **Themes.** Not only blue/white/yellow: several colour themes, each with a matching **alternate app icon**. A better primary app icon in the spirit of the developer Arkade Club's icons (GO Club, Box Box Club, Reflex Club, PitWall Club), but original.
5. **New onboarding**, clean and short, with illustrations.
6. **Professional illustrations everywhere**: food dishes, food logging, empty states, onboarding, coach.
7. **AI coach (OpenAI)** that is interactive, helps, can respectfully debate, and returns **well-structured data the app renders as native cards** (stats, charts, meals, actions), including photo (meal scan) flows. Proper prompts. A lighter model option.
8. **Proper keyboard handling everywhere** (dismiss on scroll/tap, Done, fields never covered).
9. **Notifications, Live Activities (Dynamic Island) and widgets** properly designed in the app's language.
10. **Pull-up fun fact**: at the bottom of any screen, pushing past the end (rubber-band overscroll, even when the page does not scroll) reveals a small witty fun fact under the content.
11. **Fix contrast bugs.** Example from the owner's phone: a "Done" button with yellow-green text on white glass. Root cause: `MainTabView` applies `.tint(Palette.volt)` app-wide, so system controls on white surfaces (keyboard toolbar, sheets, alerts) inherit volt. Accent colour must always follow the surface.
12. **Foldable iPhone ("iPhone Duo", iOS 27.1 SDK) support**, low priority: adaptive layout that is excellent at every width.

IP rule (DESIGN.md "Never" list still applies): take GO Club's *language* (layout rhythm, type, colour energy, component shapes), never its logo, "GO"/"GO+" marks, racetrack rings motif, mascot, stickers, illustrations, 3D renders or copy text. Every name, mark, illustration and sentence in FORM is original. Apple Guideline 4.1 (copycats) rejects look-alikes, and originality is what design awards reward.

## 1. Information architecture v4

**Tabs (5, custom floating glass pill; system tab bar hidden):** `Today` (`sun.max`), `Overview` (`chart.bar.xaxis`), `Recipes` (`book.closed`, added at the owner's request), `Coach` (`bubble.left.and.text.bubble.right`), `You` (`person.crop.circle`); `-tab` also accepts `overview` and `recipes`. Tab bar tint must not leak into sheets (see §3.1).

**Today** is a horizontal pager of five tracker pages, in this order: **Steps → Water → Food → Exercise → Sleep**. Swipe between them; a tiny tracker switcher at the top shows where you are and jumps on tap. Each page follows the same `TrackerPage` anatomy (§4.2), modelled on GO Club's steps screen:
- Canvas (theme colour; Sleep uses the theme's night canvas) with a top bar: period pill (`Day / Week / Month` menu) on the left, tracker switcher in the middle, a round glass "trends" button on the right.
- Hero: a tall capsule bar chart (or the page's hero visual: water bottle, sleep stages).
- A row of two or three hero chips under the chart (goal, percent complete).
- A white sheet rising from the bottom (40pt top corners) with the hero number (huge), a short label ("Steps · Today"), one primary action pill ("+ Add", "Start walk", "Log meal", "Log workout", "Log sleep") and three sub-stats.
- Below the sheet header, in the same white sheet: at most three pastel insight cards and one list (today's meals, workouts...). Nothing else.
- Bottom overscroll reveals the fun fact.

Deep features move under their tracker instead of owning a tab: Food page links to Recipes, Weekly plan, Groceries, Meal prep, Restaurant estimate, Scan. Exercise page links to Program, Exercise library, History, Live workout. Sleep page links to Recovery/readiness. Water page links to reminders.

**Coach**: chat (§6).

**You**: profile header, streak dot-calendar, goals, Journey (weight trend, body, progress photos, journal, weekly review), History, and Settings (Appearance: theme + app icon, Apple Health sources and sync, Reminders, Coach and OpenAI key, Units, Privacy centre, Account, About).

Deep-link mapping (`PlatformRouter.Destination` is unchanged): `today`→Today/Steps (`request .water`→Water page), `nutrition`→Today/Food, `training`→Today/Exercise, `journey`→You, `coach`→Coach.

## 2. Visual language v4

### 2.1 Themes (six), with matching app icons
Each theme defines the canvas family. Panels (white sheets/cards) stay shared. All pairs below were measured (WCAG 2.x); keep them.

| ThemeID | Name | canvas light | on canvas | accent on canvas / onAccent | panelAccent (text on white) | canvas dark | on dark | accent dark / onAccent | panelAccent dark | night canvas / night accent |
|---|---|---|---|---|---|---|---|---|---|---|
| `cobalt` (default) | Cobalt | `#3124F6` | `#FFFFFF` (7.74) | `#EEFF3A` / `#0B0A1F` | `#3124F6` | `#2419D6` | white | `#EEFF3A` / `#0B0A1F` | `#EEFF3A` | `#100C52` / `#C7B8FF` |
| `daylight` | Daylight | `#EEF3FF` | `#0B0A1F` (17.5) | `#1A5FE0` / `#FFFFFF` | `#1A5FE0` | `#0E1630` | white | `#8AB4FF` / `#0B0A1F` | `#8AB4FF` | `#0E1630` / `#8AB4FF` |
| `ember` | Ember | `#FF5A1F` | `#0B0A1F` (6.25) | `#0B0A1F` / `#FFFFFF` | `#C2410C` | `#A8360B` | white | `#FFE1CF` / `#0B0A1F` | `#FF8A5B` | `#2B0D04` / `#FF8A5B` |
| `jade` | Jade | `#16C47F` | `#0B0A1F` (8.57) | `#0B0A1F` / `#FFFFFF` | `#0B7A50` | `#0B7A50` | white | `#B8FFDC` / `#0B0A1F` | `#5BE3A9` | `#03281A` / `#5BE3A9` |
| `berry` | Berry | `#C2106A` | `#FFFFFF` (5.87) | `#FFD3E8` / `#0B0A1F` | `#C2106A` | `#8E0B4D` | white | `#FFD3E8` / `#0B0A1F` | `#FF8EC0` | `#2E0619` / `#FF8EC0` |
| `midnight` | Midnight | `#111114` | `#FFFFFF` | `#EEFF3A` / `#0B0A1F` | `#3124F6` | `#000000` | white | `#EEFF3A` / `#0B0A1F` | `#EEFF3A` | `#000000` / `#C7B8FF` |

Minimum opacity of the on-canvas colour for **secondary text** (4.5:1) and for **muted chart bars/tracks** (3:1), measured:
cobalt 0.72/0.52 (dark 0.64/0.47) · daylight 0.57/0.45 (dark 0.46/0.34) · ember 0.75/0.55 (dark 0.77/0.55) · jade 0.66/0.50 (dark 0.88/0.61) · berry 0.85/0.63 (dark 0.65/0.48) · midnight 0.45/0.33 (dark 0.46/0.36) · every night canvas 0.47/0.35. Use at least these; tertiary text uses the secondary value (no third, fainter tier on canvas).

Panels (shared): keep v3 panel tokens (`surface`, `elevated`, `hairline`, `ink`, `inkSecondary #5A5975`, `inkTertiary #6B6A86`, `attention`, `success`). Dark panels: cobalt keeps its navy; other themes use a neutral near-black `#16161C` / elevated `#222229` / hairline `#2E2E36`.

**Pastels** for insight cards (same in light and dark, always ink text; inkSecondary passes 5.1+ on all): lemon `#FFF59A`, pistachio `#D4F7A8`, mint `#C9F5E0`, blush `#FFD9E6`, lilac `#E3DCFF`, sky `#D4ECFF`, peach `#FFE1CF`.

**Gradients (new in v4, owner's direction):** soft radial glows on the canvas only, never under body text that would drop below its contrast minimum, never on panels: (a) streak/celebration glow (accent at 55 % → clear, plus a warm `#FF6A2B` glow bottom-left at 45 %), (b) Sleep dusk (night canvas → 12 % lighter at the top of the hero), (c) app icons. Pastel cards stay flat.

### 2.2 Typography: Space Grotesk
Bundle static TTFs `SpaceGrotesk-Regular/Medium/SemiBold/Bold.ttf` (+ `OFL.txt`) in `ios/FORM/Resources/Fonts/`, registered in both the app and widget extension (`UIAppFonts`). Every role uses `Font.custom(name, size:, relativeTo:)` so Dynamic Type still scales. `TextStyle` names stay; values change:

| Role | Weight | Size | relativeTo |
|---|---|---|---|
| `numeralHero` (sheet hero number) | Bold | 88 | largeTitle (scaled, min scale 0.5) |
| `display` (new: "Streaks"-style section heads, onboarding titles) | Bold | 48 | largeTitle |
| `numeralLarge` | Bold | 44 | largeTitle |
| `largeTitle` | Bold | 34 | largeTitle |
| `title` | Bold | 28 | title |
| `numeralMedium` | SemiBold | 28 | title2 |
| `sectionTitle` | SemiBold | 22 | title3 |
| `headline` | SemiBold | 17 | headline |
| `body` | Regular | 17 | body |
| `callout` | Regular | 15 | subheadline |
| `footnote` | Regular | 13 | footnote |
| `caption` | Medium | 12 | caption |

Numerals: `.monospacedDigit()` where values update in place; the curved-flag "1" is part of the look. Units one step down in Medium. Tracking: -1 % only on numerals 44pt and up (Space Grotesk is wide at display sizes); nothing else is tracked. Copy rules from v3 stay: sentence case, no em dashes, no eyebrows, no colons joining clauses.

### 2.3 Shapes, spacing, motion
Spacing 4 · 8 · 12 · 16 · 24 · 32 · 48, gutter 20. Radii: sheet 40 (top corners), card 28, tile 20, well 16, chip 12, capsule. Glass circle controls 48pt, pills 44pt tall. Dashed hairlines (1pt, 4/4) separate rows inside grouped panels (GO Club style). Touch targets ≥ 44pt. Motion as v3 plus: capsule bars grow from the baseline with 30 ms stagger; numbers roll (`.numericText()`); logging success = success haptic + brief bar bounce; fun-fact reveal = light haptic when it crosses its threshold. Reduce Motion: no grow/bounce/confetti; Reduce Transparency: glass becomes solid; Increase Contrast: hairlines become solid 1pt ink 30 %.

### 2.4 Illustration system (owners: illustration agents)
Two families, one palette, so everything feels like one hand:
- **Scenes** (onboarding, empty states, coach, tips, celebrations): editorial ink drawings. Confident black ink shapes (brush-like variable width, drawn as filled paths, not uniform strokes), flat spot fills, generous negative space, small motion marks and sparkles. Simple, friendly people (diverse skin tones `#F6C7A4 #D9925F #8D5A3B #5B3A29`), no detailed faces (dot eyes or none).
- **Food & objects** (dishes, water vessels, logging states): 3/4 top view, flat colour with **one** soft gradient highlight, ink accents only where they help legibility, same plate/bowl family, light from top-left, soft contact shadow, readable at 44pt.
- Palette: ink `#0B0A1F`, paper `#F6F4EE`, cobalt `#3124F6`, volt `#EEFF3A`, ember `#FF6A2B`, pink `#FF5FA2`, mint `#3DDC97`, sky `#7DE3FF`, plus natural food colours. Illustrations never depend on the theme colour; they sit on white sheets, paper cards or the canvas.
- **Xcode-safe SVG only**: `path, rect, circle, ellipse, polygon, line, g`, `fill`, `stroke`, `opacity`, `transform`, `linearGradient`, `radialGradient`. No filters, masks, patterns, `<style>`, CSS classes, `<text>`, `<use>` or external refs. Imagesets: `"preserves-vector-representation": true`, single universal SVG. Keep each file small (< 25 KB).

### 2.5 Voice
Short, warm, a little cheeky, never shaming ("Plot twist" energy is fine, mocking the person is not). Numbers first. Fun facts must be true; prefer well-established facts and avoid precise claims you cannot source.

### 2.6 Accessibility (Apple Design Award "Inclusivity" bar)
Contrast as above (text 4.5:1, large text and charts 3:1). Never colour alone: status has a word or symbol. Dynamic Type to AX5: hero numbers scale down by `minimumScaleFactor`, stat rows stack vertically at accessibility sizes. VoiceOver: charts expose values (`accessibilityChartDescriptor` / per-bar labels like "Monday, 3,214 steps"), pages announce tracker and value, every control labelled; tracker switcher is adjustable. Keyboard: see §3.3.

## 3. Cross-cutting rules

### 3.1 Tint follows the surface
No app-wide `.tint(Palette.volt)`. The tab bar gets its tint locally. Sheets, alerts, menus, keyboard toolbars and anything on white use `panelAccent` (or system default). Volt or a light accent is only ever drawn on the canvas.

### 3.2 Pull-up fun fact
`View.funFactFooter(_ topic: FunFactTopic)` on any vertical scroll view (TrackerPage applies it automatically). Uses `.scrollBounceBehavior(.always)` so it works on short pages; reads `onScrollGeometryChange` (iOS 18) to measure bottom overscroll; reveals one fact line under the content, scaled/faded in, fires a light haptic at 56pt, advances to the next fact after each full reveal (index persisted per topic). The area revealed matches the surface behind the end of the content (white under sheets). Topics: steps, water, food, exercise, sleep, coach, you, general. About 10 original, true facts per topic.

### 3.3 Keyboard
Every scroll view with fields: `.scrollDismissesKeyboard(.interactively)`. Every screen with fields: tap on empty background dismisses. Numeric fields: keyboard toolbar with "Done" (system tint, never volt) and next/previous when there are several. `@FocusState` with `.submitLabel(.next/.done)` chaining. Bottom composers/actions use `.safeAreaInset(edge: .bottom)` or `.safeAreaBar` so the keyboard never covers them; content scrolls the focused field into view. No fixed heights that break when the keyboard appears.

### 3.4 Adaptive layout (iPhone Duo, low priority but free if done right)
No `UIScreen.main`, idiom or orientation branches for layout. Read width from the container (`containerRelativeFrame`, `onGeometryChange`, `ViewThatFits`, `horizontalSizeClass`). Content max width 680 centred (`readableWidth()`); `TrackerPage` puts hero and sheet side by side from ~700pt wide. Read `/home/user/skills/swiftui-iphone-duo/SKILL.md` and its `reference.md` before touching layout.

## 4. Contracts (exact names; implement or call as written)

### 4.1 Theme (owner: design-system agent)
`ios/FORM/Platform/Shared/ThemeTokens.swift` (compiled into app **and** widget extension, Foundation + SwiftUI only):
```swift
enum ThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case cobalt, daylight, ember, jade, berry, midnight
    var id: String { rawValue }
    var displayName: String            // "Cobalt", "Daylight", ...
    var alternateIconName: String?     // nil for cobalt, else "AppIcon-Daylight", "AppIcon-Ember", ...
    var previewImageName: String       // "IconPreview/Cobalt" ... (asset from the brand agent)
    static var current: ThemeID { get } // App Group UserDefaults (group.app.form.coach), key "form.theme", default .cobalt
}
struct ThemeColors: Sendable { /* canvas, onCanvas, onCanvas2, track, accent, onAccent, panelAccent, night, nightAccent ... light/dark hex */ }
extension ThemeID { var colors: ThemeColors { get } }
```
`ios/FORM/DesignSystem/Theme.swift`: `@MainActor @Observable final class ThemeStore { static let shared; private(set) var theme: ThemeID; func select(_ theme: ThemeID) async }` (persists, calls `UIApplication.shared.setAlternateIconName`, reloads widget timelines). The root view applies `.id(ThemeStore.shared.theme)` so `Palette` (now computed `static var`s reading `ThemeID.current`) refreshes everywhere. `Palette` keeps every v3 name; new: `Palette.canvasNight`, `Palette.nightAccent`, `Palette.glowWarm`, `Pastel` enum (`lemon pistachio mint blush lilac sky peach`, `var color: Color`). `SurfaceTone` gains `.night` (Sleep canvas); all `tone.*` work on it.

### 4.2 Components (owner: design-system agent; everyone else calls them)
```swift
enum Tracker: String, CaseIterable, Identifiable, Sendable {
    case steps, water, food, exercise, sleep
    var id: String { rawValue }
    var title: String                 // "Steps", "Water", "Food", "Exercise", "Sleep"
    var symbol: String                // "shoeprints.fill", "drop.fill", "fork.knife", "flame.fill", "moon.zzz.fill"
    var usesNightCanvas: Bool         // true for .sleep
    var funFactTopic: FunFactTopic
}
enum TrackerPeriod: String, CaseIterable, Identifiable, Sendable { case day, week, month; var id: String { rawValue }; var title: String }
@MainActor @Observable final class TrackerSelection { var current: Tracker = .steps }   // put in the environment by MainTabView

struct TrackerPage<Hero: View, Sheet: View>: View {
    init(tracker: Tracker,
         period: Binding<TrackerPeriod>? = nil,
         onTrends: (@MainActor () -> Void)? = nil,
         @ViewBuilder hero: () -> Hero,
         @ViewBuilder sheet: () -> Sheet)
}
struct TrackerAction { init(title: String, systemImage: String, accessibilityID: String, perform: @escaping @MainActor () -> Void) }
struct TrackerHeadline: View {   // first thing inside the sheet
    init(value: String, unit: String? = nil, label: String, provenance: Provenance? = nil, action: TrackerAction? = nil)
}
struct TrackerStatItem: Identifiable, Sendable { let id: String; init(value: String, unit: String? = nil, label: String) }
struct TrackerStats: View { init(_ items: [TrackerStatItem]) }         // 3-up, stacks at accessibility sizes
struct HeroChip: Identifiable, Sendable { let id: String; init(symbol: String, value: String, label: String) }
struct HeroChips: View { init(_ chips: [HeroChip]) }                    // row under the hero chart, on canvas
struct CapsuleBarChart: View {                                          // hero chart on canvas
    init(values: [Double?], labels: [String], highlightIndex: Int? = nil, goal: Double? = nil,
         unit: String, format: @escaping @Sendable (Double) -> String)
}
struct PastelCard<Content: View>: View { init(_ pastel: Pastel, @ViewBuilder content: () -> Content) }
struct GroupedPanel<Content: View>: View { init(_ title: String?, @ViewBuilder content: () -> Content) }  // tinted container + white card, dashed hairlines between rows
struct SettingsRow<Accessory: View>: View { init(symbol: String, title: String, @ViewBuilder accessory: () -> Accessory) }
struct DashedHairline: View { init() }
struct GlowBackground: View { enum Style { case streak, dusk }; init(_ style: Style) }
enum FunFactTopic: String, CaseIterable, Sendable { case steps, water, food, exercise, sleep, coach, you, general }
extension View {
    func funFactFooter(_ topic: FunFactTopic) -> some View
    func keyboardDoneButton() -> some View      // keyboard toolbar Done, system tint
    func dismissesKeyboardOnTap() -> some View
    func readableWidth(_ max: CGFloat = 680) -> some View
    func formSheetStyle() -> some View          // logging sheets: detents, drag indicator, 40pt corners, panel tone, panelAccent tint
}
```
Existing v3 components keep their names and call sites (`ScreenScroll`, `Panel`, `PrimaryButton`, `SecondaryButton`, `GlassIconButton`, `RulerGauge`, `CapsuleColumns`, `HairlineHistogram`, `WeightTrendChart`, `BigStat`, `ProvenanceTag`, `Notice`, `ContentStateView`, `ChoiceRow`, `ChoiceChip`, `FlowLayout`, `FieldLabel`, `DemoBanner`, `.bottomBar`, `.formNavigationSubtitle`, `Numeral`, `Format`) and are restyled to v4 internally.

### 4.3 Screens (each owner builds exactly these, parameterless unless noted)
- `TodayView()` (today agent): the tracker pager. Hosts `StepsTrackerPage()`, `WaterTrackerPage()` (today agent), `FoodTrackerPage()` (food agent), `ExerciseTrackerPage()` (exercise/sleep agent), `SleepTrackerPage()` (exercise/sleep agent). Pages read `AppModel`, `modelContext` and the environment themselves.
- `CoachView(host:)` keeps its current signature (AI agent).
- `YouView()` in `ios/FORM/You/YouView.swift` (onboarding/you agent). `OnboardingRootView` keeps its signature `OnboardingRootView { profile, demo in }`.
- `MainTabView` (design-system agent) wires Today, Coach, You and the deep-link mapping in §1.

### 4.4 Platform (owner: platform agent; today and exercise/sleep agents call these)
`ios/FORM/Platform/LiveActivityDrivers.swift`:
```swift
@MainActor final class WalkActivityDriver { static let shared: WalkActivityDriver; var isRunning: Bool { get }
    func start(goalSteps: Int, stepsSoFar: Int); func update(steps: Int, distanceMeters: Double); func end() }
@MainActor final class BedtimeActivityDriver { static let shared: BedtimeActivityDriver; var isRunning: Bool { get }
    func start(bedtime: Date, wake: Date); func end() }
```
Existing `LiveWorkoutActivityDriver` and `LiveMealPrepActivityDriver` keep their APIs. After any log, feature code keeps calling the existing `PlatformSync.writeSnapshot(...)` / `writeWaterSnapshot(...)`; the platform agent extends `WidgetSnapshot` with steps, food, exercise, sleep and theme.

### 4.5 Asset names (illustration agents create; feature agents reference)
Asset catalog `ios/FORM/Resources/Assets.xcassets`. Folders provide namespaces, so names are `Folder/name`.
- **Food/** (food art agent). Keep the 13 existing names (`roti chicken egg dosa dal fish rice curry oats idli snack greens curd`) redrawn, and add: `sambar upma poha paratha biryani paneer chole rajma khichdi pongal vada chapati-curry salad fruit banana apple milk chai coffee smoothie yogurt-bowl sandwich pasta pizza burger noodles soup sweets nuts protein-shake`.
- **Logging/** (food art agent): `scan-plate` (camera framing a plate), `search-bowl`, `meal-logged` (success), `empty-plate`, `water-cup` (150 ml), `water-glass` (250), `water-bottle` (500), `water-flask` (750), `water-empty`.
- **Scenes/** (brand agent): `onboard-welcome`, `onboard-health`, `onboard-body`, `onboard-goal`, `onboard-reminders`, `onboard-theme`, `onboard-ready`, `coach-hello`, `coach-thinking`, `empty-steps`, `empty-exercise`, `empty-sleep`, `celebrate`, `tip-water`, `tip-steps`, `tip-sleep`, `tip-food`.
- **IconPreview/** (brand agent): `Cobalt Daylight Ember Jade Berry Midnight` (180 px PNG of each app icon for the theme picker).
- App icons (brand agent): `AppIcon` (Cobalt, primary) and `AppIcon-Daylight`, `AppIcon-Ember`, `AppIcon-Jade`, `AppIcon-Berry`, `AppIcon-Midnight`; each 1024 px with iOS 18 dark and tinted variants. The design-system agent adds `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` and `ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS: YES` to `project.yml`.

### 4.6 AI coach contract (owner: AI agent)
Documented in `docs/revamp/AI_COACH.md` by the AI agent: the structured reply schema (blocks: text, metric, chart, meal, plan, choices, action, proposal, warning, follow-ups), prompts v2, model configuration (standard and lite), the context pack, image flows, debate behaviour and safety.

## 5. Ownership (only edit files in your area; anything else goes under "Integration needed")

| Agent | Owns |
|---|---|
| design-system | `ios/FORM/DesignSystem/**`, `ios/FORM/App/**`, `ios/FORM/Shell/MainTabView.swift`, `ios/FORM/Resources/Fonts/**`, `ios/FORM/Platform/Shared/ThemeTokens.swift`, `ios/project.yml`, `DESIGN.md`, `ios/FORM/Resources/Assets.xcassets/AccentColor.colorset`, `LaunchBackground.colorset` |
| today | `ios/FORM/Today/**`, `ios/FORM/Steps/**` (new), `ios/FORM/Water/**`, `ios/FORM/Services/HealthKitService.swift`, `ios/FORM/Persistence/WaterLog.swift`, FormCore files prefixed `Steps`/`Water` |
| food | `ios/FORM/Nutrition/**`, `ios/FORM/Scan/**`, FormCore nutrition/recipe/grocery/mealprep/restaurant files and new files prefixed `Food` |
| exercise-sleep | `ios/FORM/Training/**`, `ios/FORM/Recovery/**`, FormCore training/recovery files and new files prefixed `Exercise`/`Sleep` |
| ai | `ios/FORM/Coach/**`, `ios/FORM/Networking/**`, `prompts/**`, `backend/**`, `contracts/openapi.json`, FormCore `Coach*` files and their tests, `docs/revamp/AI_COACH.md` |
| onboarding-you | `ios/FORM/Onboarding/**`, `ios/FORM/You/**` (new), `ios/FORM/Journey/**`, `ios/FORM/History/**`, `ios/FORM/Privacy/**`, `ios/FORM/Shell/AccountView.swift`, `ios/FORM/Shell/ProfileSheet.swift` |
| platform | `ios/FORMWidgets/**`, `ios/FORM/Platform/**` (except `Shared/ThemeTokens.swift`), `ios/FORMWatch/**`, FormCore widget/reminder files |
| food-art | `ios/FORM/Resources/Assets.xcassets/Food/**`, `.../Logging/**`, `design/illustrations/food/**`, `design/illustrations/logging/**` |
| brand | `ios/FORM/Resources/Assets.xcassets/AppIcon*.appiconset`, `.../IconPreview/**`, `.../Scenes/**`, `ios/FORMWatch/Resources/Assets.xcassets/AppIcon.appiconset`, `design/brand/**`, `design/illustrations/scenes/**` |

Shared and read-only for everyone: `ios/FORM/Persistence/**` (except WaterLog for today), `ios/Packages/FormCore/Package.swift`, `.github/**`, `README.md`, `ios/FORMUITests/**` (the lead updates UI tests after integration; keep existing `accessibilityIdentifier`s where the control survives and list new ones in your report).

## 6. Working method
- **No git commits, no branch changes, no pushes.** Others work in this checkout at the same time. The lead integrates and commits.
- Swift toolchain (Linux, Swift 6.2.1): `export PATH=/home/user/toolchains/swift-6.2.1-RELEASE-ubuntu24.04/usr/bin:$PATH`. Syntax-check every Swift file you touch: `swiftc -parse file1.swift file2.swift`. If you touch FormCore: `cd ios/Packages/FormCore && swift build --scratch-path /home/user/.build-<your-agent> && swift test --scratch-path /home/user/.build-<your-agent>` (your own scratch path so parallel agents never collide). SwiftUI/UIKit/HealthKit/WidgetKit do not exist on Linux, so re-read every file for types, imports, `@MainActor` isolation, `Sendable` and closure types before you finish. The first real compile happens on GitHub's macOS runner (Xcode 27, iOS 27 SDK; iOS 18 minimum; gate iOS 26+ APIs with `#available`).
- Skills: an iOS skill library is installed at `/home/user/skills/<name>/SKILL.md` (read the ones for your area, for example `swiftui-pro`, `swiftui-liquid-glass`, `swift-charts`, `healthkit`, `widgetkit`, `live-activity-generator`, `app-intents`, `push-notifications`, `ios-accessibility`, `swiftui-iphone-duo`, `unslop-ui`, `typography`, `onboarding-generator`, `permission-priming`, `streak-tracker`, `swiftui-animation`, `swiftdata-pro`, `swift-concurrency-pro`). Also use the `anthropic-skills:ponytail` skill (smallest complete change, no over-engineering) via the Skill tool for code.
- Visual references (study the language, copy nothing): the owner's GO Club screenshots are listed in `/tmp/claude-0/-home-user/8ccd6553-18c2-5eb5-aa61-f62a93d2db36/scratchpad/REFERENCES.md`. Open the images with the Read tool.
- Previews: Chromium + Playwright are installed (`require('playwright')`, `NODE_PATH=$(npm root -g)`), ImageMagick `convert`/`montage` too. Use them to look at your SVGs and mockups.

## 7. Final report (your last message)
1. Files created/changed. 2. What you verified and how (commands and results); what is unverified. 3. **Integration needed**: exact edits for files you do not own. 4. New accessibility identifiers. 5. Known gaps.
