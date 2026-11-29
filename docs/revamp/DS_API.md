# FORM v4 design-system API (final signatures)

Owner: design-system agent. Code against this file. Everything below exists in `ios/FORM/DesignSystem/**` or `ios/FORM/Platform/Shared/ThemeTokens.swift` exactly as written. All v3 names (`ScreenScroll`, `Panel`, `PrimaryButton`, `SecondaryButton`, `GlassIconButton`, `RulerGauge`, `CapsuleColumns`, `HairlineHistogram`, `WeightTrendChart`, `BigStat`, `ProvenanceTag`, `Notice`, `ContentStateView`, `ChoiceRow`, `ChoiceChip`, `FlowLayout`, `FieldLabel`, `DemoBanner`, `StepCapsules`, `SymbolTile`, `SectionHeader`, `StatTile`, `TileGrid`, `QuickActionRow`, `InsightCard`, `Sparkline`, `RingStack`, `RingLegendRow`, `HeroCard`, `.bottomBar`, `.formNavigationSubtitle`, `.formSheet(detents:)`, `Numeral`, `Format`, `TextStyle(textStyle:weight:design:displaySize:monospacedDigits:)`) keep their signatures and are restyled internally.

## 1. Fonts (Space Grotesk, OFL)

Files: `ios/FORM/Resources/Fonts/SpaceGrotesk-{Regular,Medium,SemiBold,Bold}.ttf` + `OFL.txt`, registered with `UIAppFonts` in the app **and** the widget extension.

| Weight | PostScript name | Swift |
|---|---|---|
| Regular 400 | `SpaceGrotesk-Regular` | `FormFont.regular` |
| Medium 500 | `SpaceGrotesk-Medium` | `FormFont.medium` |
| SemiBold 600 | `SpaceGrotesk-SemiBold` | `FormFont.semibold` |
| Bold 700 | `SpaceGrotesk-Bold` | `FormFont.bold` |

```swift
// ThemeTokens.swift (app + widgets)
enum FormFont {
    static let regular = "SpaceGrotesk-Regular"
    static let medium = "SpaceGrotesk-Medium"
    static let semibold = "SpaceGrotesk-SemiBold"
    static let bold = "SpaceGrotesk-Bold"
    /// Dynamic Type scaled Space Grotesk. Widgets use this directly.
    static func font(_ weight: Font.Weight = .regular, size: CGFloat, relativeTo: Font.TextStyle = .body) -> Font
}
```
In the app always use `.textStyle(...)` instead.

## 2. Typography

`.textStyle(_:)` roles (all Space Grotesk, all scale with Dynamic Type through `relativeTo`):
`.numeralHero` (Bold 88) · `.display` (Bold 48, new) · `.numeralLarge` (Bold 44) · `.largeTitle` (Bold 34) · `.title` (Bold 28) · `.numeralMedium` (SemiBold 28) · `.sectionTitle` (SemiBold 22) · `.headline` (SemiBold 17) · `.body` (Regular 17) · `.callout` (Regular 15) · `.footnote` (Regular 13) · `.caption` (Medium 12).

Numerals 44pt and up get -1 % tracking automatically. `Numeral(value:unit:style:color:)` is unchanged. Custom sizes keep working: `TextStyle(textStyle: .largeTitle, weight: .bold, displaySize: 96, monospacedDigits: true)` (the `design:` argument is accepted and ignored; everything is Space Grotesk).

## 3. Themes and colour

```swift
// ios/FORM/Platform/Shared/ThemeTokens.swift (app + widget extension)
enum ThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case cobalt, daylight, ember, jade, berry, midnight
    var id: String { rawValue }
    var displayName: String            // "Cobalt", "Daylight", ...
    var alternateIconName: String?     // nil for cobalt, else "AppIcon-Daylight" ...
    var previewImageName: String       // "IconPreview/Cobalt" ...
    static let appGroup = "group.app.form.coach"
    static let storageKey = "form.theme"
    static var current: ThemeID { get } // App Group defaults, default .cobalt
}
struct ThemeColors: Sendable {
    // Canvas (the theme screen). All Colors are light/dark dynamic.
    let canvas, onCanvas, onCanvas2, track, accent, onAccent, attentionOnCanvas: Color
    // Panels (white sheets/cards)
    let surface, elevated, hairline, panelAccent, onPanelAccent: Color
    // Night canvas (Sleep)
    let night, onNight, onNight2, nightTrack, nightAccent: Color
    // Data series on the canvas (3:1 against it)
    let seriesProtein, seriesMove, seriesSleep: Color
}
extension ThemeID { var colors: ThemeColors { get } }
extension Color {
    init(light: UInt32, dark: UInt32, alpha: CGFloat = 1)
    init(light: UInt32, lightAlpha: CGFloat, dark: UInt32, darkAlpha: CGFloat)
    init(hex: UInt32)
}
```
`onCanvas2` and `track` already carry the measured minimum opacities from brief §2.1 (secondary text 4.5:1, muted bars 3:1).

