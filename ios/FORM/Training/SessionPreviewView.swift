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
    @State private var detail: SheetID<String>?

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
        ScreenScroll(funFact: .exercise) {
            VStack(alignment: .leading, spacing: Space.m) {
                DemoBanner()
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Numeral(value: "\(chosen.minutes)", unit: "min", style: .numeralHero)
                        .animation(Motion.number, value: chosen.minutes)
                    Spacer(minLength: 0)
                    ProvenanceTag(provenance: .planned)
                }
                TrackerStats([
                    TrackerStatItem(value: "\(chosen.exercises.count)", label: "Exercises"),
                    TrackerStatItem(value: "\(chosen.totalSets)", label: "Sets"),
                ])
                if isCompleted {
                    Label("Done", systemImage: "checkmark.circle.fill")
                        .textStyle(.headline)
                        .foregroundStyle(Palette.volt)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                if let suggestion {
                    suggestionPanel(suggestion)
                }
                exercisesPanel
                Panel(title: "Before you start") {
                    if chosen.exercises.contains(where: \.checkWeightLimit) {
                        Label(TrainingNote.checkEquipmentRatings.message, systemImage: "scalemass")
                            .textStyle(.callout)
                    }
                    Label("Effort about 7 of 10, 2 or 3 reps left", systemImage: "gauge.with.dots.needle.50percent")
                        .textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                    Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
                }
            }
        }
        .navigationTitle(session.title)
        .canvasNavigationBar()
        .formNavigationSubtitle(session.weekday.title)
        .sheet(item: $detail) { item in
            TrainingSheetHost {
                if let exercise = ExerciseLibrary.exercise(item.value) { ExerciseDetailView(exercise: exercise) }
            }
            .formSheetStyle()
        }
        .bottomBar {
            if session.focus != .rest && !isCompleted {
                PrimaryButton(title: canStart ? "Start workout" : "Finish the open workout first", isEnabled: canStart) {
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
            Label("Food targets stay the same", systemImage: "fork.knife")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
    }

    private var exercisesPanel: some View {
        Panel(title: "Exercises") {
            VStack(spacing: 0) {
                ForEach(Array(chosen.exercises.enumerated()), id: \.element.id) { i, planned in
                    if i > 0 { RowDivider() }
                    if let exercise = planned.exercise {
                        Button {
                            Haptics.tap()
                            detail = SheetID(value: exercise.id)
                        } label: {
                            PreviewExerciseRow(planned: planned, exercise: exercise,
                                               last: WorkoutHistory.describe(history.lastSets(exercise.id)),
                                               note: progressionNote(exercise))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Details", systemImage: "info.circle") {
                                Haptics.tap()
                                detail = SheetID(value: exercise.id)
                            }
                        }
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
            SymbolTile(symbol: exercise.symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).textStyle(.headline).foregroundStyle(tone.ink)
                Text(planned.setsText).textStyle(.callout).foregroundStyle(tone.ink2)
                if let last {
                    Label(last, systemImage: "clock.arrow.circlepath")
                        .textStyle(.footnote).foregroundStyle(tone.ink2)
                        .accessibilityLabel("Last time \(last)")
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
