import SwiftUI
import SwiftData
import FormCore

/// Live workout: current set with last time's numbers, load and rep steppers, effort, a pain
/// flag that stops progression, rest timer, pause, skip, swap and reorder. Prescribed values
/// stay as planned; what you do is logged separately.
struct ActiveWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.workoutActivityDriver) private var activityDriver
    @Query(sort: \WorkoutSessionRecord.startedAt) private var allSessions: [WorkoutSessionRecord]

    let session: WorkoutSessionRecord
    let injuries: Set<InjuryArea>
    let environment: TrainingEnvironment
    let onClose: @MainActor () -> Void

    @State private var focusOrder: Int?
    @State private var draft = SetDraft()
    @State private var draftSetID: UUID?
    @State private var restEndsAt: Date?
    @State private var restDoneTick = 0
    @State private var loggedTick = 0
    @State private var showFinish = false
    @State private var substitute: SubstituteTarget?
    @State private var finished = false
    @State private var emergency: PainKind?

    private var history: WorkoutHistory { WorkoutHistory(allSessions) }
    private var orders: [Int] { session.exerciseOrders }

    private func pending(_ order: Int) -> [WorkoutSetRecord] {
        session.setRecords(forOrder: order).filter { $0.status == .pending }
    }

    private var currentOrder: Int? {
        if let f = focusOrder, !pending(f).isEmpty { return f }
        return orders.first { !pending($0).isEmpty }
    }

    private var currentSet: WorkoutSetRecord? { currentOrder.flatMap { pending($0).first } }
    private var doneCount: Int { session.sets.filter { $0.status == .done }.count }
    private var pendingCount: Int { session.sets.filter { $0.status == .pending }.count }

    var body: some View {
        NavigationStack {
            Group {
                if finished {
                    WorkoutSummaryView(session: session, onDone: onClose)
                } else {
                    workout
                }
            }
            .navigationDestination(for: TrainingRoute.self) { route in
                if case .exercise(let id) = route, let exercise = ExerciseLibrary.exercise(id) {
                    ExerciseDetailView(exercise: exercise)
                }
            }
        }
    }

    private var workout: some View {
        ScreenScroll {
            header
        } content: {
            if let emergency {
                emergencyPanel(emergency)
            } else if session.isPaused {
                pausedPanel
            }
            if let end = restEndsAt {
                RestPanel(endsAt: end,
                          addTime: { restEndsAt = end.addingTimeInterval(15); pushUpdate() },
                          skip: { restEndsAt = nil; pushUpdate() })
            }
            if emergency == nil, let set = currentSet, let exercise = set.exercise {
                SetCard(record: set, exercise: exercise,
                        setNumber: set.setIndex + 1, setCount: session.setRecords(forOrder: set.exerciseOrder).count,
                        previous: WorkoutHistory.describe(history.lastSets(set.exerciseID, excluding: session.id)),
                        isPaused: session.isPaused, draft: $draft,
                        log: { log(set) }, skip: { skip(set) },
                        swap: { substitute = SubstituteTarget(order: set.exerciseOrder) })
            } else if emergency == nil, currentSet == nil {
                Panel(title: "All sets done") {
                    PrimaryButton(title: "Finish workout") { finish() }
                        .accessibilityIdentifier("workout.finishAll")
                }
            }
            exercisesPanel
            Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
        }
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { togglePause() } label: { Image(systemName: session.isPaused ? "play" : "pause") }
                    .accessibilityLabel(session.isPaused ? "Resume" : "Pause")
                    .accessibilityIdentifier("workout.pause")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Finish") {
                    if pendingCount > 0 { showFinish = true } else { finish() }
                }
                    .accessibilityIdentifier("workout.finish")
            }
        }
        .confirmationDialog("Finish workout?", isPresented: $showFinish, titleVisibility: .visible) {
            Button("Finish and skip the rest") { finish() }
            Button("Discard workout", role: .destructive) { discard() }
        } message: {
            Text("\(pendingCount) sets not done yet.")
        }
        .sheet(item: $substitute) { target in
            SubstituteSheet(current: session.setRecords(forOrder: target.order).first?.exercise,
                            options: options(for: target.order)) { chosen in
                apply(chosen, to: target.order)
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: restEndsAt) {
            guard let end = restEndsAt else { return }
            let wait = end.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, restEndsAt == end else { return }
            restEndsAt = nil
            restDoneTick += 1
            pushUpdate()
        }
        .onChange(of: currentSet?.id, initial: true) { _, _ in prepareDraft() }
        .onAppear { activityDriver.start(session.activitySnapshot(restEndsAt: restEndsAt)) }
        .sensoryFeedback(.success, trigger: restDoneTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: loggedTick)
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            DemoBanner()
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Numeral(value: WorkoutClock.text(session.elapsed(at: timeline.date)),
                        unit: session.isPaused ? "paused" : "elapsed", style: .numeralHero)
            }
            .accessibilityIdentifier("workout.elapsed")
            Text("\(doneCount) of \(session.sets.count) sets done")
                .textStyle(.callout).foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
    }

    private var pausedPanel: some View {
        Panel(title: "Paused") {
            Text("The clock is stopped.").textStyle(.body).foregroundStyle(.secondary)
            PrimaryButton(title: "Resume") { togglePause() }
                .accessibilityIdentifier("workout.resume")
        }
    }

    private func emergencyPanel(_ kind: PainKind) -> some View {
        Panel(title: "Stop now", subtitle: kind.title) {
            Notice(text: TrainingSafety.response(to: kind).message, isAttention: true)
            PrimaryButton(title: "End workout") { finish() }
                .accessibilityIdentifier("workout.endEmergency")
        }
    }

    private var exercisesPanel: some View {
        Panel(title: "Exercises") {
            VStack(spacing: 0) {
                ForEach(Array(orders.enumerated()), id: \.element) { i, order in
                    if i > 0 { RowDivider() }
                    ExerciseProgressRow(sets: session.setRecords(forOrder: order), isCurrent: order == currentOrder,
                                        canMoveUp: i > 0, canMoveDown: i < orders.count - 1,
                                        select: { focusOrder = order },
                                        moveUp: { move(order, by: -1) }, moveDown: { move(order, by: 1) },
                                        swap: { substitute = SubstituteTarget(order: order) },
                                        skip: { skipExercise(order) })
                }
            }
        }
    }

    // MARK: Actions

    private func prepareDraft() {
        guard let set = currentSet, draftSetID != set.id else { return }
        draftSetID = set.id
        let earlier = session.setRecords(forOrder: set.exerciseOrder).last { $0.status == .done }
        let lastTime = history.lastSets(set.exerciseID, excluding: session.id).first
        var d = SetDraft()
        d.reps = earlier?.actualReps ?? set.prescribedRepsHigh ?? set.prescribedRepsLow ?? 10
        d.loadKg = set.prescribedLoadKg ?? earlier?.actualLoadKg ?? lastTime?.actualLoadKg ?? 0
        d.durationSeconds = set.prescribedDurationSeconds ?? 60
        // Effort starts empty: an unrated set never counts toward a load increase.
        d.rpe = nil
        draft = d
    }

    private func log(_ set: WorkoutSetRecord) {
        guard let exercise = set.exercise else { return }
        let hasReps = set.prescribedRepsLow != nil || set.prescribedRepsHigh != nil
        set.actualReps = hasReps ? draft.reps : nil
        set.actualLoadKg = exercise.isLoadTracked ? draft.loadKg : nil
        set.actualDurationSeconds = exercise.loadType == .timed ? draft.durationSeconds : nil
        set.rpe = exercise.kind == .strength ? draft.rpe.map { Double($0) } : nil
        set.painFlag = draft.pain
        set.painKind = draft.pain ? draft.painKind : nil
        set.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        set.status = .done
        set.completedAt = .now
        loggedTick += 1

        if draft.pain {
            // Pain stops this exercise and its progression. Emergencies stop the session.
            let response = TrainingSafety.response(to: draft.painKind)
            for later in pending(set.exerciseOrder) {
                later.status = .skipped
                later.notes = "Stopped after pain"
            }
            restEndsAt = nil
            if response.endSession { emergency = draft.painKind }
        } else if set.restSeconds > 0, pendingCount > 0 {
            restEndsAt = Date.now.addingTimeInterval(Double(set.restSeconds))
        }
        try? context.save()
        pushUpdate()
    }

    private func skip(_ set: WorkoutSetRecord) {
        set.status = .skipped
        try? context.save()
        pushUpdate()
    }

    private func skipExercise(_ order: Int) {
        for set in pending(order) { set.status = .skipped }
        if focusOrder == order { focusOrder = nil }
        try? context.save()
        pushUpdate()
    }

    private func move(_ order: Int, by delta: Int) {
        guard let i = orders.firstIndex(of: order), orders.indices.contains(i + delta) else { return }
        let other = orders[i + delta]
        let mine = session.setRecords(forOrder: order)
        let theirs = session.setRecords(forOrder: other)
        withAnimation(Motion.step) {
            mine.forEach { $0.exerciseOrder = other }
            theirs.forEach { $0.exerciseOrder = order }
            if focusOrder == order { focusOrder = other } else if focusOrder == other { focusOrder = order }
        }
        try? context.save()
    }

    private func options(for order: Int) -> [Exercise] {
        guard let current = session.setRecords(forOrder: order).first?.exercise else { return [] }
        let ids = current.alternativeIDs + [current.regressionID].compactMap { $0 }
        return ExerciseLibrary.exercises(ids).filter { e in
            e.environments.contains(environment) && Set(e.avoidWith).isDisjoint(with: injuries) && e.id != current.id
        }
    }

    private func apply(_ replacement: Exercise, to order: Int) {
        for set in pending(order) {
            if set.substitutedFromID == nil { set.substitutedFromID = set.exerciseID }
            set.exerciseID = replacement.id
            set.prescribedRepsLow = replacement.prescription.repsLow
            set.prescribedRepsHigh = replacement.prescription.repsHigh
            set.prescribedDurationSeconds = replacement.prescription.durationSeconds
            set.prescribedLoadKg = nil
            set.restSeconds = replacement.prescription.restSeconds
        }
        draftSetID = nil
        focusOrder = order
        try? context.save()
        prepareDraft()
        pushUpdate()
    }

    private func togglePause() {
        if let pausedAt = session.pausedAt {
            session.pausedSeconds = WorkoutClock.resume(pausedSeconds: session.pausedSeconds, pausedAt: pausedAt, now: .now)
            session.pausedAt = nil
        } else {
            session.pausedAt = .now
            restEndsAt = nil
        }
        try? context.save()
        pushUpdate()
    }

    private func finish() {
        if let pausedAt = session.pausedAt {
            session.pausedSeconds = WorkoutClock.resume(pausedSeconds: session.pausedSeconds, pausedAt: pausedAt, now: .now)
            session.pausedAt = nil
        }
        for set in session.sets where set.status == .pending { set.status = .skipped }
        session.endedAt = .now
        // A session with nothing done is not counted as a workout.
        session.status = doneCount > 0 ? .completed : .abandoned
        restEndsAt = nil
        try? context.save()
        activityDriver.end(session.activitySnapshot(restEndsAt: nil))
        withAnimation(Motion.step) { finished = true }
    }

    private func discard() {
        let record = session
        activityDriver.end(record.activitySnapshot(restEndsAt: nil))
        onClose()
        // Delete after the cover has gone so nothing reads a deleted model mid-animation.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            context.delete(record)
            try? context.save()
        }
    }

    private func pushUpdate() {
        activityDriver.update(session.activitySnapshot(restEndsAt: restEndsAt))
    }
}

