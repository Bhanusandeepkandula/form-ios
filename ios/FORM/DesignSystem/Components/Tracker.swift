import SwiftUI
import FormCore

// Tracker page anatomy (docs/revamp/HIERARCHY.md section 3): theme canvas with a top bar and a
// hero that fills about 60% of the screen, then a white sheet with the big number, one action
// and one content block. Extras go below the fold. Pull past the end for a fun fact.

enum Tracker: String, CaseIterable, Identifiable, Sendable {
    case steps, water, food, exercise, sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: "Steps"
        case .water: "Water"
        case .food: "Food"
        case .exercise: "Exercise"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "shoeprints.fill"
        case .water: "drop.fill"
        case .food: "fork.knife"
        case .exercise: "flame.fill"
        case .sleep: "moon.zzz.fill"
        }
    }

    // Every tracker, Sleep included, sits on the same theme canvas so Today looks consistent.
    var usesNightCanvas: Bool { false }

    /// Position in the page order (Steps is 0).
    var index: Int { Tracker.allCases.firstIndex(of: self) ?? 0 }

    var tone: SurfaceTone { usesNightCanvas ? .night : .canvas }

    var funFactTopic: FunFactTopic {
        switch self {
        case .steps: .steps
        case .water: .water
        case .food: .food
        case .exercise: .exercise
        case .sleep: .sleep
        }
    }
}

enum TrackerPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        }
    }
}

/// Which tracker page Today shows. `MainTabView` puts one in the environment.
@MainActor
@Observable
final class TrackerSelection {
    /// `@AppStorage` key for the tracker Today opens on (a `Tracker` raw value; empty means
    /// "Last viewed": the selection simply stays where it was, Steps on a fresh launch). Set in
    /// You, Settings.
    static let landingKey = "form.today.landing"

    /// The page the person asked for: a swipe, a page-dot tap or a deep link.
    var current: Tracker
    /// The page on screen once its change has finished animating.
    var settled: Tracker
    /// Index of the page on screen (0 is Steps), animated with the change so the page dots glide.
    var progress: Double
    /// True while a control inside a page (the water amount slider) owns a horizontal drag, so
    /// Today does not treat that drag as a page swipe. See `locksTrackerSwipe()`.
    var swipeLocked = false
    /// True while Today is being swiped sideways, so the page's vertical scroll holds still.
    var isSwipingPages = false
    /// How far the page on Today has scrolled, so the fixed title and dots scroll away with it.
    var headerOffset: CGFloat = 0
    /// Today's pull to refresh, for the fixed header: 0 to 1 as the page is pulled.
    var pullProgress: Double = 0
    /// The page on Today is reloading: the header shows the moving sticker in place of its dots.
    var refreshing = false
    /// The page on screen's period and Trends action, for Today's fixed top bar.
    var headerPeriod: Binding<TrackerPeriod>?
    var headerTrends: (@MainActor () -> Void)?

    /// Starts on the landing tracker chosen in Settings (Steps when none is). Deep links and
    /// `-tab` routes set `current` afterwards and win.
    init() {
        let start = Tracker(rawValue: UserDefaults.standard.string(forKey: Self.landingKey) ?? "") ?? .steps
        current = start
        settled = start
        progress = Double(start.index)
    }
}

extension EnvironmentValues {
    /// Today draws the tracker canvas itself, behind the page, so the colour stays put and
    /// cross-fades while the page content changes. Pages shown anywhere else draw their own.
    @Entry var trackerCanvasHosted = false
}

extension View {
    /// Marks a control that drags horizontally (a slider) so a drag on it never changes the
    /// Today page.
    func locksTrackerSwipe() -> some View { modifier(TrackerSwipeLock()) }
}

private struct TrackerSwipeLock: ViewModifier {
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?
    @GestureState private var touching = false

