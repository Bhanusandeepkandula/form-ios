import SwiftUI
import SwiftData
import FormCore

/// Log a workout in a few taps: type, duration, effort, when it ended. The energy figure is an
/// estimate (MET × weight × time) and says so. Saves to Apple Health when allowed.
struct ExerciseLogSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let weightKg: Double?
    let isDemo: Bool
    let health: ExerciseHealth
    let saved: @MainActor () -> Void

    @State private var activity: ExerciseActivity = .walk
    @State private var minutes = 30
    @State private var intensity: ExerciseIntensity = .moderate
    @State private var end = Date.now
    @State private var isSaving = false

    private var kcal: Double? {
        ExerciseTracker.estimatedKcal(activity, intensity, minutes: Double(minutes), weightKg: weightKg)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    typeGrid
                    duration
                    VStack(alignment: .leading, spacing: Space.xs) {
                        FieldLabel(text: "Effort")
                        Picker("Effort", selection: $intensity) {
                            ForEach(ExerciseIntensity.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: intensity) { _, _ in Haptics.selection() }
                        .accessibilityIdentifier("exerciseLog.intensity")
                    }
                    DatePicker("Finished", selection: $end, in: ...Date.now)
                        .textStyle(.body)
                        .accessibilityIdentifier("exerciseLog.end")
                    estimate
                }
                .padding(Space.gutter)
            }
            .navigationTitle("Log workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Haptics.press()
                        Task { await save() }
                    } label: {
                        // Apple Health can take a moment; show that the save is under way.
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                        .disabled(isSaving)
                        .accessibilityLabel("Save")
                        .accessibilityIdentifier("exerciseLog.save")
                }
            }
        }
    }

    private var typeGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: Space.xs)], spacing: Space.xs) {
            ForEach(ExerciseActivity.allCases) { kind in
                TypeButton(activity: kind, isSelected: activity == kind) { activity = kind }
            }
        }
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: "\(minutes)", unit: "min", style: .numeralLarge)
                    .animation(Motion.number, value: minutes)
                Spacer()
                // One selection haptic per step. A chip tap plays its own, so this is not
                // `.stepperFeedback`, which would fire on chip taps too.
                Stepper("Duration", value: Binding(get: { minutes }, set: { Haptics.selection(); minutes = $0 }),
                        in: 5...600, step: 5)
                    .labelsHidden()
                    .accessibilityValue("\(minutes) minutes")
                    .accessibilityIdentifier("exerciseLog.duration")
            }
            // Wraps at large text sizes instead of running off the edge.
            FlowLayout {
                ForEach([15, 30, 45, 60, 90], id: \.self) { value in
                    ChoiceChip(title: "\(value)", isSelected: minutes == value) { minutes = value }
                        .accessibilityLabel("\(value) minutes")
                }
            }
        }
    }

    private var estimate: some View {
        HStack(spacing: Space.s) {
            if let kcal {
                Text("About \(Format.number(kcal)) kcal").textStyle(.headline).foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                ProvenanceTag(provenance: .estimated)
            } else {
                Text("Add your weight to see an energy estimate.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("exerciseLog.estimate")
    }

    private func save() async {
        isSaving = true
        let start = end.addingTimeInterval(-Double(minutes) * 60)
        context.insert(WorkoutSessionRecord.logged(activity, start: start, minutes: minutes, energyKcal: kcal, isDemo: isDemo))
        try? context.save()
        if !isDemo { _ = await health.save(activity, start: start, end: end) }
        saved()
        dismiss()
    }
}

private struct TypeButton: View {
    let activity: ExerciseActivity
    let isSelected: Bool
    let select: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            select()
        } label: {
            VStack(spacing: Space.xxs) {
                Image(systemName: activity.symbol)
                    .font(.title2.weight(.semibold))
                    .frame(height: 32)
                Text(activity.title).textStyle(.caption).lineLimit(2).multilineTextAlignment(.center)
            }
            .foregroundStyle(isSelected ? Palette.onPanelAccent : Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                .fill(isSelected ? Palette.panelAccent : Palette.elevated))
            .contentShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(activity.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("exerciseLog.type.\(activity.rawValue)")
    }
}