```swift
// ios/FORM/DesignSystem/Theme.swift (app only)
@MainActor @Observable final class ThemeStore {
    static let shared: ThemeStore
    private(set) var theme: ThemeID
    func select(_ theme: ThemeID) async   // persists, sets the alternate icon, reloads widgets
}
```
`Palette` reads `ThemeStore.shared.theme`, so every view body that draws a token is observed and repaints in place on a theme change (no root re-identification; tabs, navigation and scroll positions are kept). `ThemeStore.select` crossfades from a window snapshot. Read theme colours in view bodies, not in cached state. In onboarding, preview a theme with `theme.colors.*` directly. Widgets can read `ThemeID.current.colors` too (the file is compiled into the extension). Theme picker: `ForEach(ThemeID.allCases) { t in Button { Task { await ThemeStore.shared.select(t) } } label: { Image(t.previewImageName) ... } }`.

**Reading colours.** In views prefer the surface tone: `@Environment(\.surfaceTone) private var tone` then `tone.ink`, `tone.ink2`, `tone.ink3`, `tone.accent`, `tone.onAccent`, `tone.attention`, `tone.track`, `tone.hairline`, `tone.unselected`, `tone.muted`, `tone.background`. Static tokens: `Palette.*` (computed from `ThemeID.current`, every v3 name kept: `canvas canvasTrack onCanvas volt onVolt attentionOnCanvas surface elevated hairline ink inkSecondary inkTertiary panelAccent onPanelAccent attention success seriesEnergy seriesProtein seriesMove seriesSleep`, plus new `onCanvasSecondary canvasNight onNight onNightSecondary nightTrack nightAccent glowWarm`). `Palette.volt` now means "the theme's accent on canvas" (volt on Cobalt, ink on Ember...). Never draw `volt` on white.

```swift
enum SurfaceTone: Sendable { case canvas, panel, night }   // .night = Sleep canvas
extension View { func tone(_ tone: SurfaceTone) -> some View }
enum Pastel: String, CaseIterable, Sendable { case lemon, pistachio, mint, blush, lilac, sky, peach; var color: Color }
```
Pastel cards always use ink text in both modes; `PastelCard` sets `.tone(.panel)` and forces `.colorScheme(.light)` inside the card, so `tone.*`, `Palette.ink*` and `.primary/.secondary` resolve to light values. `InsightCard` (v3) now renders on a pastel too (good = mint, watch = peach, info = sky).

Tokens: `Space.xxs 4 xs 8 s 12 m 16 l 24 xl 32 xxl 48 gutter 20` · `Radius.sheet 40 card 28 panel 28 tile 20 well 16 chip 12` · `Size.minTouch 44 pill 44 glassControl 48 choiceRow 60` · `Motion.fill step tap number`, `Motion.barStagger 0.03`, `Motion.resolve(_:reduceMotion:)`.

## 4. Tracker components

