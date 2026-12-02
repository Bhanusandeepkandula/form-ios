import SwiftUI
import FormCore

/// Every exercise FORM can plan, searchable and filtered by kind and place.
struct ExerciseLibraryView: View {
    /// Starting search, e.g. a muscle from a Training insight.
    var initialQuery = ""

    @State private var query = ""
    @State private var kind: ExerciseKind?
    @State private var place: TrainingEnvironment?
    @State private var detail: SheetID<String>?
    @State private var seeded = false

    private var results: [Exercise] {
        ExerciseLibrary.all.filter { e in
            (kind == nil || e.kind == kind) && (place.map { e.environments.contains($0) } ?? true)
                && (query.isEmpty || e.name.localizedStandardContains(query)
                    || e.primaryMuscles.contains { $0.title.localizedStandardContains(query) })
        }
    }

    var body: some View {
        #if DEBUG
        if let start = ExerciseDemoGallery.requestedStart {
            ScrollView { ExerciseDemoGallery(start: start) }
        } else {
            library
                // The clay figure's surface is built once; start it while the list shows.
                .task { ClayBody.prepare() }
        }
        #else
        library
            .task { ClayBody.prepare() }
        #endif
    }

    private var library: some View {
        ScreenScroll(funFact: .exercise) {
            VStack(alignment: .leading, spacing: Space.m) {
                RecipeSearchField(text: $query, prompt: "Exercise or muscle")
                Numeral(value: "\(results.count)", unit: results.count == 1 ? "exercise" : "exercises", style: .numeralLarge)
                    .animation(Motion.number, value: results.count)
                FlowLayout {
                    ChoiceChip(title: "All", isSelected: kind == nil) { kind = nil }
                    ForEach(ExerciseKind.allCases, id: \.self) { k in
                        ChoiceChip(title: k.title, isSelected: kind == k) { kind = kind == k ? nil : k }
                    }
                }
                FlowLayout {
                    ChoiceChip(title: "Gym and home", isSelected: place == nil) { place = nil }
                    ForEach(TrainingEnvironment.allCases, id: \.self) { p in
                        ChoiceChip(title: p.title, isSelected: place == p) { place = place == p ? nil : p }
                    }
                }
            }
        } content: {
            Panel(title: "Exercises", subtitle: "Seated and supported first") {
                ContentStateView(state: results.isEmpty ? .empty : .loaded(results),
                                 emptyTitle: "No matches",
                                 emptyMessage: "Try another word or clear the filters.") { list in
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { RowDivider() }
                            Button {
                                Haptics.tap()
                                detail = SheetID(value: e.id)
                            } label: {
                                ExerciseRow(exercise: e)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Details", systemImage: "info.circle") {
                                    Haptics.tap()
                                    detail = SheetID(value: e.id)
                                }
                                if let muscle = e.primaryMuscles.first {
                                    Button("More for \(muscle.title.lowercased())", systemImage: "line.3.horizontal.decrease.circle") {
                                        Haptics.selection()
                                        query = muscle.title
                                    }
                                }
                            }
                            .accessibilityIdentifier("library.\(e.id)")
                        }
                    }
                }
            }
        }
        .navigationTitle("Exercises")
        .canvasNavigationBar()
        .onAppear {
            guard !seeded else { return }
            seeded = true
            query = initialQuery
        }
        .sheet(item: $detail) { item in
            TrainingSheetHost {
                if let exercise = ExerciseLibrary.exercise(item.value) { ExerciseDetailView(exercise: exercise) }
            }
            .formSheetStyle()
        }
    }
}

private struct ExerciseRow: View {
    @Environment(\.surfaceTone) private var tone
    let exercise: Exercise

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: exercise.symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name).textStyle(.headline).foregroundStyle(tone.ink)
                Text(exercise.primaryMuscles.map(\.title).joined(separator: ", "))
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One exercise: targets, how to do it, what it asks of your joints, and easier or harder options.
struct ExerciseDetailView: View {
    let exercise: Exercise