// MARK: - Draft

struct SetDraft: Equatable {
    var reps = 10
    var loadKg: Double = 0
    var durationSeconds = 60
    var rpe: Int?
    var pain = false
    var painKind: PainKind = .jointOrMuscle
    var notes = ""
}

private struct SubstituteTarget: Identifiable {
    let order: Int
    var id: Int { order }
}

// MARK: - Current set

private struct SetCard: View {
    @Environment(\.surfaceTone) private var tone
    let record: WorkoutSetRecord
    let exercise: Exercise
    let setNumber: Int
    let setCount: Int
    let previous: String?
    let isPaused: Bool
    @Binding var draft: SetDraft
    let log: @MainActor () -> Void
    let skip: @MainActor () -> Void
    let swap: @MainActor () -> Void

    private var hasReps: Bool { record.prescribedRepsLow != nil || record.prescribedRepsHigh != nil }

    var body: some View {
        Panel(title: exercise.name, subtitle: "Set \(setNumber) of \(setCount), \(record.prescribedText)") {
            if let previous {
                Text("Last time \(previous)").textStyle(.callout).foregroundStyle(.secondary)
            } else if exercise.kind == .strength {
                Text("First time. Pick a load you could lift 3 more times.").textStyle(.callout).foregroundStyle(.secondary)
            }
            if exercise.isLoadTracked {
                StepperRow(label: "Load", value: TrainingFormat.kgNumber(draft.loadKg), unit: "kg") {
                    Stepper("Load", value: $draft.loadKg, in: 0...400, step: exercise.loadIncrementKg ?? 2.5)
                }
                .accessibilityIdentifier("workout.load")
            }
            if hasReps {
                StepperRow(label: "Reps", value: "\(draft.reps)", unit: "reps") {
                    Stepper("Reps", value: $draft.reps, in: 0...50)
                }
                .accessibilityIdentifier("workout.reps")
            }
            if exercise.loadType == .timed {
                let long = (record.prescribedDurationSeconds ?? 60) >= 120
                StepperRow(label: "Time", value: long ? "\(draft.durationSeconds / 60)" : "\(draft.durationSeconds)",
                           unit: long ? "min" : "s") {
                    Stepper("Time", value: $draft.durationSeconds, in: 0...7200, step: long ? 60 : 5)
                }
                .accessibilityIdentifier("workout.time")
            }
            if exercise.kind == .strength {
                EffortPicker(value: $draft.rpe)
            }
            Toggle("Pain during this set", isOn: $draft.pain.animation(Motion.step))
                .textStyle(.body)
                .tint(tone.accent)
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("workout.pain")
            if draft.pain {
                FlowLayout {
                    ForEach(PainKind.allCases, id: \.self) { kind in
                        ChoiceChip(title: kind.title, isSelected: draft.painKind == kind) { draft.painKind = kind }
                    }
                }
                Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
                Text(TrainingSafety.response(to: draft.painKind).message)
                    .textStyle(.callout).foregroundStyle(.secondary)
            }
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .textStyle(.body)
                .lineLimit(1...3)
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("workout.notes")
            PrimaryButton(title: draft.pain ? "Log and stop this exercise" : "Log set", isEnabled: !isPaused, action: log)
                .accessibilityIdentifier("workout.logSet")
            HStack(spacing: Space.s) {
                SecondaryButton(title: "Skip set", action: skip)
                    .accessibilityIdentifier("workout.skipSet")
                SecondaryButton(title: "Swap", action: swap)
                    .accessibilityIdentifier("workout.swap")
            }
        }
    }
}

