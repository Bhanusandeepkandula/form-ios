import SwiftUI
import SwiftData
import FormCore

/// Every metric, any past day. Metric chips, a W / M / Y / All range, the average with its change,
/// capsule bars (a line for weight), one insight, two tiles (streak, best or total) and a month of
/// goal rings that open each day.
/// Pushed onto an existing navigation stack; it does not create one.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MealLog.day) private var meals: [MealLog]
    @Query(sort: \WaterLog.date) private var water: [WaterLog]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @AppStorage("recovery.preferredSleepSource") private var preferredSleepSource = ""
    @AppStorage(WaterGoal.overrideKey) private var waterOverride: Double = 0
    @AppStorage("history.metric") private var metricRaw = HistoryMetric.energy.rawValue
    @State private var range: HistoryRange = .week
    @State private var steps: [DatedValue] = []
    @State private var selectedDay: HistoryDaySelection?
    @Namespace private var rangeSelection

    init() {}

    private var metric: HistoryMetric { HistoryMetric(rawValue: metricRaw) ?? .energy }
    private let canvas = SurfaceTone.canvas

    var body: some View {
        let data = HistoryData(meals: meals, water: water, weights: weights, sessions: sessions, sleep: sleep, steps: steps,
                               preferredSleepSource: preferredSleepSource.isEmpty ? nil : preferredSleepSource)
        let targets = HistoryTargets(plan: model.plan, waterGoalMl: HistoryTargets.waterGoal(
            weights: weights, profileWeightKg: model.profile?.weightKg, overrideMl: waterOverride))
        let series = data.series(metric, range: range)

        ScreenScroll(funFact: .you) {
            VStack(alignment: .leading, spacing: Space.m) {
                DemoBanner()
                metricPicker
                rangePicker
                hero(series, earliest: data.earliest)
                HistoryChart(metric: metric, series: series, targets: targets.lines(for: metric))
                    .id("\(metric.rawValue)-\(range.rawValue)")
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                insight(series, data: data, targets: targets)
                tiles(series, data: data, targets: targets)
                Panel(title: "Goals") {
                    HistoryCalendar(data: data, goals: targets.goals) { date in
                        selectedDay = HistoryDaySelection(date: date)
                    }
                }
            }
        }
        .navigationTitle("History")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.large)
        .canvasNavigationBar()
        // The day sits on the canvas like this screen, with Done where every other sheet has it.
        .sheet(item: $selectedDay) { day in
            NavigationStack {
                DayDetailView(date: day.date)
                    .navigationBarTitleDisplayMode(.inline)
                    .canvasNavigationBar()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") {
                                Haptics.press()
                                selectedDay = nil
                            }
                            .canvasBarButton()
                            .accessibilityIdentifier("day.done")
                        }
                    }
            }
            .tint(Palette.panelAccent)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.sheet)
            .presentationBackground(Palette.canvas)
        }
        .task { await loadSteps() }
        .accessibilityIdentifier("history.screen")
    }

    // MARK: Pickers

    /// The selected chip is scrolled into view (on appear too, since the choice is remembered),
    /// so a metric past the right edge is never selected but hidden.
    private var metricPicker: some View {
        ScrollViewReader { proxy in
            metricChips
                .onAppear { proxy.scrollTo(metricRaw, anchor: .center) }
                .onChange(of: metricRaw) { _, new in
                    withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { proxy.scrollTo(new, anchor: .center) }
                }
        }
    }

    private var metricChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(HistoryMetric.allCases) { item in
                    let isSelected = item == metric
                    Button {
                        guard item != metric else { return }
                        Haptics.selection()
                        withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { metricRaw = item.rawValue }
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .labelStyle(.titleAndIcon)
                            .symbolRenderingMode(.hierarchical)
                            .textStyle(.subheadline)
                            .foregroundStyle(isSelected ? canvas.onAccent : canvas.ink)
                            .padding(.horizontal, Space.m)
                            .frame(minHeight: Size.minTouch)
                            .background(Capsule().fill(isSelected ? canvas.accent : canvas.unselected))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("history.metric.\(item.rawValue)")
                    .id(item.rawValue)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Space.gutter, for: .scrollContent)
        .padding(.horizontal, -Space.gutter)
    }

    private var rangePicker: some View {
        HStack(spacing: Space.xxs) {
            ForEach(HistoryRange.allCases) { item in
                let isSelected = item == range
                Button {
                    guard item != range else { return }
                    Haptics.selection()
                    withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { range = item }
                } label: {
                    Text(item.shortTitle)
                        .textStyle(.subheadline)
                        .foregroundStyle(isSelected ? canvas.onAccent : canvas.ink)
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch - Space.xs)
                        .background {
                            if isSelected {
                                Capsule().fill(canvas.accent).matchedGeometryEffect(id: "range", in: rangeSelection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.rangeName(item))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("history.range.\(item.rawValue)")
            }
        }
        .padding(Space.xxs)
        .frame(minHeight: Size.minTouch)
        .background(Capsule().fill(canvas.unselected))
    }

    // MARK: Hero

    private func hero(_ series: HistorySeries, earliest: Date?) -> some View {
        let value: Double? = metric.usesTotal ? (series.daysWithData > 0 ? series.total : nil) : series.average
        let change = metric.usesTotal ? series.totalChange : series.averageChange
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text(Self.intervalText(series)).textStyle(.footnote).foregroundStyle(canvas.ink2)
            Numeral(value: value.map { metric.format($0) } ?? Format.missing,
                    unit: value == nil ? nil : (metric == .workouts && value == 1 ? "session" : metric.unit), style: .numeralHero)
            HStack(spacing: Space.xs) {
                Text(metric.usesTotal ? "Total" : "Daily average").textStyle(.footnote).foregroundStyle(canvas.ink2)
                if let change {
                    changePill(change, range: series.range)
                } else if series.range == .all, let earliest {
                    Text("Since \(earliest.formatted(.dateTime.month(.abbreviated).year()))")
                        .textStyle(.footnote).foregroundStyle(canvas.ink3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.hero")
    }

    private func changePill(_ change: Double, range: HistoryRange) -> some View {
        let symbol = abs(change) < 0.05 ? "arrow.right" : (change > 0 ? "arrow.up.right" : "arrow.down.right")
        return HStack(spacing: Space.xxs) {
            Image(systemName: symbol).font(.caption.weight(.bold))
            Text("\(metric.format(abs(change))) \(metric.unit)").textStyle(.caption).monospacedDigit()
            Text(Self.previousName(range)).textStyle(.caption).foregroundStyle(canvas.ink3)
        }
        .foregroundStyle(canvas.ink)
        .padding(.horizontal, Space.xs).padding(.vertical, 3)
        .background(Capsule().fill(canvas.unselected))
        .contentTransition(.numericText())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(change > 0 ? "Up" : change < 0 ? "Down" : "No change") \(metric.format(abs(change))) \(metric.unit) \(Self.previousName(range))")
    }

    // MARK: Insight

    @ViewBuilder
    private func insight(_ series: HistorySeries, data: HistoryData, targets: HistoryTargets) -> some View {
        let spark = series.buckets.compactMap(\.value).suffix(14).map { $0 }
        if series.daysWithData < 3 {
            InsightCard(kind: .info, symbol: metric.symbol, headline: "Log 3 days to see this")
        } else if let isMet = targets.isMet(metric) {
            let hits = HistoryStats.hitCount(data.daily(metric), in: series.interval, where: isMet)
            let ratio = hits.of == 0 ? 0 : Double(hits.hit) / Double(hits.of)
            InsightCard(kind: ratio >= 0.7 ? .good : (ratio < 0.4 ? .watch : .info), symbol: metric.symbol,
                        headline: "Goal met \(hits.hit) of \(hits.of) days",
                        evidence: targets.targetText(for: metric).map { "Target \($0)" },
                        series: spark)
        } else if metric == .weight {
            let inRange = data.daily(.weight).filter { $0.date >= series.interval.start && $0.date < series.interval.end }
            if let first = inRange.first, let last = inRange.last {
                let delta = last.value - first.value
                InsightCard(kind: delta <= 0 ? .good : .info, symbol: metric.symbol,
                            headline: abs(delta) < 0.1 ? "Holding steady"
                                : "\(delta < 0 ? "Down" : "Up") \(Format.number(abs(delta), decimals: 1)) kg",
                            evidence: "\(Format.number(first.value, decimals: 1)) to \(Format.number(last.value, decimals: 1)) kg",
                            series: spark)
            }
        } else {
            let weeks = max(series.interval.duration / (7 * 86_400), 1)
            InsightCard(kind: .info, symbol: metric.symbol,
                        headline: series.total == 1 ? "1 session" : "\(Format.number(series.total)) sessions",
                        evidence: "\(Format.number(series.total / weeks, decimals: 1)) a week",
                        series: spark)
        }
    }

    // MARK: Tiles

    private func tiles(_ series: HistorySeries, data: HistoryData, targets: HistoryTargets) -> some View {
        let streak = currentStreak(data: data, targets: targets)
        let streakUnit = metric == .workouts ? "wk" : "d"
        let bestLabel = series.best.map {
            "\(metric.higherIsBetter ? "Best" : "Lowest"), \($0.date.formatted(.dateTime.day().month(.abbreviated)))"
        } ?? (metric.higherIsBetter ? "Best day" : "Lowest")
        let showsTotal = [HistoryMetric.steps, .water, .energy].contains(metric)
        // Streak with the longest run beside it, then the best day (or the total for summed metrics).
        return TileGrid {
            StatTile(symbol: "flame", value: "\(streak.current)", unit: streakUnit,
                     label: "Streak, best \(streak.longest)", tint: Palette.attention)
            if showsTotal {
                StatTile(symbol: "sum", value: series.daysWithData > 0 ? metric.format(series.total) : Format.missing,
                         unit: series.daysWithData > 0 ? metric.unit : nil, label: "Total")
            } else {
                StatTile(symbol: "star.fill", value: series.best.map { metric.format($0.value) } ?? Format.missing,
                         unit: series.best == nil ? nil : metric.unit, label: bestLabel)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.tiles")
    }

    private func currentStreak(data: HistoryData, targets: HistoryTargets) -> HistoryStreak {
        let days = data.values(metric)
        switch metric {
        case .workouts:
            return HistoryStats.weekStreak(Set(days.keys), now: .now, calendar: data.calendar)
        case .weight:
            return HistoryStats.dayStreak(Set(days.keys), now: .now, calendar: data.calendar)
        default:
            guard let isMet = targets.isMet(metric) else { return HistoryStreak(current: 0, longest: 0) }
            return HistoryStats.dayStreak(data.daily(metric), now: .now, calendar: data.calendar, where: isMet)
        }
    }

    // MARK: Data

    private func loadSteps() async {
        if model.isDemo {
            steps = HistoryDemo.steps(endingAt: .now)
            return
        }
        let start = Calendar.current.date(byAdding: .day, value: -730, to: .now) ?? .now
        steps = await model.health.dailySteps(from: start, through: .now)
    }

    // MARK: Text

    static func rangeName(_ range: HistoryRange) -> String {
        switch range {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .all: "All time"
        }
    }

    static func previousName(_ range: HistoryRange) -> String {
        switch range {
        case .week: "vs prior 7 days"
        case .month: "vs prior 30 days"
        case .year: "vs prior year"
        case .all: ""
        }
    }

    static func intervalText(_ series: HistorySeries) -> String {
        let start = series.interval.start
        let end = series.interval.end.addingTimeInterval(-1)
        switch series.range {
        case .week, .month:
            return "\(start.formatted(.dateTime.day().month(.abbreviated)))–\(end.formatted(.dateTime.day().month(.abbreviated)))"
        case .year, .all:
            return "\(start.formatted(.dateTime.month(.abbreviated).year()))–\(end.formatted(.dateTime.month(.abbreviated).year()))"
        }
    }
}
