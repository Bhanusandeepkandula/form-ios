import SwiftUI
import FormCore

/// Weekly summary, full screen on the canvas (from the Overview's "View summary" pill): this
/// week's total and daily average, a tick track toward the weekly step goal (7 x the daily goal),
/// the percent of that goal with the trend against last week, four glass tiles (days at goal,
/// best streak, best day, water) and Share. Steps come from Apple Health through the Overview's
/// context; days without data are shown as no data, never as zero.
struct WeeklySummaryView: View {
    let context: OverviewContext

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    @State private var shareImage: Image? = nil

    var body: some View {
        let week = WeeklySummary(context, calendar: .current)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                WeeklySummaryContent(week: week, unit: unit) { dismiss() }
                share
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background { WeeklySummaryBackground().ignoresSafeArea() }
        .task(id: "\(unit.rawValue)-\(scheme == .dark)-\(ThemeStore.shared.theme.rawValue)-\(context.now.timeIntervalSince1970)") {
            renderShareImage(week)
        }
        .accessibilityIdentifier("weeklySummary.page")
    }

    // MARK: Share

    @ViewBuilder
    private var share: some View {
        if let shareImage {
            ShareLink(item: shareImage, preview: SharePreview("Weekly summary", image: shareImage)) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .textStyle(.headline)
                    .foregroundStyle(Palette.onCanvas)
                    .padding(.horizontal, Space.xl)
                    .frame(minHeight: Size.pill)
                    .glassBackground(Capsule())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("weeklySummary.share")
        }
    }

    /// The summary as a phone-width image for the share sheet: no close or share button, flat
    /// tiles (glass does not render off screen), the default text size.
    private func renderShareImage(_ week: WeeklySummary) {
        let card = WeeklySummaryContent(week: week, unit: unit, isSnapshot: true)
            .padding(Space.gutter)
            .frame(width: 390)
            .background { WeeklySummaryBackground() }
            .tone(.canvas)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: card)
        renderer.scale = displayScale
        shareImage = renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// The canvas with a warm glow (subtle, so on-canvas text keeps 4.5:1 on every theme).
private struct WeeklySummaryBackground: View {
    var body: some View {
        ZStack {
            ThemeCanvasBackground()
            GlowBackground(.sunset)
        }
    }
}

// MARK: - Content

/// Everything on the summary except Share, so the screen and the shared image match.
private struct WeeklySummaryContent: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    let week: WeeklySummary
    let unit: WaterUnit
    var isSnapshot = false
    var onClose: (@MainActor () -> Void)? = nil

    private var stacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            header
            stats
            VStack(alignment: .leading, spacing: Space.s) {
                OverviewTickTrack(fraction: week.fraction)
                    .accessibilityHidden(true)
                Label("Weekly step goal: \(Format.number(week.weeklyGoal))", systemImage: "flag.fill")
                    .textStyle(.subheadline)
                    .foregroundStyle(tone.ink2)
            }
            hero
            tiles
            if week.isSample {
                Text("Sample data. Your own week shows here once Apple Health has steps.")
                    .textStyle(.subheadline)
                    .foregroundStyle(tone.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Weekly summary").textStyle(.largeTitle).foregroundStyle(tone.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Your week at a glance").textStyle(.subheadline).foregroundStyle(tone.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onClose {
                GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close", action: onClose)
                    .accessibilityIdentifier("weeklySummary.close")
            }
        }
    }

    // MARK: Stats

