import SwiftUI
import FormCore

/// Quick add: four big vessel tiles (150, 250, 500, 750 ml) or a typed amount. Adding closes
/// the sheet; the page has Undo.
struct WaterAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    let add: @MainActor (Double) -> Void

    @State private var custom: Int?
    @FocusState private var customFocused: Bool

    private var customValid: Bool {
        custom.map { Hydration.entryRangeMl.contains(Double($0)) } ?? false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("Add water").textStyle(.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s)], spacing: Space.s) {
                    ForEach(WaterVessel.allCases) { vessel in
                        Button { commit(vessel.ml) } label: { tile(vessel) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(vessel.title), \(vessel.rawValue) millilitres")
                            .accessibilityIdentifier("water.add.\(vessel.rawValue)")
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Custom amount").textStyle(.headline)
                    HStack(spacing: Space.s) {
                        HStack(spacing: Space.xxs) {
                            TextField("300", value: $custom, format: .number)
                                .keyboardType(.numberPad)
                                .focused($customFocused)
                                .submitLabel(.done)
                                .onSubmit(addCustom)
                                .textStyle(.numeralMedium)
                                .accessibilityLabel("Custom amount in millilitres")
                                .accessibilityIdentifier("water.custom.field")
                            Text("ml").textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                        }
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: Size.pill)
                        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
                        PrimaryButton(title: "Add", isEnabled: customValid, action: addCustom)
                            .fixedSize()
                            .accessibilityIdentifier("water.custom.add")
                    }
                    Text("50 to 2,000 ml").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            .padding(Space.gutter)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .dismissesKeyboardOnTap()
        .accessibilityIdentifier("water.addSheet")
    }

    private func tile(_ vessel: WaterVessel) -> some View {
        VStack(spacing: Space.xs) {
            Image(vessel.imageName)
                .resizable()
                .scaledToFit()
                .frame(height: 72)
                .accessibilityHidden(true)
            Text(vessel.title).textStyle(.headline).foregroundStyle(Palette.ink)
            Text("\(vessel.rawValue) ml").textStyle(.callout).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.elevated))
        .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
    }

    private func addCustom() {
        guard customValid, let custom else { return }
        commit(Double(custom))
    }

    private func commit(_ ml: Double) {
        customFocused = false
        add(ml)
        dismiss()
    }
}

/// Automatic (35 ml per kg) or a goal set by hand. Training days add 500 ml either way.
struct WaterGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var goalOverride: Double
    let automaticMl: Double
    let isTrainingDay: Bool

    @State private var isAutomatic = true
    @State private var manual = 2_500

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text("Daily goal").textStyle(.title)
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                Numeral(value: Hydration.litresValue(isAutomatic ? automaticMl : Double(manual)), unit: "L", style: .numeralHero)
                if isTrainingDay {
                    Label("+0.5 L today for training", systemImage: "figure.strengthtraining.traditional")
                        .textStyle(.callout)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Toggle("From body weight", isOn: $isAutomatic)
                    .textStyle(.body)
                    .accessibilityIdentifier("water.goal.auto")
                if !isAutomatic {
                    Picker("Goal", selection: $manual) {
                        ForEach(WaterGoal.manualChoices, id: \.self) { value in
                            Text(Hydration.litres(Double(value))).tag(value)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxHeight: 140)
                }
                PrimaryButton(title: "Save") {
                    goalOverride = isAutomatic ? 0 : Double(manual)
                    dismiss()
                }
                .accessibilityIdentifier("water.goal.save")
            }
            .padding(Space.gutter)
        }
        .onAppear {
            isAutomatic = goalOverride <= 0
            let start = goalOverride > 0 ? goalOverride : automaticMl
            manual = WaterGoal.manualChoices.min { abs(Double($0) - start) < abs(Double($1) - start) } ?? 2_500
        }
    }
}
