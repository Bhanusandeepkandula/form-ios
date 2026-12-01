import SwiftUI
import FormCore

/// The Steps page: capsule bars for the period, goal (tap to change) and percent chips, today's
/// steps with a Start walk action, then ONE content block: distance, active energy and floors, or
/// while a walk runs a live card with its timer, steps, distance and goal ring (a summary once it
/// ends). The insight cards, and the day's stats while a walk card shows, sit below the fold.
struct StepsTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period: TrackerPeriod = .day
    @State private var history: ActivityHistory?
    @State private var showsTrends = false
    @State private var showsGoal = false
    @State private var showsShare = false
    @State private var showsMovement = false
    @AppStorage(StepGoal.storageKey) private var storedGoal: Double = DailyInsights.defaultStepGoal

    private var walk: WalkSession { .shared }
    private var calendar: Calendar { .current }
    private var goal: Double { storedGoal > 0 ? storedGoal : DailyInsights.defaultStepGoal }

    var body: some View {
        let now = Date.now
        let daily = history?.steps ?? []
        let today = StepsHistory.value(daily, on: now, calendar: calendar)
        let live = walk.isRunning ? max(today ?? 0, Double(walk.baseSteps + walk.steps)) : today
        TrackerPage(tracker: .steps, period: $period, onTrends: { showsTrends = true }) {
            hero(daily, today: live, now: now)
        } sheet: {
            TrackerHeadline(value: live.map { Format.number($0) } ?? "–", label: "Steps today",
                            provenance: live == nil ? nil : .measured, action: walkAction(today: live),
                            share: TrackerShare(accessibilityID: "steps.share") { showsShare = true })
            if walk.isRunning, let startedAt = walk.startedAt {
                WalkLiveCard(startedAt: startedAt, steps: walk.steps, distance: distance(walk.meters),
                             fraction: (live ?? 0) / goal)
                    .transition(.opacity)
            } else if let summary = walk.summary {
                WalkSummaryCard(summary: summary, distance: distance(summary.meters)) { walk.summary = nil }
                    .transition(.opacity)
            } else if !model.isDemo, history != nil, daily.isEmpty {
                HealthConnectCard(what: "steps") { await load() }
            } else {
                TrackerStats(stats(now: now))
            }
        } extras: {
            // A walk card takes the content block, so the day's stats move below the fold.
            if walk.isRunning || walk.summary != nil {
                TrackerStats(stats(now: now))
            }
            movementLink
            insights(daily, now: now)
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .onChange(of: walk.isRunning) { _, running in
            if !running { Task { await load() } }
        }
        .onChange(of: goal) { _, goal in
            PlatformSync.updateTrackers { $0.stepGoal = goal }
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: walk.isRunning)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: walk.summary)
        .sensoryFeedback(.success, trigger: walk.summary) { _, new in new != nil }
        .goalCelebration(reached: walk.isRunning && Double(walk.baseSteps) < goal && (live ?? 0) >= goal,
                         title: "Step goal reached on this walk. Lovely.")
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .steps, period: TrendPeriod(rawValue: period.rawValue) ?? .week) }
        .fullScreenCover(isPresented: $showsGoal) { StepGoalSetter().swipeDownToDismiss() }
        .fullScreenCover(isPresented: $showsShare) { StepsShareSheet().swipeDownToDismiss() }
        .sheet(isPresented: $showsMovement) {
            NavigationStack { MovementView() }.formSheetStyle()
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
            HeroChip(symbol: "flag.fill", value: Format.number(goal), label: "Daily goal",
                     accessibilityID: "steps.goal.open") { showsGoal = true },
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
            // The summary lands at once and plays success, so the pill skips its press.
            return TrackerAction(title: "End walk", systemImage: "stop.fill", accessibilityID: "steps.walk",
                                 emphasis: .stop, haptic: false) { walk.end() }
        }
        return TrackerAction(title: "Start walk", systemImage: "figure.walk", accessibilityID: "steps.walk") {
            walk.start(todaySteps: Int(today ?? 0), goal: Int(goal))
        }
    }

    private func stats(now: Date) -> [TrackerStatItem] {
        let metres = history.flatMap { StepsHistory.value($0.distanceMeters, on: now, calendar: calendar) }
        let kcal = history.flatMap { StepsHistory.value($0.activeKcal, on: now, calendar: calendar) }
        let floors = history.flatMap { StepsHistory.value($0.flights, on: now, calendar: calendar) }
        let shown = metres.map(distance)
        return [
            TrackerStatItem(value: shown?.value ?? "–", unit: distance(0).unit, label: "Distance"),
            TrackerStatItem(value: kcal.map { Format.number($0) } ?? "–", unit: "kcal", label: "Active energy"),
            TrackerStatItem(value: floors.map { Format.number($0) } ?? "–", label: "Floors"),
        ]
    }

    /// Metres in the person's unit, two decimals.
    private func distance(_ metres: Double) -> (value: String, unit: String) {
        let metric = model.profile?.prefersMetric ?? true
        return (Format.number(metric ? metres / 1_000 : metres / 1_609.344, decimals: 2), metric ? "km" : "mi")
    }

    /// Opens the Movement page: every Apple Health movement and heart metric, latest first.
    private var movementLink: some View {
        Button {
            Haptics.tap()
            showsMovement = true
        } label: {
            PastelCard(.mint) {
                HStack(spacing: Space.s) {
                    Label("Movement", systemImage: "figure.walk.motion").textStyle(.headline)
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right").textStyle(.footnote).accessibilityHidden(true)
                }
                Text("Distance, walking speed, heart rate and more from Apple Health.")
                    .textStyle(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Movement")
        .accessibilityIdentifier("steps.movement")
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
                    .textStyle(.subheadline)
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
            history = HistoryDemo.activity(from: start, through: now, calendar: calendar)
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

// MARK: - Walk cards

/// While walking: a soft pulsing dot, the ticking time, steps and distance this walk, and a
/// ring toward today's goal.
private struct WalkLiveCard: View {
    let startedAt: Date
    let steps: Int
    let distance: (value: String, unit: String)
    let fraction: Double

    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.xs) {
                Image(systemName: "circle.fill")
                    .font(.caption2)
                    .foregroundStyle(Palette.success)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                Text("Walking").textStyle(.headline).foregroundStyle(tone.ink)
                Spacer(minLength: Space.xs)
                Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
                    .textStyle(.numeralMedium)
                    .monospacedDigit()
                    .foregroundStyle(tone.ink)
                    .accessibilityLabel("Elapsed")
                    .accessibilityIdentifier("steps.walk.elapsed")
            }
            HStack(spacing: Space.l) {
                ring
                VStack(alignment: .leading, spacing: Space.s) {
                    stat(Format.number(Double(steps)), unit: "steps", label: "This walk")
                    stat(distance.value, unit: distance.unit, label: "Distance")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(Space.m + Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.elevated))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("steps.walk.live")
    }

    private var ring: some View {
        let clamped = min(max(fraction, 0), 1)
        let percent = Int((clamped * 100).rounded(.down))
        return ZStack {
            Circle().stroke(Palette.inkTertiary.opacity(0.25), lineWidth: 8)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(tone.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(percent)%").textStyle(.headline).monospacedDigit().foregroundStyle(tone.ink)
        }
        .frame(width: 84, height: 84)
        .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: clamped)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily goal")
        .accessibilityValue("\(percent) percent")
    }

    private func stat(_ value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Numeral(value: value, unit: unit, style: .numeralMedium)
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// After a walk: time, steps and distance, until it is dismissed or the next walk starts.
private struct WalkSummaryCard: View {
    let summary: WalkSummary
    let distance: (value: String, unit: String)
    let dismiss: @MainActor () -> Void

    var body: some View {
        PastelCard(.pistachio) {
            HStack(alignment: .firstTextBaseline) {
                Text("Walk done. Nice one.").textStyle(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.xs)
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -Space.s)
                .padding(.vertical, -Space.s)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("steps.walk.summary.dismiss")
            }
            TrackerStats([
                TrackerStatItem(value: WorkoutClock.text(summary.duration), label: "Time"),
                TrackerStatItem(value: Format.number(Double(summary.steps)), label: "Steps"),
                TrackerStatItem(value: distance.value, unit: distance.unit, label: "Distance"),
            ])
        }
        .accessibilityIdentifier("steps.walk.summary")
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