    private var easier: [Exercise] { ExerciseLibrary.exercises([exercise.regressionID].compactMap { $0 }) }
    private var harder: [Exercise] { ExerciseLibrary.exercises([exercise.progressionID].compactMap { $0 }) }
    private var alternatives: [Exercise] { ExerciseLibrary.exercises(exercise.alternativeIDs) }

    /// "2 × 10–12" reps, "15" min, "2 × 30" s.
    private var headline: (value: String, unit: String) {
        let p = exercise.prescription
        let prefix = p.sets > 1 ? "\(p.sets) × " : ""
        if let low = p.repsLow, let high = p.repsHigh { return (prefix + (low == high ? "\(low)" : "\(low)–\(high)"), "reps") }
        if let d = p.durationSeconds { return d >= 120 ? (prefix + "\(d / 60)", "min") : (prefix + "\(d)", "s") }
        return ("\(p.sets)", "sets")
    }

    var body: some View {
        ScreenScroll(funFact: .exercise) {
            VStack(alignment: .leading, spacing: Space.m) {
                ExerciseDemoCard(exercise: exercise)
                HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                    Numeral(value: headline.value, unit: headline.unit, style: .numeralLarge)
                    if exercise.prescription.restSeconds > 0 {
                        Numeral(value: "\(exercise.prescription.restSeconds)", unit: "s rest", style: .numeralMedium)
                    }
                }
                FlowLayout {
                    TagLabel(text: exercise.kind.title)
                    TagLabel(text: exercise.difficulty.title)
                    ForEach(exercise.equipment, id: \.self) { TagLabel(text: $0.title) }
                }
                if exercise.checkWeightLimit {
                    Notice(text: "Check the equipment rating first.", isAttention: true)
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                Panel(title: "How to do it", subtitle: exercise.tempo.map { "Tempo \($0.lowercased())" }) {
                    ForEach(Array(exercise.cues.enumerated()), id: \.offset) { i, cue in
                        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                            Text("\(i + 1)").textStyle(.headline).foregroundStyle(Palette.panelAccent).frame(width: 20, alignment: .leading)
                            Text(cue).textStyle(.body)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Panel(title: "Joints and safety") {
                    Text(exercise.jointNotes).textStyle(.body)
                    ForEach(exercise.safety, id: \.self) { line in
                        Text(line).textStyle(.body).foregroundStyle(Palette.inkSecondary)
                    }
                    if exercise.needsFloor {
                        Label("Floor work, use a chair to help", systemImage: "chair.fill")
                            .textStyle(.body).foregroundStyle(Palette.inkSecondary)
                    }
                    if !exercise.avoidWith.isEmpty {
                        Text("Left out of plans if your \(exercise.avoidWith.map { $0.title.lowercased() }.joined(separator: " or ")) hurt.")
                            .textStyle(.body).foregroundStyle(Palette.inkSecondary)
                    }
                }
                Panel(title: "Muscles") {
                    Text(exercise.primaryMuscles.map(\.title).joined(separator: ", ")).textStyle(.headline)
                    if !exercise.secondaryMuscles.isEmpty {
                        Text("Also \(exercise.secondaryMuscles.map { $0.title.lowercased() }.joined(separator: ", "))")
                            .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                }
                if !options.isEmpty {
                    Panel(title: "Easier, harder, other options") {
                        VStack(spacing: 0) {
                            ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                                if i > 0 { RowDivider() }
                                link(option.exercise, detail: option.detail)
                            }
                        }
                    }
                }
                Notice(text: TrainingSafety.urgentCareLine, isAttention: true)
            }
        }
        .navigationTitle(exercise.name)
        .canvasNavigationBar()
    }

    /// Easier first, then the next step, then other low-impact options, each once.
    private var options: [(exercise: Exercise, detail: String)] {
        let others = alternatives.filter { a in !easier.contains(a) && !harder.contains(a) }
        return easier.map { (exercise: $0, detail: "Easier") } + harder.map { (exercise: $0, detail: "Next step") }
            + others.map { (exercise: $0, detail: "Low-impact option") }
    }

    private func link(_ e: Exercise, detail: String) -> some View {
        NavigationLink(value: TrainingRoute.exercise(e.id)) {
            LinkRow(title: e.name, detail: detail)
                .padding(.vertical, Space.s)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
    }
}
