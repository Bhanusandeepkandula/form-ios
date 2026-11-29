import SwiftUI
import FormCore

// Tracker page anatomy (V4_BRIEF §1, §4.2): theme canvas with a top bar and a hero chart,
// then a white sheet rising from the bottom with the hero number, one action, three stats,
// at most three pastel cards and one list. Pull past the end for a fun fact.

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

    var usesNightCanvas: Bool { self == .sleep }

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
    /// The page the person asked for: a swipe that settled, a switcher tap or a deep link.
    var current: Tracker = .steps
    /// The page the pager last came to rest on. Every other page scrolls back to its top then,
    /// while it is off screen, so each page opens at the top.
    var settled: Tracker = .steps
    init() {}
}

struct TrackerPage<Hero: View, Sheet: View>: View {
    private let tracker: Tracker
    private let period: Binding<TrackerPeriod>?
    private let onTrends: (@MainActor () -> Void)?
    private let hero: Hero
    private let sheet: Sheet

    @State private var isWide = false
    @State private var scroll = ScrollPosition(edge: .top)
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?

    init(tracker: Tracker,
         period: Binding<TrackerPeriod>? = nil,
         onTrends: (@MainActor () -> Void)? = nil,
         @ViewBuilder hero: () -> Hero,
         @ViewBuilder sheet: () -> Sheet) {
        self.tracker = tracker
        self.period = period
        self.onTrends = onTrends
        self.hero = hero()
        self.sheet = sheet()
    }

    var body: some View {
        Group {
            if isWide { wideLayout } else { stackedLayout }
        }
        .background { canvas.ignoresSafeArea() }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .toolbar(.hidden, for: .navigationBar)
        .dismissesKeyboardOnTap()
        .onChange(of: selection?.settled) { _, settled in
            if let settled, settled != tracker { scroll.scrollTo(edge: .top) }
        }
    }

    private var canvas: some View {
        ZStack {
            tracker.tone.background
            if tracker.usesNightCanvas { GlowBackground(.dusk) }
        }
    }

    private var header: some View {
        VStack(spacing: Space.l) {
            TrackerTopBar(tracker: tracker, period: period, onTrends: onTrends)
            VStack(spacing: Space.l) { hero }
        }
        .tone(tracker.tone)
        .tint(Palette.panelAccent)
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xs)
    }

    private var sheetBody: some View {
        VStack(alignment: .leading, spacing: Space.l) { sheet }
            .tone(.panel)
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.l + Space.xxs)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sheetShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
    }

    private var stackedLayout: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                header
                sheetBody
                    .background(alignment: .top) {
                        // Runs on below the content so the tab bar and the bottom overscroll stay white.
                        sheetShape.fill(Palette.surface).padding(.bottom, -2000)
                    }
            }
        }
        .scrollPosition($scroll)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .funFactFooter(tracker.funFactTopic)
        .tone(.panel)
    }

    private var wideLayout: some View {
        HStack(alignment: .top, spacing: Space.l) {
            ScrollView { header.padding(.bottom, Space.l) }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity)
            ScrollView { sheetBody }
                .scrollPosition($scroll)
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

/// Period pill, tracker switcher and trends button on the canvas.
private struct TrackerTopBar: View {
    let tracker: Tracker
    let period: Binding<TrackerPeriod>?
    let onTrends: (@MainActor () -> Void)?

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        ZStack {
            TrackerSwitcher(tracker: tracker)
            HStack {
                if let period { PeriodPill(period: period) }
                Spacer(minLength: 0)
                if let onTrends {
                    Button(action: onTrends) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(tone.ink)
                            .frame(width: Size.glassControl, height: Size.glassControl)
                            .glassBackground(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Trends")
                    .accessibilityIdentifier("tracker.trends")
                }
            }
        }
    }
}

private struct PeriodPill: View {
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
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(tone.ink)
            .lineLimit(1)
            .padding(.horizontal, Space.m + Space.xxs)
            .frame(minHeight: Size.pill)
            .glassBackground(Capsule())
        }
        .tint(Palette.panelAccent)
        .sensoryFeedback(.selection, trigger: period.wrappedValue)
        .accessibilityLabel("Period")
        .accessibilityValue(period.wrappedValue.title)
        .accessibilityIdentifier("tracker.period")
    }
}