private struct StepperRow<Control: View>: View {
    @Environment(\.surfaceTone) private var tone
    let label: String
    let value: String
    let unit: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: label)
                Numeral(value: value, unit: unit, style: .numeralLarge)
                    .animation(Motion.number, value: value)
            }
            Spacer(minLength: Space.s)
            control
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue("\(value) \(unit)")
        }
    }
}

/// Rate of perceived exertion. 8 means you could have done about 2 more.
private struct EffortPicker: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            FieldLabel(text: "Effort out of 10")
            FlowLayout {
                ForEach(4...10, id: \.self) { n in
                    ChoiceChip(title: "\(n)", isSelected: value == n) { value = value == n ? nil : n }
                        .accessibilityLabel("Effort \(n) of 10")
                }
            }
            Text("8 means you could have done 2 more.").textStyle(.footnote).foregroundStyle(tone.ink2)
        }
        .accessibilityIdentifier("workout.effort")
    }
}

private struct RestPanel: View {
    let endsAt: Date
    let addTime: @MainActor () -> Void
    let skip: @MainActor () -> Void

    var body: some View {
        Panel(title: "Rest") {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Numeral(value: WorkoutClock.text(max(0, endsAt.timeIntervalSince(timeline.date)).rounded(.up)),
                        unit: "left", style: .numeralLarge)
            }
            .accessibilityIdentifier("workout.rest")
            HStack(spacing: Space.s) {
                SecondaryButton(title: "Add 15 s", action: addTime)
                SecondaryButton(title: "Skip rest", action: skip)
                    .accessibilityIdentifier("workout.skipRest")
            }
        }
    }
}

