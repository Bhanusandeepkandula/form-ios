import SwiftUI
import SwiftData
import FormCore

/// What a session holds before you start: exercises, targets, last time, and a lighter option
/// when recovery is low. Lighter is a proposal; you choose.
struct SessionPreviewView: View {
    @Query(sort: \WorkoutSessionRecord.startedAt) private var sessions: [WorkoutSessionRecord]

    let session: PlannedSession
    let proposal: SessionProposal?
    let readiness: ReadinessLevel
    let clearance: ClearanceStatus
    let isCompleted: Bool
    let canStart: Bool
    let start: @MainActor (PlannedSession, SessionProposalKind) -> Void

    @State private var choice: SessionProposalKind = .asPlanned

    private var suggestion: SessionProposal? {
        guard let proposal, proposal.kind != .asPlanned else { return nil }
        return proposal
    }

    private var chosen: PlannedSession {
        if choice != .asPlanned, let suggestion { return suggestion.session }
        return session
    }

    private var history: WorkoutHistory { WorkoutHistory(sessions) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.m) {
                DemoBanner()
                Numeral(value: "\(chosen.minutes)", unit: "min", style: .numeralHero)
                    .animation(Motion.number, value: chosen.minutes)
                HStack(alignment: .top) {
                    BigStat(label: "Exercises", value: Double(chosen.exercises.count), provenance: .planned)
                    BigStat(label: "Sets", value: Double(chosen.totalSets), provenance: .planned)
                    BigStat(label: "Active minutes", value: Double(chosen.activeMinutes), unit: "min", provenance: .planned)
                }
                if isCompleted {
                    Notice(text: "Done. Nice work.")
                }
            }
        } content: {
            if let suggestion {
                suggestionPanel(suggestion)
            }
            exercisesPanel
            Panel(title: "Before you start") {
                if chosen.exercises.contains(where: \.checkWeightLimit) {
                    Text(TrainingNote.checkEquipmentRatings.message).textStyle(.body)
                }
                Text("Leave 2 or 3 reps in reserve. Effort around 7 out of 10 is right for now.")
                    .textStyle(.body).foregroundStyle(.secondary)
                Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
            }
        }
        .navigationTitle(session.title)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .formNavigationSubtitle(session.weekday.title)
        .bottomBar {
            if session.focus != .rest && !isCompleted {
                PrimaryButton(title: canStart ? "Start workout" : "Finish your current workout first", isEnabled: canStart) {
                    start(chosen, choice)
                }
                .tone(.canvas)
                .accessibilityIdentifier("session.start")
            }
        }
    }

    private func suggestionPanel(_ s: SessionProposal) -> some View {
        // Never pre-selected: the lighter version is a proposal that needs your choice.
        Panel(title: s.kind.title, subtitle: s.reasons.isEmpty ? nil : s.reasons.joined(separator: ". ")) {
            ChoiceRow(title: s.kind == .restOrWalk ? "Easy walk instead" : "Lighter version",
                      detail: "\(s.session.totalSets) sets, about \(s.session.minutes) min",
                      isSelected: choice == s.kind) { choice = s.kind }
                .accessibilityIdentifier("session.lighter")
            ChoiceRow(title: "As planned", detail: "\(session.totalSets) sets, about \(session.minutes) min",
                      isSelected: choice == .asPlanned) { choice = .asPlanned }
                .accessibilityIdentifier("session.asPlanned")
            Text("Food targets stay the same either way.")
                .textStyle(.footnote).foregroundStyle(.secondary)
        }
    }

    private var exercisesPanel: some View {
        Panel(title: "Exercises") {
            VStack(spacing: 0) {
                ForEach(Array(chosen.exercises.enumerated()), id: \.element.id) { i, planned in
                    if i > 0 { RowDivider() }
                    if let exercise = planned.exercise {
                        NavigationLink(value: TrainingRoute.exercise(exercise.id)) {
                            PreviewExerciseRow(planned: planned, exercise: exercise,
                                               last: WorkoutHistory.describe(history.lastSets(exercise.id)),
                                               note: progressionNote(exercise))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func progressionNote(_ exercise: Exercise) -> String? {
        guard exercise.kind == .strength else { return nil }
        let effective: ReadinessLevel = choice == .asPlanned ? (readiness == .low ? .normal : readiness) : .low
        let decision = TrainingProgression.decide(exercise: exercise, history: history.performances(exercise.id),
                                                  readiness: effective, clearance: clearance)
        switch decision.action {
        case .increaseLoad(_, let to) where chosen.progressionAllowed && choice == .asPlanned && readiness != .low:
            return "Up to \(TrainingFormat.kg(to)) today. \(decision.message)"
        case .advance(let next) where chosen.progressionAllowed:
            return "Ready for \(ExerciseLibrary.exercise(next)?.name.lowercased() ?? "the next step") next time."
        case .deload(let kg, _):
            return kg.map { "\(TrainingFormat.kg($0)) today. \(decision.message)" } ?? decision.message
        default:
            return decision.reasons == [.noHistory] ? decision.message : nil
        }
    }
}

private struct PreviewExerciseRow: View {
    @Environment(\.surfaceTone) private var tone
    let planned: PlannedExercise
    let exercise: Exercise
    let last: String?
    let note: String?

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: exercise.symbol)
                .font(.title3)
                .foregroundStyle(tone.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).textStyle(.headline).foregroundStyle(tone.ink)
                Text(planned.setsText).textStyle(.callout).foregroundStyle(tone.ink2)
                if let last {
                    Text("Last time \(last)").textStyle(.footnote).foregroundStyle(tone.ink2)
                }
                if let note {
                    Text(note).textStyle(.footnote).foregroundStyle(tone.ink2)
                }
                if planned.checkWeightLimit {
                    Text("Check the weight rating").textStyle(.footnote).foregroundStyle(tone.attention)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Size.minTouch)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
