import SwiftUI
import SwiftData
import FormCore

/// The Sleep page on the night canvas: last night's stages (or nights as bars), the goal and the
/// week's average as chips, last night's duration with Log sleep, then ONE content block (bedtime,
/// wake and consistency). Below the fold: the wind-down Live Activity, up to three insights, and
/// the way into recovery and readiness.
struct SleepTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @Query(sort: \RecoveryCheckIn.date) private var checkIns: [RecoveryCheckIn]
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]
    @AppStorage("recovery.preferredSleepSource") private var preferredSource = ""

    @State private var period: TrackerPeriod = .day
    @State private var recovery = RecoveryModel()
    @State private var sheet: SleepSheet?
    @State private var showsTrends = false
    @State private var windingDown = BedtimeActivityDriver.shared.isRunning

    private var calendar: Calendar { .current }

    private var snapshot: RecoverySnapshot.Result {
        RecoverySnapshot.make(sleep: sleep, checkIns: checkIns, sessions: sessions,
                              restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv,
                              preferredSourceID: preferredSource.isEmpty ? nil : preferredSource)
    }

    var body: some View {
        let r = snapshot
        TrackerPage(tracker: .sleep, period: $period, onTrends: { showsTrends = true }) {
            hero(r)
        } sheet: {
            TrackerHeadline(value: Self.duration(r.lastNight?.asleepSeconds), label: "Sleep · Last night",
                            provenance: r.lastNight == nil ? nil : .measured,
                            action: TrackerAction(title: "Log sleep", systemImage: "plus", accessibilityID: "sleep.log") {
                                sheet = .log
                            })
            TrackerStats([
                TrackerStatItem(value: time(r.lastNight?.bedtime), label: "Bedtime"),
                TrackerStatItem(value: time(r.lastNight?.wakeTime), label: "Wake"),
                TrackerStatItem(value: r.week.consistency?.shortTitle ?? "–", label: "Consistency"),
            ])
        } extras: {
            windDown
            insights(r)
            links(r)
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .log:
                SleepLogSheet(profile: model.profile, isDemo: model.isDemo)
                    .formSheetStyle()
            case .recovery:
                TrainingSheetHost { RecoveryView() }
                    .environment(recovery)
                    .formSheetStyle()
            }
        }
        .task(id: model.isDemo) {
            if model.isDemo { TrainingDemo.seedIfNeeded(in: context) }
            await recovery.refresh(context: context, isDemo: model.isDemo)
        }
        .onChange(of: sleep.count, initial: true) { reportToWidgets() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            windingDown = BedtimeActivityDriver.shared.isRunning
            Task { await recovery.refresh(context: context, isDemo: model.isDemo) }
        }
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .sleep, period: TrendPeriod(rawValue: period.rawValue) ?? .week) }
        .accessibilityIdentifier("sleep.page")
    }

    /// Last night and the week for the Sleep widgets, dated by the morning each night ended.
    private func reportToWidgets() {
        let r = snapshot
        let nights = r.nights.compactMap { n in n.asleepSeconds.map { DatedValue(date: n.night, value: $0 / 60) } }
        let lastNight = r.lastNight?.asleepSeconds.map { $0 / 60 }
        let cal = calendar
        PlatformSync.updateTrackers {
            $0.sleepMinutesLastNight = lastNight
            $0.sleepGoalMinutes = Readiness.enoughSleepSeconds / 60
            $0.week = SnapshotTrackers.week(endingAt: .now, calendar: cal, exerciseMinutes: $0.series(\.exerciseMinutes),
                                            sleepMinutes: nights)
        }
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(_ r: RecoverySnapshot.Result) -> some View {
        if period == .day, let night = r.lastNight, night.hasStages {
            let stages: [(String, Double?)] = [("Awake", night.awakeSeconds), ("REM", night.remSeconds),
                                               ("Core", night.coreSeconds), ("Deep", night.deepSeconds)]
            CapsuleBarChart(values: stages.map { $0.1.map { $0 / 60 } }, labels: stages.map { $0.0 },
                            unit: "min", format: { Format.number($0) })
                .accessibilityIdentifier("sleep.stages")
        } else {
            let bars = SleepInsights.bars(r.nights, by: bucket.component, count: bucket.count, now: .now, calendar: calendar)
            CapsuleBarChart(values: bars.map(\.hours), labels: bars.map { label($0.start) },
                            highlightIndex: bars.indices.last, goal: Readiness.enoughSleepSeconds / 3600,
                            unit: period == .day ? "hours" : "hours a night", format: { Format.number($0, decimals: 1) })
                .accessibilityIdentifier("sleep.chart")
        }
        HeroChips([
            HeroChip(symbol: "flag.fill", value: "7 h", label: "Goal"),
            HeroChip(symbol: "moon.stars.fill", value: Self.duration(r.week.averageAsleepSeconds), label: "7-night average"),
        ])
    }

    /// Day shows the last 7 days, week the last 8 weeks, month the last 6 months.
    private var bucket: (component: Calendar.Component, count: Int) {
        switch period {
        case .day: (.day, 7)
        case .week: (.weekOfYear, 8)
        case .month: (.month, 6)
        }
    }

    private func label(_ start: Date) -> String {
        switch period {
        case .day: start.formatted(.dateTime.weekday(.abbreviated))
        case .week: start.formatted(.dateTime.day())
        case .month: start.formatted(.dateTime.month(.abbreviated))
        }
    }

    /// "7h 20m", a dash when missing.
    static func duration(_ seconds: Double?) -> String {
        guard let seconds else { return "–" }
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    private func time(_ date: Date?) -> String {
        date?.formatted(date: .omitted, time: .shortened) ?? "–"
    }

    // MARK: Sheet

    /// Starts the bedtime Live Activity for tonight at your usual times.
    private var windDown: some View {
        PrimaryButton(title: windingDown ? "End wind-down" : "Start wind-down",
                      systemImage: windingDown ? "stop.fill" : "moon.fill",
                      emphasis: windingDown ? .stop : .accent) {
            let driver = BedtimeActivityDriver.shared
            if windingDown {
                driver.end()
            } else {
                let (bed, wake) = tonight()
                driver.start(bedtime: bed, wake: wake)
            }
            windingDown.toggle()
        }
        .accessibilityIdentifier("sleep.windDown")
    }

    /// Next bedtime from now (from the profile, 23:00 without one) and the wake after it.
    private func tonight() -> (Date, Date) {
        let today = calendar.startOfDay(for: .now)
        let bedMinutes = model.profile?.bedtimeMinutes ?? 23 * 60
        let wakeMinutes = model.profile?.wakeMinutes ?? 7 * 60
        var bed = today.addingTimeInterval(Double(bedMinutes) * 60)
        // Earlier than three hours ago means the next one (a 2:00 bedtime seen at 22:00 is tomorrow's).
        if bed.timeIntervalSinceNow < -3 * 3600 { bed = bed.addingTimeInterval(86_400) }
        var wake = calendar.startOfDay(for: bed).addingTimeInterval(Double(wakeMinutes) * 60)
        while wake <= bed { wake = wake.addingTimeInterval(86_400) }
        return (bed, wake)
    }

    @ViewBuilder
    private func insights(_ r: RecoverySnapshot.Result) -> some View {
        let lines = SleepInsights.make(r.week)
        if r.nights.isEmpty {
            VStack(spacing: Space.s) {
                Image("Scenes/empty-sleep")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .accessibilityHidden(true)
                Text("No nights yet. Log last night, or let Apple Health share your Watch or sleep app.")
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sleep.empty")
        } else if lines.isEmpty {
            PastelCard(.lilac) {
                Text("Three nights in, your patterns show up here.").textStyle(.headline)
            }
        } else {
            ForEach(lines) { line in
                PastelCard(line.kind.pastel) {
                    Label {
                        Text(line.text).textStyle(.headline)
                    } icon: {
                        Image(systemName: line.kind.symbol).accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("sleep.insight.\(line.id)")
            }
        }
    }

    private func links(_ r: RecoverySnapshot.Result) -> some View {
        GroupedPanel(nil) {
            Button {
                Haptics.tap()
                sheet = .recovery
            } label: {
                SettingsRow(symbol: "heart.fill", title: "Recovery and readiness") {
                    HStack(spacing: Space.xs) {
                        Text(r.assessment.level.title).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.inkTertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityIdentifier("sleep.recovery")
            if !model.isDemo, recovery.healthAvailable {
                Button {
                    Haptics.tap()
                    Task {
                        await recovery.connectHealth(context: context, isDemo: model.isDemo)
                        switch recovery.syncState {
                        case .synced: Haptics.success()
                        case .unavailable: Haptics.error()
                        case .idle, .syncing: break
                        }
                    }
                } label: {
                    SettingsRow(symbol: "heart.text.square", title: "Sync Apple Health") {
                        if recovery.syncState == .syncing { ProgressView() }
                    }
                }
                .accessibilityIdentifier("sleep.connectHealth")
            }
        }
        .buttonStyle(.plain)
    }
}

enum SleepSheet: String, Identifiable {
    case log, recovery
    var id: String { rawValue }
}

extension SleepConsistency {
    var shortTitle: String {
        switch self {
        case .steady: "Steady"
        case .variable: "Varies"
        case .irregular: "Irregular"
        }
    }
}

extension SleepInsight.Kind {
    var pastel: Pastel {
        switch self {
        case .duration: .lilac
        case .routine: .sky
        case .trend: .mint
        }
    }

    var symbol: String {
        switch self {
        case .duration: "moon.zzz.fill"
        case .routine: "clock.fill"
        case .trend: "chart.line.uptrend.xyaxis"
        }
    }
}