// MARK: - Exercise list

private struct ExerciseProgressRow: View {
    @Environment(\.surfaceTone) private var tone
    let sets: [WorkoutSetRecord]
    let isCurrent: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let select: @MainActor () -> Void
    let moveUp: @MainActor () -> Void
    let moveDown: @MainActor () -> Void
    let swap: @MainActor () -> Void
    let skip: @MainActor () -> Void

    private var exercise: Exercise? { sets.first?.exercise }
    private var done: Int { sets.filter { $0.status == .done }.count }
    private var pendingCount: Int { sets.filter { $0.status == .pending }.count }
    private var swappedFrom: String? { sets.first?.substitutedFromID.flatMap { ExerciseLibrary.exercise($0)?.name } }

    var body: some View {
        HStack(spacing: Space.s) {
            Button(action: select) {
                HStack(spacing: Space.s) {
                    Image(systemName: pendingCount == 0 ? "checkmark.circle.fill" : (isCurrent ? "circle.inset.filled" : "circle"))
                        .font(.title3)
                        .foregroundStyle(pendingCount == 0 || isCurrent ? tone.accent : tone.ink3)
                        .frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise?.name ?? "Exercise").textStyle(.headline).foregroundStyle(tone.ink)
                        Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pendingCount == 0)
            .accessibilityElement(children: .combine)

            Menu {
                if canMoveUp { Button("Move up", systemImage: "arrow.up") { moveUp() } }
                if canMoveDown { Button("Move down", systemImage: "arrow.down") { moveDown() } }
                if pendingCount > 0 {
                    Button("Swap exercise", systemImage: "arrow.left.arrow.right") { swap() }
                    Button("Skip exercise", systemImage: "forward") { skip() }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change \(exercise?.name ?? "exercise")")
        }
    }

    private var detail: String {
        var parts = ["\(done) of \(sets.count) sets"]
        if sets.contains(where: { $0.status == .skipped }) { parts.append("some skipped") }
        if let swappedFrom { parts.append("instead of \(swappedFrom.lowercased())") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Swap

private struct SubstituteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let current: Exercise?
    let options: [Exercise]
    let choose: @MainActor (Exercise) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    if options.isEmpty {
                        ContentStateView<Never, EmptyView>(state: .empty, emptyTitle: "No swap for this one",
                                                           emptyMessage: "Skip it instead, or ask a trainer for an option.") { _ in EmptyView() }
                    }
                    ForEach(options) { option in
                        ChoiceRow(title: option.name, detail: option.jointNotes, isSelected: false) {
                            choose(option)
                            dismiss()
                        }
                    }
                }
                .padding(Space.gutter)
            }
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(current.map { "Swap \($0.name.lowercased())" } ?? "Swap exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
