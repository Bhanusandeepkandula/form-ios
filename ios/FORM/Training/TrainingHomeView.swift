import SwiftUI
import SwiftData
import FormCore

/// The Training tab: this week's plan, readiness, the next session and a way into history.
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
    @State private var path: [TrainingRoute] = []
    @State private var activeSession: WorkoutSessionRecord?
    @State private var showSettings = false
    @State private var pendingMiss: PlannedSession?

    private var calendar: Calendar { .current }
    private var today: TrainingWeekday { TrainingWeekday(date: .now, calendar: calendar) }
    private var weekStart: Date { TrainingModel.monday(of: .now, calendar: calendar) }

    private var completedThisWeek: [WorkoutSessionRecord] {
        sessions.filter { $0.status == .completed && $0.startedAt >= weekStart }
    }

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
        let week = plan
        let readiness = snapshot
        NavigationStack(path: $path) {
            ScreenScroll {
                summary(week.week, readiness: readiness.assessment)
            } content: {
                nextPanel(week.week, readiness: readiness.assessment)
                weekPanel(week)
                recoveryPanel(readiness)
                morePanel
                Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
            }
            .navigationTitle("Training")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle("Week \(week.week.weekIndex + 1), \(week.week.phase.title.lowercased())")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Training preferences")
                        .accessibilityIdentifier("training.settings")
                }
            }
            .navigationDestination(for: TrainingRoute.self) { route in
                destination(route, readiness: readiness.assessment)
            }
            .sheet(isPresented: $showSettings) {
                TrainingSettingsSheet(training: training)
            }
            .confirmationDialog(missTitle, isPresented: missBinding, titleVisibility: .visible, presenting: pendingMiss) { session in
                if let target = WeekRebalancer.rescheduleTarget(for: session.id, in: week.week, after: today, completedIDs: completedIDs) {
                    Button("Move it to \(target.title)") { miss(session, .reschedule) }
                }
                Button("Drop it, no catch-up") { miss(session, .drop) }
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
        .modifier(TrainingPlatformBridge(next: nextSession, planned: week.week.sessions.filter(\.isTrainingDay).count,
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
            Numeral(value: "\(completedThisWeek.count)", unit: "of \(planned) sessions done", style: .numeralHero)
                .animation(Motion.number, value: completedThisWeek.count)
                .accessibilityIdentifier("training.doneCount")
            HStack(alignment: .top) {
                BigStat(label: "Active minutes", value: Double(activeDone), unit: "min", provenance: .measured)
                BigStat(label: "Planned this week", value: Double(week.plannedActiveMinutes), unit: "min", provenance: .planned)
            }
            Text(readiness.level.sentence).textStyle(.headline)
            if week.notes.contains(.notCleared) {
                Notice(text: TrainingNote.notCleared.message)
            } else if week.notes.contains(.restricted) {
                Notice(text: TrainingNote.restricted.message)
            }
        }
    }

    // MARK: Next session

    private var nextSession: PlannedSession? {
        plan.week.sessions.first { s in
            s.weekday >= today && s.isTrainingDay && !completedIDs.contains(s.id)
        }
    }

    @ViewBuilder
    private func nextPanel(_ week: WeekPlan, readiness: ReadinessAssessment) -> some View {
        if let running = inProgress {
            Panel(title: "Workout in progress", subtitle: running.title) {
                Text("\(running.sets.filter { $0.status == .done }.count) of \(running.sets.count) sets done")
                    .textStyle(.body).foregroundStyle(.secondary)
                PrimaryButton(title: "Resume workout") { activeSession = running }
                    .accessibilityIdentifier("training.resume")
            }
        } else if let next = nextSession {
            Panel(title: next.weekday == today ? "Today" : next.weekday.title, subtitle: next.title) {
                NextSessionSummary(session: next)
                if next.weekday == today {
                    let proposal = SessionAdjuster.propose(for: next, readiness: readiness)
                    if proposal.kind != .asPlanned {
                        Notice(text: proposal.kind.title + ". " + readiness.foodNote)
                    }
                }
                PrimaryButton(title: "See session") { path.append(.preview(next)) }
                    .accessibilityIdentifier("training.next")
            }
        } else {
            Panel(title: "Next session") {
                ContentStateView<Never, EmptyView>(state: .empty, emptyTitle: "Nothing left this week",
                                                   emptyMessage: "Rest up. Next week's plan starts Monday.") { _ in EmptyView() }
            }
        }
    }

    // MARK: Week

    private func weekPanel(_ result: RebalanceResult) -> some View {
        let week = result.week
        return Panel(title: "This week", subtitle: "\(week.strengthSessionCount) strength, \(week.plannedActiveMinutes) active minutes planned") {
            VStack(spacing: 0) {
                ForEach(Array(week.sessions.enumerated()), id: \.element.id) { i, session in
                    if i > 0 { RowDivider() }
                    WeekDayRow(session: session, isToday: session.weekday == today,
                               isDone: completedIDs.contains(session.id),
                               canMarkMissed: canMarkMissed(session),
                               canUndo: training.missedEvent(for: session.id, weekIndex: week.weekIndex) != nil,
                               open: { path.append(.preview(session)) },
                               markMissed: { pendingMiss = session },
                               undo: { withAnimation(Motion.step) { training.undoMissed(sessionID: session.id, weekIndex: week.weekIndex) } })
                }
            }
            ForEach(Array(result.adjustments.enumerated()), id: \.offset) { _, adjustment in
                Notice(text: adjustment.summary)
            }
            ForEach(week.notes.filter { $0 != .notCleared && $0 != .restricted }, id: \.self) { note in
                Text(note.message).textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// From Siri, a widget or a notification: resume, or show the next session.
    private func openNext() {
        if let running = inProgress {
            activeSession = running
        } else if let next = nextSession {
            path = [.preview(next)]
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

    // MARK: Recovery

    private func recoveryPanel(_ r: RecoverySnapshot.Result) -> some View {
        Panel(title: "Recovery", subtitle: r.lastNight.map { "Slept \(SleepAnalysis.durationText($0.asleepSeconds)), from \($0.source.name)" }) {
            ForEach(Array(r.assessment.reasons.prefix(3).enumerated()), id: \.offset) { _, reason in
                ReasonRow(reason: reason)
            }
            NavigationLink(value: TrainingRoute.recovery) {
                LinkRow(title: "Sleep and recovery")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("training.recovery")
        }
    }

    // MARK: More

    private var morePanel: some View {
        Panel(title: "History and exercises") {
            if let last = sessions.first(where: { $0.status == .completed }) {
                Text("Last workout \(last.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))), \(last.title.lowercased())")
                    .textStyle(.callout).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                NavigationLink(value: TrainingRoute.history) { LinkRow(title: "Workout history") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("training.history")
                RowDivider()
                NavigationLink(value: TrainingRoute.library) { LinkRow(title: "Exercise library") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("training.library")
            }
        }
    }

    // MARK: Navigation

    @ViewBuilder
    private func destination(_ route: TrainingRoute, readiness: ReadinessAssessment) -> some View {
        switch route {
        case .preview(let session):
            SessionPreviewView(session: session,
                               proposal: session.weekday == today ? SessionAdjuster.propose(for: session, readiness: readiness) : nil,
                               readiness: readiness.level, clearance: model.profile?.clearance ?? .notYet,
                               isCompleted: completedIDs.contains(session.id),
                               canStart: inProgress == nil && session.status != .missed) { chosen, kind in
                start(chosen, kind: kind, readiness: readiness.level)
            }
        case .history:
            WorkoutHistoryView()
        case .library:
            ExerciseLibraryView()
        case .recovery:
            RecoveryView()
        case .exercise(let id):
            if let exercise = ExerciseLibrary.exercise(id) {
                ExerciseDetailView(exercise: exercise)
            }
        case .summary(let id):
            if let record = sessions.first(where: { $0.id == id }) {
                WorkoutSummaryView(session: record)
            }
        }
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
        path.removeAll()
        activeSession = record
    }
}

// MARK: - Rows

private struct NextSessionSummary: View {
    @Environment(\.surfaceTone) private var tone
    let session: PlannedSession

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            Numeral(value: "\(session.minutes)", unit: "min", style: .numeralMedium)
            if session.focus.isStrength {
                Numeral(value: "\(session.exercises.filter { $0.exercise?.kind == .strength }.count)", unit: "exercises", style: .numeralMedium)
            }
        }
        Text(session.exercises.compactMap { $0.exercise?.name }.prefix(4).joined(separator: ", "))
            .textStyle(.callout)
            .foregroundStyle(tone.ink2)
            .lineLimit(2)
    }
}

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

private struct WeekDayRow: View {
    @Environment(\.surfaceTone) private var tone
    let session: PlannedSession
    let isToday: Bool
    let isDone: Bool
    let canMarkMissed: Bool
    let canUndo: Bool
    let open: @MainActor () -> Void
    let markMissed: @MainActor () -> Void
    let undo: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Button(action: open) {
                HStack(spacing: Space.s) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(symbolColor)
                        .frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    Text(session.weekday.short)
                        .textStyle(.headline)
                        .foregroundStyle(isToday ? tone.accent : tone.ink)
                        .frame(width: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title)
                            .textStyle(.body)
                            .foregroundStyle(tone.ink)
                            .strikethrough(session.status == .missed, color: tone.ink3)
                        if let detail { Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(session.focus == .rest)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(session.weekday.title), \(session.title)\(statusLabel)")
            .accessibilityIdentifier("training.day.\(session.weekday.rawValue)")

            if canMarkMissed || canUndo {
                Menu {
                    if canMarkMissed {
                        Button("Mark as missed", systemImage: "forward") { markMissed() }
                    }
                    if canUndo {
                        Button("Undo", systemImage: "arrow.uturn.backward") { undo() }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .foregroundStyle(tone.ink2)
                }
                .accessibilityLabel("Change \(session.weekday.title)")
            }
        }
        .opacity(session.status == .missed ? 0.55 : 1)
        .sensoryFeedback(.success, trigger: isDone)
    }

    private var detail: String? {
        if session.status == .moved, let from = session.movedFrom { return "Moved from \(from.title)" }
        if session.status == .missed { return "Missed" }
        guard session.focus != .rest else { return nil }
        return "\(session.minutes) min"
    }

    private var symbol: String {
        if isDone { return "checkmark.circle.fill" }
        if session.status == .missed { return "forward.circle" }
        if session.focus == .rest { return "moon" }
        return isToday ? "circle.inset.filled" : "circle"
    }

    private var symbolColor: Color {
        if isDone || isToday { return tone.accent }
        return tone.ink3
    }

    private var statusLabel: String {
        if isDone { return ", done" }
        if session.status == .missed { return ", missed" }
        if isToday { return ", today" }
        return ""
    }
}