```swift
enum Tracker: String, CaseIterable, Identifiable, Sendable {
    case steps, water, food, exercise, sleep
    var id: String { rawValue }
    var title: String
    var symbol: String                // "shoeprints.fill", "drop.fill", "fork.knife", "flame.fill", "moon.zzz.fill"
    var usesNightCanvas: Bool         // true for .sleep
    var funFactTopic: FunFactTopic
    var tone: SurfaceTone             // .night for sleep, else .canvas
}
enum TrackerPeriod: String, CaseIterable, Identifiable, Sendable { case day, week, month; var id: String { rawValue }; var title: String }
@MainActor @Observable final class TrackerSelection { var current: Tracker = .steps; init() }
// MainTabView puts it in the environment: read with `@Environment(TrackerSelection.self) private var selection`.

struct TrackerPage<Hero: View, Sheet: View, Extras: View>: View {
    init(tracker: Tracker,
         period: Binding<TrackerPeriod>? = nil,
         onTrends: (@MainActor () -> Void)? = nil,
         @ViewBuilder hero: () -> Hero,
         @ViewBuilder sheet: () -> Sheet,
         @ViewBuilder extras: () -> Extras)      // below the fold
}
extension TrackerPage where Extras == EmptyView {
    init(tracker:period:onTrends:hero:sheet:)      // unchanged v4 call sites keep compiling
}
struct TrackerAction { init(title: String, systemImage: String, accessibilityID: String, emphasis: ActionEmphasis = .accent,
                            perform: @escaping @MainActor () -> Void) }
struct TrackerHeadline: View {
    init(value: String, unit: String? = nil, label: String, provenance: Provenance? = nil, action: TrackerAction? = nil)
}
struct TrackerStatItem: Identifiable, Sendable { let id: String; init(value: String, unit: String? = nil, label: String) }
struct TrackerStats: View { init(_ items: [TrackerStatItem]) }
struct HeroChip: Identifiable {          // no longer Sendable (it can hold an action)
    let id: String
    init(symbol: String, value: String, label: String,
         accessibilityID: String? = nil, action: (@MainActor () -> Void)? = nil)   // with an action the chip is a button (tap haptic)
}
struct HeroChips: View { init(_ chips: [HeroChip]) }   // shows the first three
struct CapsuleBarChart: View {
    init(values: [Double?], labels: [String], highlightIndex: Int? = nil, goal: Double? = nil,
         unit: String, format: @escaping @Sendable (Double) -> String)
}
```

Anatomy (docs/revamp/HIERARCHY.md section 3): `hero` gets about 60% of the visible height. Put the chart (or bottle) first with `.frame(maxHeight: .infinity)` so it takes the free height, then `HeroChips` (up to 3). `sheet` holds `TrackerHeadline` and ONE content block (`TrackerStats` or a slider), nothing else; the sheet fills the rest of the first screen. Cards, lists, rows and banners go in `extras` (below the fold) or into the trends/summary sheet.

What `TrackerPage` does for you: the canvas (night + dusk glow for Sleep), the top bar (period pill menu if `period` is non-nil, small page dots bound to `TrackerSelection`, one round glass button if `onTrends` is non-nil, with a tap haptic), sets `.tone(tracker.tone)` on the hero and `.tone(.panel)` on the sheet, the white sheet with 40pt top corners that runs to the bottom edge behind the native tab bar (no bottom padding of your own; the tab bar sets the safe area), `funFactFooter(tracker.funFactTopic)`, `.scrollDismissesKeyboard(.interactively)`, tap-to-dismiss, readable width, hides the navigation bar, and goes two columns (hero left, sheet right) when the page is 700pt or wider. Put it inside the pager; push detail screens with a `NavigationStack` owned by `TodayView`.

`CapsuleBarChart`: `nil` values draw as a short dashed stub ("no data", never zero). Past bars use `tone.track` (measured 3:1 minimum), the `highlightIndex` bar uses white on canvas / `nightAccent` on night (`tone.ink` / `tone.accent`), the optional `goal` draws a dashed line with its label. Tap a bar to show its value. VoiceOver reads each bar ("Mon, 3,214 steps") and the chart has an audio graph (`accessibilityChartDescriptor`). Works on the canvas, night and panel tones.

Accessibility identifiers set by the DS: `tracker.period`, `tracker.switcher` (the page dots: one adjustable element, swipe up/down to change tracker; its five dots `tracker.switcher.<tracker>` are not separate accessibility elements), `tracker.trends`, `tracker.headline`, the `accessibilityID` you pass in `TrackerAction`, `keyboard.done`.

