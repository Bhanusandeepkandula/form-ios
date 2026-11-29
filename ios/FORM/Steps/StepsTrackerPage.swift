import SwiftUI
import FormCore

/// The Steps page: capsule bars for the period, goal and percent chips, today's steps with a
/// Start walk action, distance, active energy and floors, and up to three insight cards.
struct StepsTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var period: TrackerPeriod = .day
    @State private var history: ActivityHistory?

    private var walk: WalkSession { .shared }
    private var calendar: Calendar { .current }
    private var goal: Double { DailyInsights.defaultStepGoal }

    var body: some View {
        let now = Date.now
        let daily = history?.steps ?? []
        let today = StepsHistory.value(daily, on: now, calendar: calendar)
        let live = walk.isRunning ? max(today ?? 0, Double(walk.baseSteps + walk.steps)) : today
        TrackerPage(tracker: .steps, period: $period) {
            hero(daily, today: live, now: now)
        } sheet: {
            TrackerHeadline(value: live.map { Format.number($0) } ?? "–", label: "Steps · Today",
                            provenance: live == nil ? nil : .measured, action: walkAction(today: live))
            TrackerStats(stats(now: now))
            insights(daily, now: now)
        }
        .task(id: model.isDemo) { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .onChange(of: walk.isRunning) { _, running in
            if !running { Task { await load() } }
        }
        .accessibilityIdentifier("steps.page")
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(_ daily: [DatedValue], today: Double?, now: Date) -> some View {
        let bars = StepsHistory.bars(daily, period: period.stepsPeriod, now: now, calendar: calendar)
        CapsuleBarChart(values: bars.map(\.value), labels: bars.map { label($0.start) },
                        highlightIndex: bars.lastIndex(where: \.isCurrent), goal: goal,
                        unit: period == .day ? "steps" : "steps a day", format: { Format.compact($0) })
            .accessibilityIdentifier("steps.chart")
        HeroChips([
            HeroChip(symbol: "flag.fill", value: Format.number(goal), label: "Daily goal"),
            HeroChip(symbol: "percent", value: "\(Int(((today ?? 0) / goal * 100).rounded(.down)))%", label: "Completed"),
        ])
    }

    private func label(_ start: Date) -> String {
        switch period {
        case .day: start.formatted(.dateTime.weekday(.abbreviated))
        case .week: start.formatted(.dateTime.day())
        case .month: start.formatted(.dateTime.month(.abbreviated))
        }
    }

    // MARK: Sheet

    private func walkAction(today: Double?) -> TrackerAction {
        if walk.isRunning {
            return TrackerAction(title: "End walk", systemImage: "stop.fill", accessibilityID: "steps.walk") { walk.end() }
        }
        return TrackerAction(title: "Start walk", systemImage: "figure.walk", accessibilityID: "steps.walk") {
            walk.start(todaySteps: Int(today ?? 0), goal: Int(goal))
        }
    }

    private func stats(now: Date) -> [TrackerStatItem] {
        let metres = history.flatMap { StepsHistory.value($0.distanceMeters, on: now, calendar: calendar) }
        let kcal = history.flatMap { StepsHistory.value($0.activeKcal, on: now, calendar: calendar) }
        let floors = history.flatMap { StepsHistory.value($0.flights, on: now, calendar: calendar) }
        let metric = model.profile?.prefersMetric ?? true
        let distance = metres.map { metric ? $0 / 1_000 : $0 / 1_609.344 }
        return [
            TrackerStatItem(value: distance.map { Format.number($0, decimals: 2) } ?? "–", unit: metric ? "km" : "mi", label: "Distance"),
            TrackerStatItem(value: kcal.map { Format.number($0) } ?? "–", unit: "kcal", label: "Active energy"),
            TrackerStatItem(value: floors.map { Format.number($0) } ?? "–", label: "Floors"),
        ]
    }

    @ViewBuilder
    private func insights(_ daily: [DatedValue], now: Date) -> some View {
        let lines = StepsHistory.insights(daily, goal: goal, now: now, calendar: calendar)
        if history != nil, daily.isEmpty {
            VStack(spacing: Space.s) {
                Image("Scenes/empty-steps")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .accessibilityHidden(true)
                Text("No steps yet. Carry your iPhone or wear your Watch, and allow Steps in Apple Health.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("steps.empty")
        } else if lines.isEmpty, history != nil {
            PastelCard(.lemon) {
                Text("Walk 3 days to see your patterns.").textStyle(.headline)
            }
        } else {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                PastelCard(line.kind.pastel(index)) {
                    Label {
                        Text(line.text).textStyle(.headline)
                    } icon: {
                        Image(systemName: line.symbol).accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("steps.insight.\(line.id)")
            }
        }
    }

    // MARK: Data

    private func load() async {
        let now = Date.now
        let start = StepsHistory.rangeStart(now: now, calendar: calendar)
        if model.isDemo {
            let steps = HistoryDemo.steps(endingAt: now, days: (calendar.dateComponents([.day], from: start, to: now).day ?? 180) + 1)
            // Sample data only: rough per-step conversions so the stats are not blank.
            history = ActivityHistory(steps: steps,
                                      distanceMeters: steps.map { DatedValue(date: $0.date, value: $0.value * 0.75) },
                                      activeKcal: steps.map { DatedValue(date: $0.date, value: $0.value * 0.04) },
                                      flights: steps.map { DatedValue(date: $0.date, value: ($0.value / 1_000).rounded()) })
        } else {
            history = await model.health.activity(from: start, through: now)
        }
        let metres = history.flatMap { StepsHistory.value($0.distanceMeters, on: now, calendar: calendar) }
        PlatformSync.updateTrackers {
            $0.distanceMeters = metres
            $0.stepGoal = goal
        }
    }
}

private extension TrackerPeriod {
    var stepsPeriod: StepsHistory.Period {
        switch self {
        case .day: .day
        case .week: .week
        case .month: .month
        }
    }
}

extension StepsHistory.Insight.Kind {
    /// Good news is green-ish, a nudge is peach, the rest rotate so neighbours differ.
    func pastel(_ index: Int) -> Pastel {
        switch self {
        case .good: .pistachio
        case .watch: .peach
        case .info: [Pastel.lemon, .sky, .lilac][index % 3]
        }
    }
}
