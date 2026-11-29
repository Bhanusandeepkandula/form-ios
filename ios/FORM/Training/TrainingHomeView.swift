import SwiftUI
import SwiftData
import Charts
import FormCore

/// The Training tab: today's session as the hero, readiness, quick actions, data-driven
/// insights, the week as seven capsules and a sessions chart. Secondary screens are sheets;
/// the live workout is full screen.
struct TrainingHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSessionRecord.startedAt, order: .reverse) private var sessions: [WorkoutSessionRecord]
    @Query(sort: \SleepEntry.night) private var sleep: [SleepEntry]
    @Query(sort: \RecoveryCheckIn.date) private var checkIns: [RecoveryCheckIn]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @AppStorage("recovery.preferredSleepSource") private var preferredSource = ""

    @State private var training = TrainingModel()
    @State private var recovery = RecoveryModel()
    @State private var sheet: TrainingSheet?
    @State private var activeSession: WorkoutSessionRecord?
    @State private var pendingMiss: PlannedSession?
    /// Chosen in the preview sheet; started once the sheet has gone so the cover can present.
    @State private var pendingStart: PendingStart?

    private struct PendingStart {
        let session: PlannedSession
        let kind: SessionProposalKind
    }

    private var calendar: Calendar { .current }
    private var today: TrainingWeekday { TrainingWeekday(date: .now, calendar: calendar) }
    private var weekStart: Date { TrainingModel.monday(of: .now, calendar: calendar) }

    private var completed: [WorkoutSessionRecord] { sessions.filter { $0.status == .completed } }
    private var completedThisWeek: [WorkoutSessionRecord] { completed.filter { $0.startedAt >= weekStart } }
    private var completedIDs: Set<String> { Set(completedThisWeek.compactMap(\.plannedSessionID)) }
    private var inProgress: WorkoutSessionRecord? { sessions.first { $0.status == .inProgress } }
    private var bodyWeight: Double? { weights.last { $0.supersededBy == nil }?.kg }

    private var plan: RebalanceResult {
        training.week(profile: model.profile, completedIDs: completedIDs, bodyWeightKg: bodyWeight)
    }

    private var snapshot: RecoverySnapshot.Result {
        RecoverySnapshot.make(sleep: sleep, checkIns: checkIns, sessions: sessions,
                              restingHeartRate: recovery.restingHeartRate, hrv: recovery.hrv,
                              preferredSourceID: preferredSource.isEmpty ? nil : preferredSource)
    }

    var body: some View {
        let result = plan
        let week = result.week
        let readiness = snapshot.assessment
        let workouts = completed.map(\.completedWorkout)
        let cards = makeInsights(week: week, readiness: readiness, workouts: workouts)
        NavigationStack {
            ScreenScroll {
                summary(week, readiness: readiness)
            } content: {
                if !cards.isEmpty {
                    VStack(spacing: Space.s) {
                        ForEach(cards.prefix(3)) { insight in
                            card(insight, week: week)
                        }
                    }
                    .accessibilityIdentifier("training.insights")
                }
                weekPanel(result)
                chartPanel(workouts, planned: week.sessions.filter(\.isTrainingDay).count)
                Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
            }
            .navigationTitle("Training")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle("Week \(week.weekIndex + 1), \(week.phase.title.lowercased())")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .settings } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Training preferences")
                        .accessibilityIdentifier("training.settings")
                }
            }
            .sheet(item: $sheet, onDismiss: { startPending() }) { item in
                sheetContent(item, readiness: readiness)
            }
            .confirmationDialog(missTitle, isPresented: missBinding, titleVisibility: .visible, presenting: pendingMiss) { session in
                if let target = WeekRebalancer.rescheduleTarget(for: session.id, in: week, after: today, completedIDs: completedIDs) {
                    Button("Move to \(target.title)") { miss(session, .reschedule) }
                }
                Button("Drop it") { miss(session, .drop) }
            } message: { _ in
                Text("Missed sessions are never doubled up.")
            }
            .fullScreenCover(item: $activeSession) { session in
                ActiveWorkoutView(session: session, injuries: training.settings.injuries,
                                  environment: training.settings.environment) {
                    activeSession = nil
                }
            }
        }
        .environment(recovery)
        .modifier(TrainingPlatformBridge(next: nextSession, planned: week.sessions.filter(\.isTrainingDay).count,
                                         completed: completedThisWeek.count) { _ in openNext() })
        .task {
            training.load(isDemo: model.isDemo)
            if model.isDemo { TrainingDemo.seedIfNeeded(in: context) }
            await recovery.refresh(context: context, isDemo: model.isDemo)
        }
    }

    // MARK: Summary

    private func summary(_ week: WeekPlan, readiness: ReadinessAssessment) -> some View {
        let planned = week.sessions.filter(\.isTrainingDay).count
        let activeDone = completedThisWeek.map(\.activeMinutes).reduce(0, +)
        return VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            hero(week)
            HStack(alignment: .center, spacing: Space.l) {
                Button { sheet = .recovery } label: {
                    ReadinessRing(level: readiness.level, size: 92)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens recovery")
                .accessibilityIdentifier("training.recovery")
                VStack(alignment: .leading, spacing: Space.xs) {
                    Numeral(value: "\(completedThisWeek.count)", unit: "of \(planned) sessions", style: .numeralLarge)
                        .animation(Motion.number, value: completedThisWeek.count)
                        .accessibilityIdentifier("training.doneCount")
                    Numeral(value: "\(activeDone)", unit: "of \(week.plannedActiveMinutes) min", style: .numeralMedium)
                        .animation(Motion.number, value: activeDone)
                }
                Spacer(minLength: 0)
            }
            if week.notes.contains(.notCleared) {
                Notice(text: TrainingNote.notCleared.message)
            } else if week.notes.contains(.restricted) {
                Notice(text: TrainingNote.restricted.message)
            }
            QuickActionRow(actions: [
                QuickAction("Start", symbol: "play.fill") { openNext() },
                QuickAction("Library", symbol: "books.vertical.fill") { sheet = .library("") },
                QuickAction("History", symbol: "clock.arrow.circlepath") { sheet = .history },
                QuickAction("Recovery", symbol: "heart.fill") { sheet = .recovery },
            ])
        }
    }

    /// Resume, today's session, the next one this week, or a rest day.
    @ViewBuilder
    private func hero(_ week: WeekPlan) -> some View {
        if let running = inProgress {
            Button { activeSession = running } label: {
                HeroCard(symbol: running.focus.symbol, title: running.title,
                         subtitle: "\(running.sets.filter { $0.status == .done }.count) of \(running.sets.count) sets") {
                    HeroActionLabel(title: "Resume", symbol: "play.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.resume")
        } else if let next = nextSession, next.weekday == today {
            Button { sheet = .preview(next) } label: {
                HeroCard(symbol: next.focus.symbol, title: next.title, subtitle: heroDetail(next)) {
                    HeroActionLabel(title: "Start", symbol: "play.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.next")
        } else if let next = nextSession {
            // Rest day, or today's session is done: the hero says so and points at the next one.
            let doneToday = week.session(on: today).map { completedIDs.contains($0.id) } ?? false
            Button { sheet = .preview(next) } label: {
                HeroCard(symbol: doneToday ? "checkmark.circle.fill" : "moon.zzz.fill",
                         title: doneToday ? "Done for today" : "Rest day",
                         subtitle: "Next \(next.weekday.title), \(next.title.lowercased())") {
                    HeroActionLabel(title: "View", symbol: "eye.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.next")
        } else {
            HeroCard(symbol: "checkmark.seal.fill", title: "Week done", subtitle: "New plan Monday")
                .accessibilityIdentifier("training.weekDone")
        }
    }

    private func heroDetail(_ s: PlannedSession) -> String {
        var parts: [String] = []
        let exercises = s.exercises.filter { $0.exercise?.kind == .strength }.count
        if s.focus.isStrength, exercises > 0 { parts.append("\(exercises) exercises") }
        if s.minutes > 0 { parts.append("\(s.minutes) min") }
        return parts.joined(separator: ", ")
    }

    // MARK: Insights

    private func makeInsights(week: WeekPlan, readiness: ReadinessAssessment, workouts: [CompletedWorkout]) -> [TrainingInsight] {
        let history = WorkoutHistory(sessions)
        let ids = Set(history.sessions.flatMap { $0.sets.map(\.exerciseID) })
        var performances: [String: [ExercisePerformance]] = [:]
        for id in ids where ExerciseLibrary.exercise(id)?.isLoadTracked == true {
            performances[id] = history.performances(id)
        }
        let input = TrainingInsightInput(workouts: workouts, week: week, today: today, completedPlannedIDs: completedIDs,
                                         readiness: readiness, performances: performances,
                                         clearance: model.profile?.clearance ?? .notYet, now: .now)
        return TrainingInsights.make(input, calendar: calendar)
    }

    private func card(_ insight: TrainingInsight, week: WeekPlan) -> some View {
        let kind: InsightCard.Kind = switch insight.kind {
        case .good: .good
        case .watch: .watch
        case .info: .info
        }
        var handler: (@MainActor () -> Void)?
        if let action = insight.action {
            handler = { perform(action, week: week) }
        }
        return InsightCard(kind: kind, symbol: insight.symbol, headline: insight.headline, evidence: insight.evidence,
                           series: insight.series, actionTitle: actionTitle(insight.action), action: handler)
            .accessibilityIdentifier("training.insight.\(insight.rule.rawValue)")
    }

    private func actionTitle(_ action: TrainingInsight.Action?) -> String? {
        switch action {
        case .lighterSession: "See session"
        case .reviewMissed: "Review"
        case .openHistory: "History"
        case .openExercise: "Details"
        case .openLibrary: "Exercises"
        case nil: nil
        }
    }

    private func perform(_ action: TrainingInsight.Action, week: WeekPlan) {
        switch action {
        case .lighterSession:
            if let s = week.session(on: today) { sheet = .preview(s) }
        case .reviewMissed(let id):
            pendingMiss = week.session(id: id)
        case .openHistory:
            sheet = .history
        case .openExercise(let id):
            sheet = .exercise(id)
        case .openLibrary(let muscle):
            sheet = .library(muscle.title)
        }
    }

    // MARK: Week

    private func weekPanel(_ result: RebalanceResult) -> some View {
        let week = result.week
        return Panel(title: "This week") {
            WeekStrip(sessions: week.sessions, today: today, completedIDs: completedIDs,
                      canMarkMissed: { canMarkMissed($0) },
                      canUndo: { training.missedEvent(for: $0.id, weekIndex: week.weekIndex) != nil },
                      open: { sheet = .preview($0) },
                      markMissed: { pendingMiss = $0 },
                      undo: { s in withAnimation(Motion.step) { training.undoMissed(sessionID: s.id, weekIndex: week.weekIndex) } })
            ForEach(Array(result.adjustments.enumerated()), id: \.offset) { _, adjustment in
                Notice(text: adjustment.summary)
            }
            let notes = week.notes.filter { [TrainingNote.fewerDaysAvailable, .injuryAdjusted].contains($0) }
            ForEach(notes, id: \.self) { note in
                Text(note.message).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    // MARK: Chart

    private func chartPanel(_ workouts: [CompletedWorkout], planned: Int) -> some View {
        let weeks = TrainingInsights.weeklyTotals(workouts, weeks: 6, asOf: .now, calendar: calendar)
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: "Sessions", action: "History") { sheet = .history }
            Group {
                if workouts.isEmpty {
                    ContentStateView<Never, EmptyView>(state: .empty, emptyTitle: "No workouts yet",
                                                       emptyMessage: "Finish a session to start the chart") { _ in EmptyView() }
                } else {
                    WeeklySessionsChart(weeks: weeks, planned: planned)
                }
            }
            .tone(.panel)
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        }
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetContent(_ item: TrainingSheet, readiness: ReadinessAssessment) -> some View {
        switch item {
        case .preview(let session):
            TrainingSheetHost {
                SessionPreviewView(session: session,
                                   proposal: session.weekday == today ? SessionAdjuster.propose(for: session, readiness: readiness) : nil,
                                   readiness: readiness.level, clearance: model.profile?.clearance ?? .notYet,
                                   isCompleted: completedIDs.contains(session.id),
                                   canStart: inProgress == nil && session.status != .missed) { chosen, kind in
                    pendingStart = PendingStart(session: chosen, kind: kind)
                    sheet = nil
                }
            }
            .formSheet()
        case .library(let query):
            TrainingSheetHost { ExerciseLibraryView(initialQuery: query) }
                .formSheet()
        case .history:
            TrainingSheetHost { WorkoutHistoryView() }
                .formSheet()
        case .recovery:
            TrainingSheetHost { RecoveryView() }
                .environment(recovery)
                .formSheet(detents: [.large])
        case .settings:
            TrainingSettingsSheet(training: training)
                .formSheet()
        case .exercise(let id):
            TrainingSheetHost {
                if let exercise = ExerciseLibrary.exercise(id) { ExerciseDetailView(exercise: exercise) }
            }
            .formSheet()
        }
    }

    private func startPending() {
        guard let pending = pendingStart else { return }
        pendingStart = nil
        start(pending.session, kind: pending.kind, readiness: snapshot.assessment.level)
    }

    // MARK: Next session

    private var nextSession: PlannedSession? {
        plan.week.sessions.first { s in
            s.weekday >= today && s.isTrainingDay && !completedIDs.contains(s.id)
        }
    }

    /// Quick action, Siri, a widget or a notification: resume, or show the next session.
    private func openNext() {
        if let running = inProgress {
            activeSession = running
        } else if let next = nextSession {
            sheet = .preview(next)
        }
    }

    private func canMarkMissed(_ s: PlannedSession) -> Bool {
        s.weekday <= today && s.isTrainingDay && s.status != .missed && !completedIDs.contains(s.id)
    }

    private var missTitle: String {
        guard let s = pendingMiss else { return "Missed session" }
        return "Missed \(s.title.lowercased())?"
    }

    private var missBinding: Binding<Bool> {
        Binding(get: { pendingMiss != nil }, set: { if !$0 { pendingMiss = nil } })
    }

    private func miss(_ session: PlannedSession, _ resolution: MissedResolution) {
        withAnimation(Motion.step) {
            training.markMissed(session, resolution: resolution, today: today)
        }
        pendingMiss = nil
    }

    // MARK: Start

    /// Creates the session with prescribed values fixed up front. Loads come from the
    /// progression rules; a lighter day never raises them.
    private func start(_ session: PlannedSession, kind: SessionProposalKind, readiness: ReadinessLevel) {
        let history = WorkoutHistory(sessions)
        let clearance = model.profile?.clearance ?? .notYet
        let record = WorkoutSessionRecord(plannedSessionID: session.id, title: session.title, focus: session.focus,
                                          proposal: kind, isDemo: model.isDemo)
        context.insert(record)
        for planned in session.exercises.sorted(by: { $0.order < $1.order }) {
            var sets = planned.sets
            var load = planned.targetLoadKg
            if let exercise = planned.exercise, exercise.kind == .strength {
                let performances = history.performances(exercise.id)
                // Lighter day: deload. Keeping the plan on a low day: hold, never raise.
                let effective: ReadinessLevel = kind == .asPlanned ? (readiness == .low ? .normal : readiness) : .low
                let decision = TrainingProgression.decide(exercise: exercise, history: performances,
                                                          readiness: effective, clearance: clearance)
                let mayIncrease = session.progressionAllowed && kind == .asPlanned && readiness != .low
                if decision.allowsIncrease && !mayIncrease {
                    load = performances.last?.workingLoadKg ?? load
                } else {
                    load = decision.suggestedLoadKg ?? load
                }
                if let fewer = decision.suggestedSets { sets = min(sets, fewer) }
            }
            for index in 0..<max(1, sets) {
                let set = WorkoutSetRecord(exerciseID: planned.exerciseID, exerciseOrder: planned.order, setIndex: index,
                                           prescribedRepsLow: planned.repsLow, prescribedRepsHigh: planned.repsHigh,
                                           prescribedLoadKg: planned.exercise?.isLoadTracked == true ? load : nil,
                                           prescribedDurationSeconds: planned.durationSeconds, restSeconds: planned.restSeconds,
                                           isDemo: model.isDemo)
                context.insert(set)
                set.session = record
            }
        }
        try? context.save()
        activeSession = record
    }
}

// MARK: - Rows

struct LinkRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                if let detail { Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2) }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.minTouch)
        .contentShape(Rectangle())
    }
}