### Example: Steps page
```swift
struct StepsTrackerPage: View {
    @Environment(AppModel.self) private var model
    @State private var period: TrackerPeriod = .day
    @State private var showTrends = false

    var body: some View {
        let week = model.stepsWeek
        TrackerPage(tracker: .steps, period: $period, onTrends: { showTrends = true }) {
            CapsuleBarChart(values: week.map(\.value),
                            labels: week.map { $0.date.formatted(.dateTime.weekday(.abbreviated)) },
                            highlightIndex: week.indices.last,
                            goal: 10_000,
                            unit: "steps",
                            format: { Format.compact($0) })
                .frame(maxHeight: .infinity)
            HeroChips([HeroChip(symbol: "flag.fill", value: "10,000", label: "Daily goal"),
                       HeroChip(symbol: "percent", value: "7%", label: "Completed")])
        } sheet: {
            TrackerHeadline(value: "778", label: "Steps · Today", provenance: .measured,
                            action: TrackerAction(title: "Add", systemImage: "plus", accessibilityID: "steps.add") { })
            TrackerStats([TrackerStatItem(value: "0.3", unit: "km", label: "Distance"),
                          TrackerStatItem(value: "24", unit: "kcal", label: "Calories"),
                          TrackerStatItem(value: "0", label: "Floors")])
        } extras: {
            PastelCard(.lemon) {
                Text("Your best day this week was Friday").textStyle(.headline)
                Text("7,214 steps, 2,000 above your average").textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showTrends) { StepsTrends().formSheetStyle() }
    }
}
```
The sheet closure is laid out in a `VStack(alignment: .leading, spacing: Space.l)`; don't add your own sheet background or padding.

## 5. Cards, rows, backgrounds

```swift
struct PastelCard<Content: View>: View { init(_ pastel: Pastel, @ViewBuilder content: () -> Content) }   // 28pt corners, flat, ink text
struct GroupedPanel<Content: View>: View { init(_ title: String?, @ViewBuilder content: () -> Content) } // tinted container + white card; rows separated by DashedHairline automatically
struct SettingsRow<Accessory: View>: View { init(symbol: String, title: String, @ViewBuilder accessory: () -> Accessory) }
extension SettingsRow where Accessory == EmptyView { init(symbol: String, title: String) }
struct DashedHairline: View { init() }        // 1pt, 4/4 dash, solid at Increase Contrast
struct GlowBackground: View { enum Style { case streak, dusk, coolMorning, sunset, mint, berry }; enum Intensity { case subtle, vivid }
    init(_ style: Style, intensity: Intensity = .subtle) }  // canvas only, never under body text on panels; recipes in design/gradients.md
struct BodySize: Hashable, Sendable { init(heightCm: Double? = nil, weightKg: Double? = nil, chestCm: Double? = nil, waistCm: Double? = nil, hipsCm: Double? = nil) }
struct BodyFigure: View { init(start: BodySize?, current: BodySize?, goal: BodySize? = nil, metric: Bool = true) }  // start dashed, current filled (tone.accent), goal dotted; aspect 0.56; one a11y element
struct BodyFigureKey: View { enum Style { case current, start, goal }; init(_ style: Style, label: String, value: String) }
```
`GroupedPanel` separates each direct child with a dashed hairline (it uses `Group(subviews:)` on iOS 18), so write rows as siblings:
```swift
GroupedPanel("Appearance") {
    NavigationLink { ThemePicker() } label: { SettingsRow(symbol: "paintpalette", title: "Theme") { Text(ThemeStore.shared.theme.displayName) } }
    SettingsRow(symbol: "bell", title: "Reminders") { Toggle("", isOn: $on).labelsHidden() }
}
```
`SettingsRow` is a 52pt+ row: symbol (ink, no background), title, trailing accessory. Wrap it in a `Button`/`NavigationLink` yourself.

## 6. Modifiers