    func body(content: Content) -> some View {
        content
            // Set the lock synchronously on touch-down: it must be in place before Today's swipe
            // (20pt minimum) makes its first decision, and onChange only runs on the next update.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { _ in if selection?.swipeLocked == false { selection?.swipeLocked = true } }
                    .onEnded { _ in selection?.swipeLocked = false }
            )
            // A cancelled drag has no end event; the gesture state resetting clears the lock then.
            .onChange(of: touching) { _, touching in if !touching { selection?.swipeLocked = false } }
    }
}

/// A tracker page at GO Club parity (docs/revamp/HIERARCHY.md section 3): the canvas holds the
/// top bar (period pill, page dots, one round glass button) and the hero, which fills about 60%
/// of the screen with the hero chips at its foot. The white sheet holds the headline with its
/// action pill and ONE content block. `extras` (optional) sits below the fold.
struct TrackerPage<Hero: View, Sheet: View, Extras: View>: View {
    private let tracker: Tracker
    private let period: Binding<TrackerPeriod>?
    private let onTrends: (@MainActor () -> Void)?
    private let hero: Hero
    private let sheet: Sheet
    private let extras: Extras

    @State private var isWide = false
    @State private var viewport: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var pageTypeSize
    @State private var scroll = ScrollPosition(edge: .top)
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?
    @Environment(\.trackerCanvasHosted) private var canvasHosted
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppModel.self) private var model
    @State private var pull: CGFloat = 0
    @State private var refreshing = false
    /// The finger is on the scroll view. A momentum bounce past the top is not a pull.
    @State private var dragging = false

    /// Share of the visible height (between the status bar and the tab bar) the canvas takes.
    private static var heroShare: CGFloat { 0.52 }
    /// The hero never gets shorter than this (points), so the top bar, the tallest hero (the water
    /// bottle) and its chips still fit on a small iPhone.
    private static var minHero: CGFloat { 380 }

    init(tracker: Tracker,
         period: Binding<TrackerPeriod>? = nil,
         onTrends: (@MainActor () -> Void)? = nil,
         @ViewBuilder hero: () -> Hero,
         @ViewBuilder sheet: () -> Sheet,
         @ViewBuilder extras: () -> Extras) {
        self.tracker = tracker
        self.period = period
        self.onTrends = onTrends
        self.hero = hero()
        self.sheet = sheet()
        self.extras = extras()
    }

    var body: some View {
        Group {
            if isWide { wideLayout } else { stackedLayout }
        }
        .background { if !canvasHosted { canvas.ignoresSafeArea() } }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
        .toolbar(.hidden, for: .navigationBar)
        .dismissesKeyboardOnTap()
        .onAppear(perform: publishHeader)
        .onChange(of: selection?.current) { publishHeader() }
        .onChange(of: selection?.settled) { _, settled in
            if let settled, settled != tracker { scroll.scrollTo(edge: .top) }
        }
    }

    /// Hands this page's period menu and Trends action to Today's fixed top bar.
    private func publishHeader() {
        guard canvasHosted, let selection, selection.current == tracker else { return }
        selection.headerPeriod = period
        selection.headerTrends = onTrends
    }

    private var canvas: some View {
        ZStack {
            if tracker.usesNightCanvas {
                tracker.tone.background
                GlowBackground(.dusk)
            } else {
                ThemeCanvasBackground()
            }
        }
    }

    /// Top bar, then the hero pushed down to the sheet. A flexible hero (a chart or bottle with
    /// `maxHeight: .infinity`) takes all the free height; a fixed one sits at the foot.
    private func header(minHeight: CGFloat) -> some View {
        // Every tracker's hero is exactly the same height (so the white card starts at the same
        // place on all five pages); at accessibility text sizes it may grow instead of clipping.
        FillHeight(minHeight: minHeight, maxHeight: pageTypeSize.isAccessibilitySize || minHeight == 0 ? nil : minHeight) {
            VStack(spacing: Space.m) {
                TrackerTopBar(tracker: tracker, period: period, onTrends: onTrends)
                // A flexible hero (chart, bottle) takes all the free height; a fixed one sits at
                // the foot. No spacer, so the leftover height never becomes empty gaps.
                VStack(spacing: Space.m) { hero }
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.l)
        }
        .tone(tracker.tone)
        .tint(Palette.panelAccent)
    }

    /// The headline, its action and one content block, then the optional extras below the fold.
    private func sheetBody(minHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.l) { sheet }
                .frame(minHeight: minHeight, alignment: .top)
            VStack(alignment: .leading, spacing: Space.l) { extras }
        }
        .tone(.panel)
        // Cards inside the white sheet run concentric with its corners.
        .environment(\.cardRadius, Radius.sheet - Space.gutter)
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.l)
        .padding(.bottom, Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sheetShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
    }

    /// GO Club style: the white section is a floating card, inset from the screen edges with
    /// every corner rounded, and the tab bar sits inside its foot. Short pages still fill the
    /// screen (the space is inside the card, after the content); long pages scroll the card.
    private var stackedLayout: some View {
        let heroHeight = max(viewport * Self.heroShare, Self.minHero)
        return ScrollView {
            VStack(spacing: 0) {
                header(minHeight: heroHeight)
                sheetBody(minHeight: 0)
                    // Room inside the card for the floating tab bar.
                    .padding(.bottom, Self.barRoom)
                    .frame(minHeight: max(viewport - heroHeight + Self.bottomGap, 0), alignment: .top)
                    .background(Self.cardShape.fill(Palette.surface))
                    // Dark mode: a thin glass edge, brighter at the top like light catching it,
                    // so the card keeps its shape against the dark canvas.
                    .overlay {
                        if colorScheme == .dark {
                            Self.cardShape
                                .stroke(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.08), .white.opacity(0.16)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, Self.cardInset)
                // The fun fact waits on the canvas below the card, out of the way of content.
                FunFactLine(topic: tracker.funFactTopic)
                    .tone(tracker.tone)
                    .padding(.bottom, Self.barRoom)
            }
        }
        .contentMargins(.bottom, Self.cardInset, for: .scrollContent)
        .ignoresSafeArea(edges: .bottom)
        .scrollPosition($scroll)
        .bottomReachedHaptic()
        // A sideways swipe owns the finger: no vertical drift while it lasts.
        .scrollDisabled(selection?.isSwipingPages ?? false)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            // Today's fixed title and dots follow this page's scroll.
            // Clamped just past the point where the header is hidden, and written only on change,
            // so a long scroll stops invalidating the header once it has gone.
            guard canvasHosted, let selection else { return }
            let clamped = min(max(0, offset), Size.glassControl + 1)
            if selection.headerOffset != clamped { selection.headerOffset = clamped }
        }
        .onScrollPhaseChange { _, phase in
            dragging = phase == .interacting
            // A pull let go short of the refresh point: the dots come back.
            if !dragging, !refreshing, canvasHosted, let selection, selection.pullProgress != 0 { selection.pullProgress = 0 }
        }
        .onScrollGeometryChange(for: CGFloat.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) } action: { _, new in
            pulled(new)
        }
        .overlay(alignment: .top) {
            // On Today the fixed header turns its dots into the sticker; elsewhere it drops in here.
            if !canvasHosted {
                PullRefreshIndicator(tracker: tracker, progress: min(pull / Self.refreshPoint, 1), refreshing: refreshing)
                    .tone(tracker.tone)
                    .offset(y: max(pull, refreshing ? Self.refreshPoint : 0) * 0.5 - 22)
                    .opacity((pull > 4 && dragging) || refreshing ? 1 : 0)
                    .animation(.interpolatingSpring(mass: 1, stiffness: 260, damping: 20), value: refreshing)
                    .allowsHitTesting(false)
            }
        }
        .tone(.panel)
    }

    /// Overscroll that triggers a refresh.
    private static var refreshPoint: CGFloat { 90 }

    /// Pull to refresh: a snap at the refresh point, then the
    /// page's data reloads (activity from Health or the motion chip, smart nudges) and a success tap.
    private func pulled(_ distance: CGFloat) {
        pull = distance
        // Today's header turns its dots into the sticker as the pull grows.
        if canvasHosted, let selection {
            let p = dragging && !refreshing ? min(Double(distance / Self.refreshPoint), 1) : (refreshing ? 1 : 0)
            if selection.pullProgress != p { selection.pullProgress = p }
        }
        if distance < 4 { return }
        // Only a real pull: scrolling back up fast bounces past the top on its own.
        guard !refreshing, dragging else { return }
        Haptics.prepareSnap()
        if distance >= Self.refreshPoint {
            refreshing = true
            if canvasHosted { selection?.refreshing = true }
            Haptics.snap()
            Task {
                let started = Date.now
                await model.refreshActivity()
                SmartNudgeScheduler.replanSoon()
                // Long enough to read as a refresh, even when the data comes back at once.
                let left = 0.7 - Date.now.timeIntervalSince(started)
                if left > 0 { try? await Task.sleep(for: .seconds(left)) }
                refreshing = false
                if canvasHosted {
                    selection?.refreshing = false
                    selection?.pullProgress = 0
                }
                Haptics.selection()
            }
        }
    }

    /// Card margin from the screen edges.
    private static var cardInset: CGFloat { 8 }
    /// The white card. On iOS 26 its bottom corners follow the screen's own corners when it
    /// reaches the bottom, so the gap to the screen edge stays even all the way round.
    private static var cardShape: AnyShape {
        if #available(iOS 26.0, *) {
            return AnyShape(ConcentricRectangle(uniformTopCorners: .fixed(Radius.sheet),
                                                uniformBottomCorners: .concentric(minimum: .fixed(Radius.sheet))))
        }
        return AnyShape(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
    }
    /// Tab bar height plus its gaps, kept clear inside the card.
    private static var barRoom: CGFloat { 92 }
    /// The card reaches past the bottom safe area to `cardInset` from the screen edge.
    private static var bottomGap: CGFloat { 26 }

    private var wideLayout: some View {
        HStack(alignment: .top, spacing: Space.l) {
            ScrollView { header(minHeight: 0) }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity)
            ScrollView { sheetBody(minHeight: 0) }
                .scrollPosition($scroll)
        // A sideways swipe owns the finger: no vertical drift while it lasts.
        .scrollDisabled(selection?.isSwipingPages ?? false)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .background(Palette.surface, in: sheetShape)
                .clipShape(sheetShape)
                .funFactFooter(tracker.funFactTopic)
                .tone(.panel)
                .frame(maxWidth: 560)
                .padding(.top, Space.s)
                .ignoresSafeArea(edges: .bottom)
        }
        .padding(.trailing, Space.gutter)
    }
}

