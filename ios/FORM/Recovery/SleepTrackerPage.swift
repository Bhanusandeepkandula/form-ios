import SwiftUI
import SwiftData
import FormCore

/// The Sleep page on the night canvas: last night's stages (or nights as bars), the goal and the
/// week's average as chips, last night's duration with Start night, then ONE content block
/// (bedtime, wake and consistency). Start night opens the bedtime sheet, then the night screen
/// (`NightModeView`) while FORM tracks the night on this iPhone, then the morning report. Below
/// the fold: tracked nights, the wind-down Live Activity, up to three insights, logging a night by
/// hand and the way into recovery and readiness.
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
    @State private var trackedNights: [TrackedNightRow] = []
    /// A report to open once the night screen is gone and this page is on screen.
    @State private var pendingReport: UUID?
    @State private var showsNight = false
    @Environment(TrackerSelection.self) private var selection: TrackerSelection?

    private var night: NightTracker { .shared }

    private var calendar: Calendar { .current }

    /// Hours a night for the person's age (NSF guide), the same range Overview uses.
    private var sleepRange: ValueRange { OverviewPlanner.sleepRange(ageYears: model.profile?.ageYears) }
    private var goalSeconds: Double { sleepRange.lower * 3600 }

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
                            provenance: r.lastNight.map { $0.source == NightEstimator.source ? Provenance.estimated : Provenance.measured },
                            action: TrackerAction(title: "Start night", systemImage: "moon.stars.fill",
                                                  accessibilityID: "sleep.startNight") {
                                sheet = .startNight
                            })
            if !model.isDemo, r.nights.isEmpty, recovery.syncState == .synced || recovery.syncState == .unavailable {
                // No sleep from Apple Health yet: the same card Steps shows, with its button.
                HealthConnectCard(what: "sleep") {
                    await recovery.connectHealth(context: context, isDemo: model.isDemo)
                }
                .transition(.opacity)
            } else {
                TrackerStats([
                    TrackerStatItem(value: time(r.lastNight?.bedtime), label: "Bedtime"),
                    TrackerStatItem(value: time(r.lastNight?.wakeTime), label: "Wake"),
                    TrackerStatItem(value: r.week.consistency?.shortTitle ?? "–", label: "Consistency"),
                ])
            }
        } extras: {
            // Sections 32 apart, insight cards 16 apart (HIERARCHY.md section 9).
            VStack(alignment: .leading, spacing: Space.xl) {
                trackedSection
                windDown
                VStack(alignment: .leading, spacing: Space.m) { insights(r) }
                SleepNeedSection(nights: r.nights, lastNight: r.lastNight, devices: recovery.devices, goalSeconds: goalSeconds)
                links(r)
            }
        }
        .sheet(item: $sheet, onDismiss: sheetDismissed) { item in
            switch item {
            case .log:
                SleepLogSheet(profile: model.profile, isDemo: model.isDemo)
                    .formSheetStyle()
            case .recovery:
                TrainingSheetHost { RecoveryView() }
                    .environment(recovery)
                    .formSheetStyle()
            case .startNight:
                NightSetupSheet(profile: model.profile)
                    .formSheetStyle()
            case .report(let id):
                NightReportView(nightID: id, history: snapshot.nights, isDemo: model.isDemo)
                    .formSheetStyle()
            }
        }
        // Shown only once the Start night sheet has gone, so the two never present at once.
        .fullScreenCover(isPresented: $showsNight, onDismiss: presentPendingReport) {
            NightModeView { endNight() }
        }
        .onChange(of: night.isActive, initial: true) { _, active in
            if !active { showsNight = false } else if sheet == nil { showsNight = true }
        }
        .task {
            NightStore.prune()
            // A night iOS cut short gets its report too.
            if let recovered = night.recoverUnfinished() {
                NightLog.save(recovered, context: context, isDemo: model.isDemo)
                pendingReport = recovered.id
            }
            refreshTrackedNights()
            presentPendingReport()
        }
        .onChange(of: selection?.settled) { presentPendingReport() }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") {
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
        let goal = goalSeconds
        PlatformSync.updateTrackers {
            $0.sleepMinutesLastNight = lastNight
            $0.sleepGoalMinutes = goal / 60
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
                            highlightIndex: bars.indices.last, goal: sleepRange.lower,
                            unit: period == .day ? "hours" : "hours a night", format: { Format.number($0, decimals: 1) })
                .accessibilityIdentifier("sleep.chart")
        }
        HeroChips([
            HeroChip(symbol: "flag.fill", value: SleepAnalysis.durationText(goalSeconds), label: "Goal"),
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
        let lines = SleepInsights.make(r.week, target: goalSeconds, upper: sleepRange.upper * 3600)
        if r.nights.isEmpty {
            VStack(spacing: Space.s) {
                Image("Scenes/empty-sleep")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .accessibilityHidden(true)
                Text("No nights yet. Start night at bedtime, log last night, or let Apple Health share your Watch or sleep app.")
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
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                PastelCard(Pastel.distinct(index)) {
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

    // MARK: Night tracking

    /// Ends the night from the night screen, saves it to the sleep log and queues its report.
    private func endNight() {
        Task {
            guard let finished = await night.end() else { return }
            NightLog.save(finished, context: context, isDemo: model.isDemo)
            PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
            pendingReport = finished.id
            refreshTrackedNights()
        }
    }

    private func sheetDismissed() {
        refreshTrackedNights()
        // Starting a night ends the wind-down countdown.
        windingDown = BedtimeActivityDriver.shared.isRunning
        if night.isActive { showsNight = true }
    }

    /// Opens a queued report once nothing else is showing and the Sleep page is the one on screen.
    private func presentPendingReport() {
        guard let id = pendingReport, sheet == nil, !night.isActive, selection.map({ $0.settled == .sleep }) ?? true else { return }
        pendingReport = nil
        sheet = .report(id)
    }

    private func refreshTrackedNights() {
        trackedNights = NightStore.all().filter { $0.end != nil }.prefix(7).map { n in
            TrackedNightRow(id: n.id, title: NightReportView.title(n),
                            asleep: Self.duration(NightEstimator.summary(n).asleepSeconds))
        }
    }

    @ViewBuilder
    private var trackedSection: some View {
        if !trackedNights.isEmpty {
            GroupedPanel("Tracked nights") {
                ForEach(trackedNights) { row in
                    Button {
                        Haptics.tap()
                        sheet = .report(row.id)
                    } label: {
                        SettingsRow(symbol: "moon.stars.fill", title: row.title) {
                            HStack(spacing: Space.xs) {
                                Text(row.asleep).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                                chevron
                            }
                        }
                    }
                    .accessibilityLabel("\(row.title), \(row.asleep) asleep, estimate")
                    .accessibilityIdentifier("sleep.night")
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityHidden(true)
    }

    private func links(_ r: RecoverySnapshot.Result) -> some View {
        GroupedPanel(nil) {
            Button {
                Haptics.tap()
                sheet = .log
            } label: {
                SettingsRow(symbol: "square.and.pencil", title: "Log a night by hand") { chevron }
            }
            .accessibilityIdentifier("sleep.log")
            Button {
                Haptics.tap()
                sheet = .recovery
            } label: {
                SettingsRow(symbol: "heart.fill", title: "Recovery and readiness") {
                    HStack(spacing: Space.xs) {
                        Text(r.assessment.level.title).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                        chevron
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

enum SleepSheet: Identifiable {
    case log, recovery, startNight, report(UUID)

    var id: String {
        switch self {
        case .log: "log"
        case .recovery: "recovery"
        case .startNight: "startNight"
        case .report(let id): "report.\(id.uuidString)"
        }
    }
}

/// One row of Tracked nights, worked out once per refresh rather than on every render.
struct TrackedNightRow: Identifiable, Equatable {
    let id: UUID
    let title: String
    let asleep: String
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
    var symbol: String {
        switch self {
        case .duration: "moon.zzz.fill"
        case .routine: "clock.fill"
        case .trend: "chart.line.uptrend.xyaxis"
        }
    }
}
