import SwiftUI
import SwiftData
import FormCore

enum TrainingRoute: Hashable {
    case preview(PlannedSession)
    case history
    case library
    case exercise(String)
    case summary(UUID)
}

/// Secondary Training screens. Each opens as a bottom sheet with its own navigation stack.
enum TrainingSheet: Identifiable, Hashable {
    case preview(PlannedSession)
    /// Library with a starting search (a muscle name from an insight), or "" for everything.
    case library(String)
    case history
    case settings
    case exercise(String)

    var id: String {
        switch self {
        case .preview(let s): "preview.\(s.id)"
        case .library(let q): "library.\(q)"
        case .history: "history"
        case .settings: "settings"
        case .exercise(let id): "exercise.\(id)"
        }
    }
}

/// An id wrapper so a String or UUID can drive `.sheet(item:)`.
struct SheetID<Value: Hashable>: Identifiable, Hashable {
    let value: Value
    var id: Value { value }
}

/// Sheet root: a navigation stack that can push exercise details and workout summaries, and a
/// close button for people who don't drag.
struct TrainingSheetHost<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationDestination(for: TrainingRoute.self) { route in
                    TrainingRouteDestination(route: route)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            Haptics.tap()
                            dismiss()
                        } label: { Image(systemName: "xmark") }
                            // The sheet's screens sit on the canvas: panelAccent would vanish on Cobalt.
                            .canvasBarButton()
                            .accessibilityLabel("Close")
                            .accessibilityIdentifier("sheet.close")
                    }
                }
        }
    }
}

/// Pushed screens inside a Training sheet.
struct TrainingRouteDestination: View {
    @Query(sort: \WorkoutSessionRecord.startedAt, order: .reverse) private var sessions: [WorkoutSessionRecord]
    let route: TrainingRoute

    var body: some View {
        switch route {
        case .exercise(let id):
            if let exercise = ExerciseLibrary.exercise(id) { ExerciseDetailView(exercise: exercise) }
        case .summary(let id):
            if let record = sessions.first(where: { $0.id == id }) { WorkoutSummaryView(session: record) }
        case .history:
            WorkoutHistoryView()
        case .library:
            ExerciseLibraryView()
        case .preview:
            EmptyView()
        }
    }
}

extension WorkoutSessionRecord {
    /// What FormCore's insight rules need from a finished workout.
    var completedWorkout: CompletedWorkout {
        let strength = sets.filter { $0.status == .done }.compactMap(\.exercise).filter { $0.kind == .strength }
        let muscles = Set(strength.flatMap(\.primaryMuscles))
        return CompletedWorkout(date: startedAt,
                                loadVolumeKg: WorkoutMath.summary(exerciseLogs, durationSeconds: nil).totalLoadVolumeKg,
                                activeMinutes: activeMinutes, muscles: muscles, isStrength: focus.isStrength || !muscles.isEmpty)
    }
}

/// Completed sessions indexed by exercise, for previous performance, progression and PBs.
struct WorkoutHistory {
    let sessions: [WorkoutSessionRecord]

    init(_ all: [WorkoutSessionRecord]) {
        sessions = all.filter { $0.status == .completed }.sorted { $0.startedAt < $1.startedAt }
    }

    func performances(_ exerciseID: String, excluding id: UUID? = nil) -> [ExercisePerformance] {
        sessions.compactMap { session -> ExercisePerformance? in
            guard session.id != id else { return nil }
            let sets = session.orderedSets.filter { $0.exerciseID == exerciseID }
            guard !sets.isEmpty else { return nil }
            return ExercisePerformance(exerciseID: exerciseID, date: session.startedAt, prescribedSets: sets.count, sets: sets.map(\.result))
        }
    }

    /// Done sets from the most recent session that included this exercise.
    func lastSets(_ exerciseID: String, excluding id: UUID? = nil) -> [WorkoutSetRecord] {
        for session in sessions.reversed() where session.id != id {
            let done = session.orderedSets.filter { $0.exerciseID == exerciseID && $0.status == .done }
            if !done.isEmpty { return done }
        }
        return []
    }

    func setHistory(_ exerciseID: String, excluding id: UUID?) -> [[WorkoutSetResult]] {
        performances(exerciseID, excluding: id).map(\.sets)
    }

    /// "60 kg × 12, 12" or "12, 10 reps" or "15 min".
    static func describe(_ sets: [WorkoutSetRecord]) -> String? {
        guard let first = sets.first else { return nil }
        let reps = sets.compactMap(\.actualReps)
        let loads = Set(sets.compactMap(\.actualLoadKg))
        if let d = sets.compactMap(\.actualDurationSeconds).max(), reps.isEmpty {
            return TrainingFormat.duration(d)
        }
        guard !reps.isEmpty else { return nil }
        let repText = reps.map { String($0) }.joined(separator: ", ")
        if loads.count == 1, let kg = loads.first, first.exercise?.isLoadTracked == true {
            return "\(TrainingFormat.kg(kg)) × \(repText)"
        }
        if loads.count > 1 {
            return sets.compactMap { s in s.actualReps.map { r in "\(s.actualLoadKg.map(TrainingFormat.kg) ?? Format.missing) × \(r)" } }
                .joined(separator: ", ")
        }
        return "\(repText) reps"
    }
}

/// A line of text with a leading status symbol, used for readiness reasons and notes.
struct ReasonRow: View {
    @Environment(\.surfaceTone) private var tone
    let reason: ReadinessReason

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(reason.text).textStyle(.body).foregroundStyle(tone.ink)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var symbol: String {
        switch reason.effect {
        case .strongNegative, .negative: "arrow.down"
        case .positive: "arrow.up"
        case .neutral: "minus"
        }
    }

    private var color: Color {
        switch reason.effect {
        case .strongNegative, .negative: tone.attention
        case .positive: tone.accent
        case .neutral: tone.ink3
        }
    }

    private var accessibilityText: String {
        switch reason.effect {
        case .strongNegative, .negative: "Lowers readiness. \(reason.text)"
        case .positive: "Helps readiness. \(reason.text)"
        case .neutral: reason.text
        }
    }
}

/// Small non-interactive capsule label (kind, difficulty, equipment).
struct TagLabel: View {
    @Environment(\.surfaceTone) private var tone
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.caption)
            .foregroundStyle(tone.ink2)
            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
            .background(Capsule().fill(tone.track))
    }
}

/// Divided rows inside a panel.
struct RowDivider: View {
    var body: some View { Divider().overlay(Palette.hairline) }
}

extension ReadinessLevel {
    var sentence: String {
        switch self {
        case .low: "Readiness low"
        case .normal: "Readiness normal"
        case .good: "Readiness good"
        }
    }
}

extension PlannedExercise {
    /// "2 × 10–12 reps", "15 min".
    var setsText: String {
        let target = prescription.targetText
        if (exercise?.kind == .cardio) || sets == 1 && durationSeconds != nil { return target }
        return "\(sets) × \(target)"
    }
}
