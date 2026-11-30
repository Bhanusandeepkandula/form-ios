import SwiftUI
import SwiftData
import FormCore

/// The program, opened from the Exercise page: this week's sessions done, today's session as the
/// hero, up to three insights and the week as seven capsules. Session previews are sheets; the
/// live workout is full screen. `startsNext` opens the next session straight away.
struct TrainingHomeView: View {
    var startsNext = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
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
            ScreenScroll(funFact: .exercise) {
                summary(week)
            } content: {
                VStack(alignment: .leading, spacing: Space.xl) {
                    if !cards.isEmpty {
                        VStack(alignment: .leading, spacing: Space.m) {
                            ForEach(cards.prefix(3)) { insight in
                                InsightPastel(insight: insight, actionTitle: actionTitle(insight.action)) {
                                    if let action = insight.action { perform(action, week: week) }
                                }
                            }
                        }
                    }
                    weekPanel(result)
                    Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
                        .accessibilityIdentifier("training.urgentCare")
                }
            }
            .navigationTitle("Program")
            .canvasNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: { Image(systemName: "xmark") }
                        .canvasBarButton()
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("sheet.close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.tap()
                        sheet = .settings
                    } label: { Image(systemName: "slider.horizontal.3") }
                        .canvasBarButton()
                        .accessibilityLabel("Training preferences")
                        .accessibilityIdentifier("training.settings")
                }
            }
            .sheet(item: $sheet, onDismiss: { startPending() }) { item in
                sheetContent(item, readiness: readiness)
            }
            .alert(missTitle, isPresented: missBinding, presenting: pendingMiss) { session in
                if let target = WeekRebalancer.rescheduleTarget(for: session.id, in: week, after: today, completedIDs: completedIDs) {
                    Button("Move to \(target.title)") {
                        Haptics.tap()
                        miss(session, .reschedule)
                    }
                }
                Button("Drop it", role: .destructive) {
                    Haptics.warning()
                    miss(session, .drop)
                }
                Button("Not now", role: .cancel) { Haptics.tap() }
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
        .task {
            training.load(isDemo: model.isDemo)
            if model.isDemo { TrainingDemo.seedIfNeeded(in: context) }
            await recovery.refresh(context: context, isDemo: model.isDemo)
            if startsNext { openNext() }
        }
    }

    // MARK: Summary

    private func summary(_ week: WeekPlan) -> some View {
        let planned = week.sessions.filter(\.isTrainingDay).count
        return VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            Numeral(value: "\(completedThisWeek.count)", unit: "of \(planned) sessions", style: .numeralHero)
                .animation(Motion.number, value: completedThisWeek.count)
                .accessibilityLabel("Week \(week.weekIndex + 1), \(completedThisWeek.count) of \(planned) sessions done")
                .accessibilityIdentifier("training.doneCount")
            hero(week)
            // Clinician limits stay visible on the canvas.
            if let note = [TrainingNote.notCleared, .restricted].first(where: { week.notes.contains($0) }) {
                Notice(text: note.message)
                    .accessibilityIdentifier("training.clearance")
            }
        }
    }

    /// Resume, today's session, the next one this week, or a rest day.
    @ViewBuilder
    private func hero(_ week: WeekPlan) -> some View {
        if let running = inProgress {
            Button {
                Haptics.press()
                activeSession = running
            } label: {
                HeroCard(symbol: running.focus.symbol, title: running.title,
                         subtitle: "\(running.sets.filter { $0.status == .done }.count) of \(running.sets.count) sets") {
                    HeroActionLabel(title: "Resume", symbol: "play.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.resume")
        } else if let next = nextSession, next.weekday == today {
            Button {
                Haptics.tap()
                sheet = .preview(next)
            } label: {
                HeroCard(symbol: next.focus.symbol, title: next.title, subtitle: heroDetail(next)) {
                    HeroActionLabel(title: "Start", symbol: "play.fill")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.next")
        } else if let next = nextSession {
            // Rest day, or today's session is done: the hero says so and points at the next one.
            let doneToday = week.session(on: today).map { completedIDs.contains($0.id) } ?? false
            Button {
                Haptics.tap()
                sheet = .preview(next)
            } label: {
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

    /// The week as seven capsules. Plan changes fold into one line with an info button.
    private func weekPanel(_ result: RebalanceResult) -> some View {
        let week = result.week
        let notes = week.notes.filter { [TrainingNote.fewerDaysAvailable, .injuryAdjusted].contains($0) }
        let changes = result.adjustments.map(\.summary) + notes.map(\.message)
        return VStack(alignment: .leading, spacing: Space.s) {
            GroupedPanel("Week \(week.weekIndex + 1)") {
                WeekStrip(sessions: week.sessions, today: today, completedIDs: completedIDs,
                          canMarkMissed: { canMarkMissed($0) },
                          canUndo: { training.missedEvent(for: $0.id, weekIndex: week.weekIndex) != nil },
                          open: { sheet = .preview($0) },
                          markMissed: { pendingMiss = $0 },
                          undo: { s in withAnimation(Motion.step) { training.undoMissed(sessionID: s.id, weekIndex: week.weekIndex) } })
                    .padding(.vertical, Space.s)
            }
            if !changes.isEmpty {
                Notice(text: changes.joined(separator: " "))
                    .accessibilityIdentifier("training.changes")
            }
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
            .formSheetStyle()
        case .library(let query):
            TrainingSheetHost { ExerciseLibraryView(initialQuery: query) }
                .formSheetStyle()
        case .history:
            TrainingSheetHost { WorkoutHistoryView() }
                .formSheetStyle()
        case .settings:
            // Grey sheet so the Form's white rows read as rows.
            TrainingSettingsSheet(training: training)
                .formSheet()
        case .exercise(let id):
            TrainingSheetHost {
                if let exercise = ExerciseLibrary.exercise(id) { ExerciseDetailView(exercise: exercise) }
            }
            .formSheetStyle()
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


/// A training insight as a pastel card: headline, the number behind it, and one optional action.
private struct InsightPastel: View {
    let insight: TrainingInsight
    let actionTitle: String?
    let perform: @MainActor () -> Void

    var body: some View {
        PastelCard(pastel) {
            Label {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(insight.headline).textStyle(.headline)
                    if !insight.evidence.isEmpty {
                        Text(insight.evidence).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                    if let actionTitle {
                        Button(actionTitle) {
                            Haptics.tap()
                            perform()
                        }
                            .textStyle(.headline)
                            .frame(minHeight: Size.minTouch)
                            .accessibilityIdentifier("training.insight.\(insight.rule.rawValue).action")
                    }
                }
            } icon: {
                Image(systemName: insight.symbol).accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("training.insight.\(insight.rule.rawValue)")
    }

    private var pastel: Pastel {
        switch insight.kind {
        case .good: .pistachio
        case .watch: .peach
        case .info: .sky
        }
    }
}
