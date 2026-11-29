import SwiftUI
import SwiftData
import FormCore

/// After a workout, or from history: time, volume, personal bests, and each set as planned
/// next to what was done.
struct WorkoutSummaryView: View {
    @Query(sort: \WorkoutSessionRecord.startedAt) private var allSessions: [WorkoutSessionRecord]
    let session: WorkoutSessionRecord
    var onDone: (@MainActor () -> Void)? = nil
    @State private var appeared = false

    private var summary: WorkoutSummary {
        let history = WorkoutHistory(allSessions)
        var past: [String: [[WorkoutSetResult]]] = [:]
        for id in Set(session.sets.map(\.exerciseID)) {
            past[id] = history.sessions.filter { $0.startedAt < session.startedAt }
                .compactMap { s -> [WorkoutSetResult]? in
                    let sets = s.orderedSets.filter { $0.exerciseID == id }
                    return sets.isEmpty ? nil : sets.map(\.result)
                }
        }
        return WorkoutMath.summary(session.exerciseLogs, durationSeconds: session.elapsed(), history: past)
    }

    var body: some View {
        let s = summary
        ScreenScroll(funFact: .exercise) {
            VStack(alignment: .leading, spacing: Space.m) {
                DemoBanner()
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: session.status == .abandoned ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(Palette.volt)
                        .symbolEffect(.bounce, value: appeared)
                        .accessibilityHidden(true)
                    Numeral(value: WorkoutClock.text(s.durationSeconds ?? 0), unit: "total", style: .numeralHero)
                }
                TrackerStats([
                    TrackerStatItem(value: "\(s.doneSets)", unit: "of \(s.prescribedSets)", label: "Sets"),
                    TrackerStatItem(value: s.totalLoadVolumeKg.map { Format.number($0) } ?? Format.missing,
                                    unit: s.totalLoadVolumeKg == nil ? nil : "kg", label: "Volume"),
                    TrackerStatItem(value: "\(s.personalBests.count)", label: "Personal bests"),
                ])
                if session.status == .abandoned {
                    Notice(text: "No sets logged, so it doesn't count.")
                } else if s.hadPain {
                    Notice(text: "Pain flagged. That load holds until a pain-free session.", isAttention: true)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                if !s.personalBests.isEmpty {
                    Panel(title: "Personal bests") {
                        VStack(spacing: 0) {
                            ForEach(Array(s.personalBests.enumerated()), id: \.offset) { i, best in
                                if i > 0 { RowDivider() }
                                PersonalBestRow(best: best)
                            }
                        }
                    }
                }
                // The volume note belongs to the panel it explains, so it sits close under it.
                VStack(alignment: .leading, spacing: Space.s) {
                    Panel(title: "Planned and done") {
                        VStack(spacing: 0) {
                            ForEach(Array(session.exerciseOrders.enumerated()), id: \.element) { i, order in
                                if i > 0 { RowDivider() }
                                ExerciseResultRow(sets: session.setRecords(forOrder: order),
                                                  volume: s.exercises.first { $0.exerciseID == session.setRecords(forOrder: order).first?.exerciseID })
                            }
                        }
                    }
                    if s.totalLoadVolumeKg == nil, s.doneSets > 0 {
                        Text("Volume counts weights and machines. Bodyweight and bands count reps.")
                            .textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                    }
                }
            }
        }
        .navigationTitle(session.title)
        .canvasNavigationBar()
        .formNavigationSubtitle(session.startedAt.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        onDone()
                    }
                        .canvasBarButton()
                        .accessibilityIdentifier("summary.done")
                }
            }
        }
        .sensoryFeedback(.success, trigger: s.personalBests.count)
        .onAppear { appeared = true }
    }
}

private struct PersonalBestRow: View {
    @Environment(\.surfaceTone) private var tone
    let best: PersonalBest

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            SymbolTile(symbol: "trophy.fill", tint: Palette.success, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(ExerciseLibrary.exercise(best.exerciseID)?.name ?? best.exerciseID).textStyle(.headline).foregroundStyle(tone.ink)
                Text("\(best.kind.title), was \(format(best.previous))").textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer()
            Text(format(best.value)).textStyle(.headline)
                .foregroundStyle(tone.accent)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }

    private func format(_ v: Double) -> String {
        switch best.kind {
        case .heaviestLoad, .bestSetVolume: TrainingFormat.kg(v)
        case .mostReps: "\(Int(v)) reps"
        case .longestHold: TrainingFormat.duration(Int(v))
        }
    }
}

private struct ExerciseResultRow: View {
    @Environment(\.surfaceTone) private var tone
    let sets: [WorkoutSetRecord]
    let volume: ExerciseVolume?

    private var exercise: Exercise? { sets.first?.exercise }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(exercise?.name ?? "Exercise").textStyle(.headline).foregroundStyle(tone.ink)
                Spacer()
                if let kg = volume?.loadVolumeKg {
                    Text("\(Format.number(kg)) kg").textStyle(.callout).foregroundStyle(tone.ink2)
                } else if let note = volume?.volumeNote {
                    Text(note).textStyle(.footnote).foregroundStyle(tone.ink3)
                }
            }
            if let from = sets.first?.substitutedFromID, let original = ExerciseLibrary.exercise(from) {
                Text("Instead of \(original.name.lowercased())").textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            ForEach(sets) { set in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("Set \(set.setIndex + 1)").textStyle(.footnote).foregroundStyle(tone.ink3)
                        .frame(width: 48, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(set.actualText).textStyle(.callout).foregroundStyle(set.status == .done ? tone.ink : tone.ink3)
                        Text("Planned \(set.prescribedText)").textStyle(.footnote).foregroundStyle(tone.ink2)
                        if set.painFlag {
                            Text(set.painKind?.title ?? "Pain flagged").textStyle(.footnote).foregroundStyle(tone.attention)
                        }
                        if !set.notes.isEmpty {
                            Text(set.notes).textStyle(.footnote).foregroundStyle(tone.ink2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, Space.s)
    }
}