extension TrackerPage where Extras == EmptyView {
    /// A tracker page with nothing below the fold.
    init(tracker: Tracker,
         period: Binding<TrackerPeriod>? = nil,
         onTrends: (@MainActor () -> Void)? = nil,
         @ViewBuilder hero: () -> Hero,
         @ViewBuilder sheet: () -> Sheet) {
        self.init(tracker: tracker, period: period, onTrends: onTrends, hero: hero, sheet: sheet, extras: { EmptyView() })
    }
}

/// Proposes at least `minHeight` to its content, even inside a scroll view (where a plain
/// `.frame(minHeight:)` leaves the content at its ideal height), and grows past it when the
/// content needs more (accessibility text sizes).
private struct FillHeight: Layout {
    var minHeight: CGFloat
    /// When set, the height is exactly `minHeight...maxHeight` clamped, never taller.
    var maxHeight: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        if let maxHeight {
            return CGSize(width: proposal.width ?? 0, height: maxHeight)
        }
        let ideal = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: max(ideal.height, minHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Period pill (left), the page title over small page dots (centre) and one round glass button
/// (right) on the canvas. The title says which tracker this is; it changes with the page.
struct TrackerTopBar: View {
    let tracker: Tracker
    let period: Binding<TrackerPeriod>?
    let onTrends: (@MainActor () -> Void)?
    /// Drawn by Today above the pages, so it never moves with a page change.
    var fixed = false

    @Environment(\.surfaceTone) private var tone
    @Environment(\.trackerCanvasHosted) private var onToday
    @Environment(\.todaySummary) private var summary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // On Today the whole bar is drawn once, fixed above the pages (`fixed`), so the title,
        // the period menu and the Trends button never slide; the page keeps an empty bar of the
        // same height so its layout is unchanged.
        if onToday && !fixed {
            stack.hidden().accessibilityHidden(true)
        } else {
            stack
        }
    }

    /// On Today the day's summary sits under the bar, the same on every page.
    private var stack: some View {
        VStack(spacing: Space.m) {
            content
            if onToday, let summary, !summary.clauses.isEmpty {
                TodaySummaryLine(summary: summary)
                    // Drawn over the page: a drag here still scrolls the page.
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: summary)
    }

    private var content: some View {
        ZStack {
            TrackerHeaderTitle(tracker: tracker, morphs: fixed)
            HStack {
                if let period { PeriodPill(period: period) }
                Spacer(minLength: 0)
                if let onTrends {
                    Button {
                        Haptics.tap()
                        onTrends()
                    } label: {
                        Image(systemName: "chart.bar.fill")
                            .font(.body.weight(.semibold))
                            .frame(width: Size.glassControl, height: Size.glassControl)
                            .controlGlass(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Trends")
                    .accessibilityIdentifier("tracker.trends")
                }
            }
        }
        .frame(minHeight: Size.glassControl)
    }
}

/// The page name with the tracker dots under it.
struct TrackerHeaderTitle: View {
    let tracker: Tracker
    /// Today's fixed header: on a pull the title and dots shrink into the page's sticker, which
    /// keeps moving while the page reloads, then they come back.
    var morphs = false
    @Environment(\.surfaceTone) private var tone
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?

    var body: some View {
        let pull = morphs ? selection?.pullProgress ?? 0 : 0
        let refreshing = morphs && (selection?.refreshing ?? false)
        let morph = refreshing ? 1 : pull
        VStack(spacing: Space.xxs) {
            Text(tracker.title)
                .textStyle(.headline)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("tracker.title")
            TrackerPageDots(tracker: tracker)
        }
        .scaleEffect(1 - 0.7 * morph)
        .opacity(1 - morph)
        .overlay {
            if morph > 0.02 {
                PullRefreshIndicator(tracker: tracker, progress: pull, refreshing: refreshing)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .animation(.interpolatingSpring(mass: 0.7, stiffness: 260, damping: 18), value: refreshing)
        .animation(.interpolatingSpring(mass: 0.7, stiffness: 260, damping: 18), value: morph == 0)
    }
}

struct PeriodPill: View {
    let period: Binding<TrackerPeriod>
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        Menu {
            Picker("Period", selection: period) {
                ForEach(TrackerPeriod.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: Space.xs) {
                Text(period.wrappedValue.title).textStyle(.headline)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
            }
            .lineLimit(1)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.pill)
            .controlGlass(Capsule())
        }
        .tint(Palette.panelAccent)
        .readableSystemControls()
        .onChange(of: period.wrappedValue) { _, _ in Haptics.selection() }
        .accessibilityLabel("Period")
        .accessibilityValue(period.wrappedValue.title)
        .accessibilityIdentifier("tracker.period")
    }
}

/// Small page dots for the five trackers: the current one in ink, the rest in the track colour.
/// Tap a dot to jump (selection haptic); a swipe plays its haptic once, in `TodayView`, when it
/// commits. One adjustable element for VoiceOver.
struct TrackerPageDots: View {
    let tracker: Tracker
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?
    @Environment(\.surfaceTone) private var tone
    @ScaledMetric(relativeTo: .caption) private var dot: CGFloat = 6

    var body: some View {
        // Both pages in a change draw the dots from the shared animated position, so the active
        // capsule glides to the new page.
        let position = selection?.progress ?? Double(Tracker.allCases.firstIndex(of: tracker) ?? 0)
        HStack(spacing: 0) {
            ForEach(Array(Tracker.allCases.enumerated()), id: \.element) { index, item in
                let nearness = max(0, 1 - abs(position - Double(index)))
                Button {
                    guard item != tracker else { return }
                    Haptics.selection()
                    select(item)
                } label: {
                    Capsule()
                        .fill(tone.hairline)
                        .overlay(Capsule().fill(tone.ink).opacity(nearness))
                        .frame(width: dot + dot * 1.6 * nearness, height: dot)
                        // Tight like iOS page dots: each dot takes its own width plus a 6 pt gap.
                        // VoiceOver uses the adjustable control instead of these small targets.
                        .padding(.horizontal, 3)
                        .frame(height: Size.minTouch)
                        .contentShape(Rectangle())
                        // Laid out at the dot's own height under the title, so the top bar stays
                        // 48 pt tall; the 44 pt tap area still reaches past it.
                        .padding(.vertical, -(Size.minTouch - dot) / 2)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tracker.switcher.\(item.rawValue)")
            }
        }
        .animation(Motion.tap, value: tracker)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tracker")
        .accessibilityValue("\(tracker.title), \((Tracker.allCases.firstIndex(of: tracker) ?? 0) + 1) of \(Tracker.allCases.count)")
        .accessibilityAdjustableAction { direction in
            let all = Tracker.allCases
            guard let i = all.firstIndex(of: tracker) else { return }
            switch direction {
            case .increment: if i + 1 < all.count { select(all[i + 1]) }
            case .decrement: if i > 0 { select(all[i - 1]) }
            @unknown default: break
            }
        }
        .accessibilityIdentifier("tracker.switcher")
    }

    /// `TodayView` changes the page with the one page transition.
    private func select(_ item: Tracker) {
        selection?.current = item
    }
}

/// The primary action pill in the sheet header. `.stop` for End and Stop actions. The pill plays
/// press; pass `haptic: false` when `perform` finishes at once and plays success itself.
struct TrackerAction {
    let title: String
    let systemImage: String
    let accessibilityID: String
    let emphasis: ActionEmphasis
    let haptic: Bool
    let perform: @MainActor () -> Void

    init(title: String, systemImage: String, accessibilityID: String, emphasis: ActionEmphasis = .accent,
         haptic: Bool = true, perform: @escaping @MainActor () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.accessibilityID = accessibilityID
        self.emphasis = emphasis
        self.haptic = haptic
        self.perform = perform
    }
}

/// First thing inside the sheet. Row 1: the big number on the left, the action pill (and an
/// optional round share button) on the right, centred on the number. Row 2, full width: the label
/// on one line with the provenance tag right after it. At accessibility text sizes the actions
/// stack under row 2 at full width. The sheet puts Space.l between this and the stats.
struct TrackerHeadline: View {
    private let value: String
    private let unit: String?
    private let label: String
    private let provenance: Provenance?
    private let action: TrackerAction?
    private let share: TrackerShare?

    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(value: String, unit: String? = nil, label: String, provenance: Provenance? = nil, action: TrackerAction? = nil,
         share: TrackerShare? = nil) {
        self.value = value
        self.unit = unit
        self.label = label
        self.provenance = provenance
        self.action = action
        self.share = share
    }

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .center, spacing: Space.s) {
                Numeral(value: value, unit: unit, style: .numeralLarge)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(accessibilityText))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("tracker.headline")
                if !stacked {
                    Spacer(minLength: Space.xs)
                    actions
                }
            }
            HStack(spacing: Space.xs) {
                Text(label).textStyle(.subheadline).foregroundStyle(tone.ink2).lineLimit(1)
                if let provenance { ProvenanceTag(provenance: provenance) }
                Spacer(minLength: 0)
            }
            .accessibilityHidden(true)
            if stacked {
                VStack(alignment: .leading, spacing: Space.s) { actions }
                    .padding(.top, Space.s)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessibilityText: String {
        var parts = [[value, unit].compactMap { $0 }.joined(separator: " "), label]
        if let provenance { parts.append(provenance.tagTitle) }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var actions: some View {
        if let action { ActionPill(action: action) }
        if let share { ShareCircleButton(share: share) }
    }
}

/// The round button beside a headline's action (Steps: share a poster of your steps; Food:
/// this week's meal plan).
struct TrackerShare {
    let accessibilityID: String
    var hint: String = "Makes a poster of your steps"
    var systemImage = "square.and.arrow.up"
    var label = "Share"
    let perform: @MainActor () -> Void
}

private struct ShareCircleButton: View {
    let share: TrackerShare
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        Button {
            Haptics.tap()
            share.perform()
        } label: {
            Image(systemName: share.systemImage)
                .font(.headline)
                .frame(width: Size.pill, height: Size.pill)
                .controlGlass(Circle())
                .overlay(Circle().strokeBorder(tone.hairline, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(share.label)
        .accessibilityHint(share.hint)
        .accessibilityIdentifier(share.accessibilityID)
    }
}

/// Light glass with a hairline and ink text (GO Club "+ Add"). `.stop` draws the text and the
/// hairline in the attention colour. Press haptic.
private struct ActionPill: View {
    let action: TrackerAction
    @Environment(\.surfaceTone) private var tone

    /// Bright red for End and Stop: white bold text on it passes the large-text contrast rule.
    private static let stopRed = Color(hex: 0xE8301F)

    var body: some View {
        let isStop = action.emphasis == .stop
        let tinted = ThemeStore.shared.tintedGlass
        Button {
            if action.haptic { Haptics.press() }
            action.perform()
        } label: {
            Label(action.title, systemImage: action.systemImage)
                .textStyle(.headline)
                .foregroundStyle(isStop ? Color.white : (tinted ? tone.onTintedAccent : tone.ink))
                .fixedSize()
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, Space.m + Space.xxs)
                .frame(minHeight: Size.pill)
                .modifier(PillSurface(isStop: isStop, red: Self.stopRed, hairline: tone.hairline,
                                      tint: tinted ? tone.tintedAccent : nil))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(action.accessibilityID)
    }
}

/// Light glass with a hairline for most actions (accent-tinted glass when tinted glass is on); bright red glass (solid red before iOS 26) for
/// End and Stop.
private struct PillSurface: ViewModifier {
    let isStop: Bool
    let red: Color
    let hairline: Color
    /// With tinted glass on: the surface accent for the Photos-style glass.
    var tint: Color? = nil
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if !isStop, let tint {
            content.tintedGlass(Capsule(), tint: tint)
        } else if isStop {
            if #available(iOS 26.0, *) {
                // The same extra saturation as every accent on glass, so red stays red on any page.
                content.glassEffect(.regular.tint(red.saturated(by: Color.glassSaturation, in: colorScheme)).interactive(), in: Capsule())
            } else {
                content.background(Capsule().fill(red))
                    .shadow(color: red.opacity(0.35), radius: 10, y: 4)
            }
        } else {
            content
                .glassBackground(Capsule())
                .overlay(Capsule().strokeBorder(hairline, lineWidth: 1))
        }
    }
}

struct TrackerStatItem: Identifiable, Sendable {
    let id: String
    let value: String
    let unit: String?
    let label: String

    init(value: String, unit: String? = nil, label: String) {
        self.id = label
        self.value = value
        self.unit = unit
        self.label = label
    }
}

/// Up to three stats in one size: value `numeralMedium`, label `caption` in ink2. Stacks at
/// accessibility sizes.
struct TrackerStats: View {
    private let items: [TrackerStatItem]
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ items: [TrackerStatItem]) { self.items = items }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s))
        layout {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Numeral(value: item.value, unit: item.unit, style: .numeralMedium)
                    Text(item.label).textStyle(.caption).foregroundStyle(tone.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One fact under the hero. With `action` the chip is a button (tap haptic).
struct HeroChip: Identifiable {
    let id: String
    let symbol: String
    let value: String
    let label: String
    let accessibilityID: String?
    let action: (@MainActor () -> Void)?

    init(symbol: String, value: String, label: String,
         accessibilityID: String? = nil, action: (@MainActor () -> Void)? = nil) {
        self.id = label
        self.symbol = symbol
        self.value = value
        self.label = label
        self.accessibilityID = accessibilityID
        self.action = action
    }
}

/// One row of up to three facts under the hero, separated by thin vertical rules (GO Club):
/// value `numeralMedium` in ink with its symbol in the canvas accent, label `caption` in ink2.
struct HeroChips: View {
    private let chips: [HeroChip]
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ chips: [HeroChip]) { self.chips = Array(chips.prefix(3)) }

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.m))
        layout {
            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                if index > 0, !stacked {
                    Rectangle().fill(tone.hairline).frame(width: 1).frame(maxHeight: .infinity)
                        .accessibilityHidden(true)
                }
                if let action = chip.action {
                    Button {
                        Haptics.tap()
                        action()
                    } label: {
                        fact(chip).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(chip.accessibilityID ?? "hero.chip")
                } else {
                    fact(chip)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func fact(_ chip: HeroChip) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.xs) {
                Image(systemName: chip.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tone.accent)
                    .accessibilityHidden(true)
                Text(chip.value).textStyle(.numeralMedium).foregroundStyle(tone.ink)
                    .contentTransition(.numericText())
            }
            Text(chip.label).textStyle(.caption).foregroundStyle(tone.ink2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The pull-to-refresh mark: the page's own sticker (a sneaker for Steps, a bottle for Water...).
/// It grows and swings in on a spring as you pull, tips upright with a pop at the refresh point,
/// holds still while the page reloads, and drops back when it is done. Spring physics throughout;
/// still and fading with Reduce Motion.
private struct PullRefreshIndicator: View {
    let tracker: Tracker
    let progress: Double
    let refreshing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var art: String {
        switch tracker {
        case .steps: "Objects/sneaker"
        case .water: "Objects/water-bottle"
        case .food: "Food/fruit"
        case .exercise: "Objects/flame"
        case .sleep: "Objects/moon-pillow"
        }
    }

    @State private var rock = false

    var body: some View {
        StickerImage(name: art, size: 44)
            // Swings in tilted and straightens as the pull reaches the refresh point, then rocks
            // gently while the page reloads.
            .rotationEffect(.degrees(reduceMotion ? 0 : (refreshing ? (rock ? 9 : -9) : (1 - progress) * -35)))
            .offset(y: refreshing && rock && !reduceMotion ? -3 : 0)
            .scaleEffect(refreshing ? 1.1 : 0.4 + 0.6 * progress)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
            .animation(.interpolatingSpring(mass: 0.7, stiffness: 260, damping: 13), value: progress >= 1)
            // `initial`: the header's sticker can appear already reloading, and must move then too.
            .onChange(of: refreshing, initial: true) { _, on in
                guard !reduceMotion else { return }
                if on {
                    withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { rock = true }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { rock = false }
                }
            }
        .frame(width: 56, height: 56)
        .accessibilityLabel(refreshing ? "Refreshing" : "Pull to refresh")
    }
}
