import SwiftUI
import SwiftData
import FormCore

/// The Exercise page at the Water page's anatomy: minutes per day, week or month as capsule bars,
/// the weekly goal, sessions and streak as chips. The white sheet holds today's minutes with
/// Log workout and one stats row. Below the fold: up to three insights, today's workouts (FORM's
/// and Apple Health's), and links to the live workout, program, library and history.
struct ExerciseTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WorkoutSessionRecord.startedAt, order: .reverse) private var sessions: [WorkoutSessionRecord]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]

    @State private var period: TrackerPeriod = .day
    @State private var health = ExerciseHealth()
    @State private var training = TrainingModel()
    @State private var healthEntries: [ExerciseEntry] = []
    @State private var activeKcal: Double?
    /// Watch or band readings for the Heart section.
    @State private var heart = (devices: DeviceCapabilities.phoneOnly, resting: [DatedValue](), vo2: [DatedValue](), recovery: [DatedValue]())
    @State private var canConnectHealth = false
    @State private var sheet: ExerciseSheet?
    @State private var showsTrends = false
    @State private var activeSession: WorkoutSessionRecord?

    private var calendar: Calendar { .current }
    private var goal: Double { ExerciseTracker.weeklyGoalMinutes }
    private var inProgress: WorkoutSessionRecord? { sessions.first { $0.status == .inProgress } }
    private var completed: [WorkoutSessionRecord] { sessions.filter { $0.status == .completed } }
    private var entries: [ExerciseEntry] { completed.map(\.exerciseEntry) + healthEntries }

    var body: some View {
        let now = Date.now
        let all = entries
        let today = all.filter { calendar.isDate($0.start, inSameDayAs: now) }.sorted { $0.start > $1.start }
        let week = ExerciseTracker.buckets(all, by: .weekOfYear, count: 1, now: now, calendar: calendar).first
        let streak = ExerciseTracker.streakDays(all, now: now, calendar: calendar)
        TrackerPage(tracker: .exercise, period: $period, onTrends: { showsTrends = true }) {
            hero(all, week: week, streak: streak, now: now)
        } sheet: {
            TrackerHeadline(value: Format.number(today.map(\.minutes).reduce(0, +)), unit: "min", label: "Exercise today",
                            action: headlineAction)
            TrackerStats([
                TrackerStatItem(value: activeKcal.map { Format.number($0) } ?? Format.missing, unit: "kcal", label: "Active energy"),
                TrackerStatItem(value: "\(today.count)", label: today.count == 1 ? "Session today" : "Sessions today"),
            ])
        } extras: {
            // Sections 32 apart, insight cards 16 apart (HIERARCHY.md section 9).
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.m) { insights(all, now: now) }
                HeartSection(age: model.profile?.ageYears, devices: heart.devices, restingHeartRate: heart.resting,
                             vo2Max: heart.vo2, recovery: heart.recovery)
                todayList(today)
                links
            }
        }
        .sheet(item: $sheet, onDismiss: { Task { await load() } }) { item in sheetContent(item) }
        .fullScreenCover(item: $activeSession) { session in
            ActiveWorkoutView(session: session, injuries: training.settings.injuries,
                              environment: training.settings.environment) { activeSession = nil }
        }
        .modifier(bridge)
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") {
            training.load(isDemo: model.isDemo)
            if model.isDemo { TrainingDemo.seedIfNeeded(in: context) }
            await load()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .exercise, period: TrendPeriod(rawValue: period.rawValue) ?? .week) }
        .accessibilityIdentifier("exercise.page")
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(_ all: [ExerciseEntry], week: ExerciseBucket?, streak: Int, now: Date) -> some View {
        let bars = ExerciseTracker.buckets(all, by: bucket.component, count: bucket.count, now: now, calendar: calendar)
        CapsuleBarChart(values: bars.map { $0.minutes }, labels: bars.map { label($0.start) },
                        highlightIndex: bars.indices.last, goal: period == .week ? goal : nil,
                        unit: "min", format: { Format.number($0) })
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("exercise.chart")
        HeroChips([
            HeroChip(symbol: "flag.fill", value: "\(Format.number(week?.minutes ?? 0)) of \(Format.number(goal))", label: "Weekly goal"),
            HeroChip(symbol: "figure.run", value: "\(week?.sessions ?? 0)", label: "Sessions"),
            HeroChip(symbol: "flame.fill", value: "\(streak) \(streak == 1 ? "day" : "days")", label: "Streak"),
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

    // MARK: Sheet

    /// Log workout, or Resume while a live workout is open, so it is never only below the fold.
    private var headlineAction: TrackerAction {
        if let running = inProgress {
            return TrackerAction(title: "Resume", systemImage: "play.fill", accessibilityID: "exercise.resume") {
                activeSession = running
            }
        }
        return TrackerAction(title: "Log workout", systemImage: "plus", accessibilityID: "exercise.log") {
            sheet = .log
        }
    }

    @ViewBuilder
    private func insights(_ all: [ExerciseEntry], now: Date) -> some View {
        let lines = ExerciseTracker.insights(all, now: now, calendar: calendar)
        if all.isEmpty {
            VStack(spacing: Space.s) {
                Image("Scenes/empty-exercise")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .accessibilityHidden(true)
                Text("No workouts yet. Log one, start a session, or let Apple Health share your Strava and Watch workouts.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("exercise.empty")
        } else {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                PastelCard(Pastel.distinct(index)) {
                    Label {
                        Text(line.text).textStyle(.headline)
                    } icon: {
                        Image(systemName: line.kind.symbol).accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("exercise.insight.\(line.id)")
            }
        }
    }

    @ViewBuilder
    private func todayList(_ today: [ExerciseEntry]) -> some View {
        if !today.isEmpty {
            GroupedPanel("Today") {
                ForEach(today) { entry in
                    WorkoutEntryRow(entry: entry)
                }
            }
            .accessibilityIdentifier("exercise.today")
        }
    }

    private var links: some View {
        GroupedPanel(nil) {
            Button {
                Haptics.tap()
                startLive()
            } label: {
                SettingsRow(symbol: inProgress == nil ? "play.fill" : "arrow.clockwise",
                            title: inProgress == nil ? "Start live workout" : "Resume workout") { Chevron() }
            }
            .accessibilityIdentifier("exercise.live")
            Button {
                Haptics.tap()
                sheet = .program(startsNext: false)
            } label: {
                SettingsRow(symbol: "calendar", title: "Program") { Chevron() }
            }
            .accessibilityIdentifier("exercise.program")
            Button {
                Haptics.tap()
                sheet = .library
            } label: {
                SettingsRow(symbol: "books.vertical", title: "Exercise library") { Chevron() }
            }
            .accessibilityIdentifier("exercise.library")
            Button {
                Haptics.tap()
                sheet = .history
            } label: {
                SettingsRow(symbol: "clock.arrow.circlepath", title: "History") { Chevron() }
            }
            .accessibilityIdentifier("exercise.history")
            if canConnectHealth {
                Button {
                    Haptics.tap()
                    Task { await health.requestAccess(); await load() }
                } label: {
                    SettingsRow(symbol: "heart.text.square", title: "Show Apple Health workouts") { Chevron() }
                }
                .accessibilityIdentifier("exercise.connectHealth")
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sheetContent(_ item: ExerciseSheet) -> some View {
        switch item {
        case .log:
            ExerciseLogSheet(weightKg: weights.last { $0.supersededBy == nil }?.kg ?? model.profile?.weightKg,
                             isDemo: model.isDemo, health: health) {
                Haptics.success()
                PlatformSync.writeSnapshot(context: context, model: model, settings: ReminderSettingsStore.live.load())
            }
            .formSheetStyle()
        case .program(let startsNext):
            TrainingHomeView(startsNext: startsNext)
                .formSheetStyle()
        case .library:
            TrainingSheetHost { ExerciseLibraryView() }
                .formSheetStyle()
        case .history:
            TrainingSheetHost { WorkoutHistoryView() }
                .formSheetStyle()
        }
    }

    // MARK: Live workout

    /// Resume what's open, otherwise open the program on the next session.
    private func startLive() {
        if let running = inProgress { activeSession = running } else { sheet = .program(startsNext: true) }
    }

    /// Widgets, Siri and the weekly review read the next session and the week's counts from here.
    private var bridge: TrainingPlatformBridge {
        let weekStart = TrainingModel.monday(of: .now, calendar: calendar)
        let done = completed.filter { $0.startedAt >= weekStart }
        let ids = Set(done.compactMap(\.plannedSessionID))
        let week = training.week(profile: model.profile, completedIDs: ids).week
        let today = TrainingWeekday(date: .now, calendar: calendar)
        let next = week.sessions.first { $0.weekday >= today && $0.isTrainingDay && !ids.contains($0.id) }
        return TrainingPlatformBridge(next: next, planned: week.sessions.filter(\.isTrainingDay).count,
                                      completed: done.count) { _ in startLive() }
    }

    // MARK: Data

    private func load() async {
        defer { reportToWidgets() }
        let now = Date.now
        guard !model.isDemo else {
            healthEntries = []
            activeKcal = StepsHistory.value(HistoryDemo.activity(from: now, through: now, calendar: calendar).activeKcal,
                                            on: now, calendar: calendar)
            let day = { (d: Int, v: Double) in DatedValue(date: calendar.date(byAdding: .day, value: -d, to: now) ?? now, value: v) }
            heart = (DeviceCapabilities(wearableHeartRate: true, sleepStages: true, heartRateVariability: true),
                     RecoveryDemo.restingHeartRate(now: now),
                     [day(80, 38.9), day(66, 39.4), day(50, 39.8), day(36, 40.6), day(20, 41.2), day(4, 41.5)],
                     [day(30, 22), day(24, 25), day(18, 24), day(12, 27), day(7, 23), day(2, 26)])
            return
        }
        let since = calendar.date(byAdding: .month, value: -6, to: calendar.startOfDay(for: now)) ?? now
        healthEntries = await health.workouts(since: since)
        let activity = await model.health.activity(from: calendar.startOfDay(for: now), through: now)
        activeKcal = StepsHistory.value(activity.activeKcal, on: now, calendar: calendar)
        canConnectHealth = await health.shouldRequestAccess()
        let sleepHealth = SleepService()
        heart = (RecoveryModel.savedDevices, await sleepHealth.restingHeartRate(),
                 await sleepHealth.vo2Max(), await sleepHealth.heartRateRecovery())
    }

    /// Today's minutes and the week for the Exercise widgets.
    private func reportToWidgets() {
        let now = Date.now
        let minutes = entries.map { DatedValue(date: $0.start, value: $0.minutes) }
        let today = minutes.filter { calendar.isDate($0.date, inSameDayAs: now) }.map(\.value).reduce(0, +)
        let cal = calendar
        PlatformSync.updateTrackers {
            $0.exerciseMinutes = today
            // The plan is weekly (150 min); widgets show a daily ring.
            $0.exerciseGoalMinutes = (goal / 7).rounded()
            $0.week = SnapshotTrackers.week(endingAt: now, calendar: cal, exerciseMinutes: minutes,
                                            sleepMinutes: $0.series(\.sleepMinutes))
        }
    }
}

enum ExerciseSheet: Identifiable, Hashable {
    case log, library, history
    case program(startsNext: Bool)

    var id: String {
        switch self {
        case .log: "log"
        case .library: "library"
        case .history: "history"
        case .program(let next): "program.\(next)"
        }
    }
}

private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityHidden(true)
    }
}

/// One workout today: symbol, name, minutes, energy and where it came from.
private struct WorkoutEntryRow: View {
    let entry: ExerciseEntry

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: entry.activity.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.panelAccent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).textStyle(.headline).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: Space.s)
            Numeral(value: Format.number(entry.minutes), unit: "min", style: .numeralMedium)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts = [entry.start.formatted(date: .omitted, time: .shortened), entry.sourceName ?? "FORM"]
        if let kcal = entry.energyKcal {
            parts.append(entry.energyIsEstimate ? "about \(Format.number(kcal)) kcal, estimate" : "\(Format.number(kcal)) kcal")
        }
        return parts.joined(separator: ", ")
    }
}

extension ExerciseInsight.Kind {
    var symbol: String {
        switch self {
        case .rest: "figure.walk"
        case .goal: "flag.fill"
        case .trend: "chart.line.uptrend.xyaxis"
        case .favourite: "heart.fill"
        }
    }
}