/// Five small symbols; the current page's is filled. Adjustable for VoiceOver.
private struct TrackerSwitcher: View {
    let tracker: Tracker
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tracker.allCases) { item in
                Button { select(item) } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item == tracker ? tone.background : tone.ink2)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(item == tracker ? tone.ink : .clear))
                        .frame(width: 32, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tracker.switcher.\(item.rawValue)")
            }
        }
        // The page-change haptic plays once, in TodayView, when the pager settles.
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

    /// `TodayView` scrolls the pager to the new page with the one page animation.
    private func select(_ item: Tracker) {
        selection?.current = item
    }
}

/// The primary action pill in the sheet header. `.stop` for End and Stop actions.
struct TrackerAction {
    let title: String
    let systemImage: String
    let accessibilityID: String
    let emphasis: ActionEmphasis
    let perform: @MainActor () -> Void

    init(title: String, systemImage: String, accessibilityID: String, emphasis: ActionEmphasis = .accent,
         perform: @escaping @MainActor () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.accessibilityID = accessibilityID
        self.emphasis = emphasis
        self.perform = perform
    }
}

/// First thing inside the sheet: huge number, a short label, one action.
struct TrackerHeadline: View {
    private let value: String
    private let unit: String?
    private let label: String
    private let provenance: Provenance?
    private let action: TrackerAction?

    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(value: String, unit: String? = nil, label: String, provenance: Provenance? = nil, action: TrackerAction? = nil) {
        self.value = value
        self.unit = unit
        self.label = label
        self.provenance = provenance
        self.action = action
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s))
        layout {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: value, unit: unit, style: .numeralHero)
                HStack(spacing: Space.xs) {
                    Text(label).textStyle(.headline).foregroundStyle(tone.ink)
                    if let provenance { ProvenanceTag(provenance: provenance) }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("tracker.headline")
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let action { ActionPill(action: action) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Tinted glass in the panel accent (or attention for `.stop`), light tap haptic.
private struct ActionPill: View {
    let action: TrackerAction
    @Environment(\.surfaceTone) private var tone
    @Environment(\.self) private var environment
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action.perform()
        } label: {
            Label(action.title, systemImage: action.systemImage)
                .textStyle(.headline)
                .foregroundStyle(action.emphasis.text(tone, in: environment))
                .padding(.horizontal, Space.xxs)
                .frame(minHeight: Size.pill - 14)
                .fixedSize()
                .contentTransition(.symbolEffect(.replace))
        }
        .prominentGlassButtonStyle()
        .buttonBorderShape(.capsule)
        .tint(action.emphasis.fill(tone))
        .controlSize(.large)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityIdentifier(action.accessibilityID)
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

/// Three sub-stats under the headline; stacks at accessibility sizes.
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
                VStack(alignment: .leading, spacing: 2) {
                    Numeral(value: item.value, unit: item.unit, style: .numeralMedium)
                    Text(item.label).textStyle(.callout).foregroundStyle(tone.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct HeroChip: Identifiable, Sendable {
    let id: String
    let symbol: String
    let value: String
    let label: String

    init(symbol: String, value: String, label: String) {
        self.id = label
        self.symbol = symbol
        self.value = value
        self.label = label
    }
}

/// Two or three facts under the hero chart, separated by thin rules, on the canvas.
struct HeroChips: View {
    private let chips: [HeroChip]
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ chips: [HeroChip]) { self.chips = chips }

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s))
        layout {
            ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                if index > 0, !stacked {
                    Rectangle().fill(tone.hairline).frame(width: 1, height: 36).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: chip.symbol)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(tone.accent)
                            .accessibilityHidden(true)
                        Text(chip.value).textStyle(.sectionTitle).monospacedDigit().foregroundStyle(tone.ink)
                    }
                    Text(chip.label).textStyle(.footnote).foregroundStyle(tone.ink)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