```swift
enum FunFactTopic: String, CaseIterable, Sendable { case steps, water, food, exercise, sleep, coach, you, general
    var facts: [String] }
extension View {
    func funFactFooter(_ topic: FunFactTopic) -> some View   // on a vertical ScrollView; reads \.surfaceTone *outside* the scroll view for its text colour
    func keyboardDoneButton() -> some View                     // keyboard toolbar "Done", panelAccent tint
    func dismissesKeyboardOnTap() -> some View                 // tap on empty background ends editing
    func readableWidth(_ max: CGFloat = 680) -> some View       // centre, max width
    func formSheetStyle(detents: Set<PresentationDetent> = [.large]) -> some View  // logging sheets
    func prominentGlassButtonStyle() -> some View              // .glassProminent on iOS 26+, .borderedProminent before
    func glassButtonStyle() -> some View                        // .glass on iOS 26+, .bordered before
    func stepperFeedback(_ value: some Comparable) -> some View // .increase / .decrease haptic, put right after a Stepper
    func goalCelebration(reached: Bool, title: String) -> some View  // lemon banner + success haptic + VoiceOver when `reached` turns true
}
```
Buttons: `enum ActionEmphasis { case accent, stop }` with `fill(_ tone:)` and `text(_ tone:, in: EnvironmentValues)` (stop text is white or ink, whichever contrasts more with `tone.attention`). `PrimaryButton(title:systemImage:emphasis:isEnabled:action:)` and `TrackerAction(title:systemImage:accessibilityID:emphasis: = .accent, perform:)`. `TrackerHeadline`'s pill is light glass with a hairline and ink text (`.stop`: attention text and hairline) and plays `Haptics.press()`. A page-dot tap plays `Haptics.selection()`; a swipe plays it once in `TodayView` when the pager settles on a new page.

Trends: `TrendsSheet(tracker: Tracker, period: TrendPeriod = .week)` opens from each tracker page's trends button (`onTrends`). It sets its own sheet chrome; do not add `.formSheetStyle()`.
`funFactFooter` sets `.scrollBounceBehavior(.always)`, measures bottom overscroll with `onScrollGeometryChange`, fades/scales one fact in under the content, light haptic at 56pt, advances to the next fact after each full reveal (index stored per topic in `UserDefaults`, key `form.funFact.<topic>`). `ScreenScroll` applies `.funFactFooter(.general)` unless you pass a topic: `ScreenScroll(funFact: .you) { summary } content: { ... }` (`funFact` defaults to `.general`; `ScreenScroll { } content: { }` still compiles). `ScreenScroll` also centres its content at 680pt and dismisses the keyboard interactively.

`formSheetStyle` = detents, visible drag indicator, 40pt corners, `Palette.surface` (white) background, `.tone(.panel)`, `.tint(Palette.panelAccent)`, `.scrollDismissesKeyboard(.interactively)`, hidden scroll-content background. `.formSheet(detents:)` (v3) is the same chrome on `Palette.elevated` grey, for sheets built from `List`/`Form` whose rows are white.

Also available: `Keyboard.dismiss()` (`@MainActor`, ends editing anywhere) and `.glassBackground(_ shape:)` (round glass control background on the canvas: Liquid Glass on iOS 26+, a flat translucent fill before and under Reduce Transparency).

Keyboard rule (brief §3.3): every scroll view with fields `.scrollDismissesKeyboard(.interactively)`; screens with fields `.dismissesKeyboardOnTap()`; numeric fields `.keyboardDoneButton()` once per screen; `@FocusState` + `.submitLabel`.

## 7. Tint rule

There is no app-wide volt tint. `FORMApp` tints the app `Palette.panelAccent`; `MainTabView` tints its tab bar `Palette.panelAccent` locally. On the canvas, components use `tone.accent` explicitly (`PrimaryButton` does this already). Never `.tint(Palette.volt)` on anything that can present a sheet, alert, menu or keyboard.

## 8. Shell

`MainTabView`: five tabs in a custom floating glass pill (the system tab bar is hidden): `Today` (`sun.max`), `Overview` (`chart.bar.xaxis`), `Recipes` (`book.closed`), `Coach` (`bubble.left.and.text.bubble.right`), `You` (`person.crop.circle`), tab IDs `today`, `overview`, `recipes`, `coach`, `you` (`-tab` launch argument accepts these plus v3 `nutrition`, `training`, `journey`). It owns `TrackerSelection` (`.environment(selection)`). Deep links: `today` → Today/Steps (`request .water` → Water), `nutrition` → Today/Food, `training` → Today/Exercise, `journey` → You, `coach` → Coach, `recipes` → Recipes, `overview` → Overview. Requests (`PlatformRouter.consumeRequest()`) are left for the destination screen to consume.

Tab buttons have accessibility identifiers `tab.<id>` (`tab.today`, `tab.overview`, ...); UI tests use `app.buttons["tab.today"]`.