    private var stats: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.l))
        return layout {
            stat(week.total, label: "Total steps", symbol: "shoeprints.fill")
            if !stacked {
                Rectangle().fill(tone.hairline)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            stat(week.average, label: "Daily average", symbol: "waveform.path.ecg")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stat(_ value: Double?, label: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value.map { Format.number($0) } ?? Format.missing, style: .numeralLarge)
            Label(label, systemImage: symbol)
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value.map { "\(Format.number($0)) steps" } ?? "No data")
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: week.total == nil ? Format.missing : Format.number(Double(week.percent)),
                    unit: week.total == nil ? nil : "%", style: .numeralHero)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Weekly step goal")
                .accessibilityValue(week.total == nil ? "No data" : "\(week.percent) percent")
            if let trend = week.trend {
                Label(trend.title, systemImage: trend.symbol)
                    .textStyle(.subheadline)
                    .foregroundStyle(tone.ink)
                    .accessibilityLabel("\(trend.title), at the same point in the week")
            }
        }
    }

    // MARK: Tiles

    @ViewBuilder
    private var tiles: some View {
        let goals = tile(days: week.daysAtGoal, label: "Goals achieved", symbol: "checkmark.seal.fill")
        let streak = tile(days: week.bestStreak, label: "Best streak", symbol: "flame.fill")
        let best = tile(value: week.bestDay.map { Format.number($0.steps) } ?? Format.missing, unit: nil,
                        label: week.bestDay.map { "Best day, \($0.date.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Best day",
                        symbol: "bolt.fill",
                        spoken: week.bestDay.map { "\(Format.number($0.steps)) steps" } ?? "No data")
        let water = week.waterMl.map { unit.totalParts($0) }
        let drink = tile(value: water?.value ?? Format.missing, unit: water?.unit, label: "Water intake", symbol: "drop.fill",
                         spoken: week.waterMl.map { unit.spoken($0) } ?? "No data")
        if stacked {
            VStack(spacing: Space.s) { goals; streak; best; drink }
        } else {
            // Grid, not LazyVGrid: lazy stacks do not draw in ImageRenderer.
            Grid(horizontalSpacing: Space.s, verticalSpacing: Space.s) {
                GridRow { goals; streak }
                GridRow { best; drink }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tile(days: Int?, label: String, symbol: String) -> some View {
        tile(value: days.map { Format.number(Double($0)) } ?? Format.missing,
             unit: days.map { $0 == 1 ? "day" : "days" }, label: label, symbol: symbol,
             spoken: days.map { "\($0) \($0 == 1 ? "day" : "days")" } ?? "No data")
    }

    private func tile(value: String, unit: String?, label: String, symbol: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value, unit: unit, style: .numeralLarge)
            Label(label, systemImage: symbol)
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(SummaryTile(isSnapshot: isSnapshot))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
    }
}

/// Glass on screen; the canvas well (the same fallback glass uses) in the shared image.
private struct SummaryTile: ViewModifier {
    @Environment(\.surfaceTone) private var tone
    let isSnapshot: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        if isSnapshot {
            content.background(shape.fill(tone.well))
        } else {
            content.glassBackground(shape)
        }
    }
}

// MARK: - Numbers

/// This week (Monday first) up to today. Days without steps are no data: they add nothing to
/// the total, are left out of the average and break a streak.
struct WeeklySummary {
    enum Trend {
        case higher, lower, same

        var title: String {
            switch self {
            case .higher: "Higher than last week"
            case .lower: "Lower than last week"
            case .same: "Same as last week"
            }
        }

        var symbol: String {
            switch self {
            case .higher: "chart.line.uptrend.xyaxis"
            case .lower: "chart.line.downtrend.xyaxis"
            case .same: "arrow.right"
            }
        }
    }

    let goal: Double
    /// One value per day so far this week; nil = no data.
    let steps: [Double?]
    let dates: [Date]
    /// Last week up to the same weekday, nil without data.
    let previousTotal: Double?
    /// This week's water so far, nil when nothing was logged.
    let waterMl: Double?
    let isSample: Bool

    init(_ c: OverviewContext, calendar: Calendar) {
        let today = calendar.startOfDay(for: c.now)
        let start = OverviewDates.weekStart(c.now, calendar: calendar)
        let byDay = OverviewDates.byDay(c.steps, calendar: calendar)
        dates = OverviewDates.days(from: start, calendar: calendar).filter { $0 <= today }
        steps = dates.map { byDay[$0] }
        goal = c.stepGoal
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let lastStart = calendar.date(byAdding: .day, value: -7, to: start) ?? start
        let lastEnd = calendar.date(byAdding: .day, value: -7, to: end) ?? end
        let previous = OverviewDates.values(c.steps, from: lastStart, to: lastEnd, calendar: calendar)
        previousTotal = previous.isEmpty ? nil : previous.reduce(0, +)
        let water = OverviewDates.values(c.waterMl, from: start, to: end, calendar: calendar).filter { $0 > 0 }
        waterMl = water.isEmpty ? nil : water.reduce(0, +)
        isSample = c.isSampleData
    }

    private var logged: [Double] { steps.compactMap { $0 } }

    var weeklyGoal: Double { goal * 7 }
    var total: Double? { logged.isEmpty ? nil : logged.reduce(0, +) }
    var average: Double? { OverviewDates.mean(logged) }
    var fraction: Double { weeklyGoal > 0 ? (total ?? 0) / weeklyGoal : 0 }
    /// Rounded down, so 99.6 % never reads as the goal reached.
    var percent: Int { Int((fraction * 100).rounded(.down)) }

    var trend: Trend? {
        guard let total, let previousTotal else { return nil }
        if total.rounded() == previousTotal.rounded() { return .same }
        return total > previousTotal ? .higher : .lower
    }

    var daysAtGoal: Int? {
        guard !logged.isEmpty, goal > 0 else { return nil }
        return logged.filter { $0 >= goal }.count
    }

    var bestStreak: Int? {
        guard !logged.isEmpty, goal > 0 else { return nil }
        var best = 0, run = 0
        for day in steps {
            run = (day ?? 0) >= goal ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    var bestDay: (date: Date, steps: Double)? {
        zip(dates, steps)
            .compactMap { date, value in value.map { (date: date, steps: $0) } }
            .max { $0.steps < $1.steps }
    }
}
