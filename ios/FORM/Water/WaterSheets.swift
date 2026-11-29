import SwiftUI
import FormCore

/// Any amount from 50 ml to 2 L on a wheel, in 50 ml steps.
struct CustomWaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let add: @MainActor (Double) -> Void

    @State private var ml = 300
    private static let choices: [Int] = Array(stride(from: Int(Hydration.entryRangeMl.lowerBound),
                                                      through: Int(Hydration.entryRangeMl.upperBound), by: 50))

    var body: some View {
        VStack(spacing: Space.m) {
            HStack {
                Text("Custom").textStyle(.title)
                Spacer()
                GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                    .accessibilityIdentifier("sheet.close")
            }
            HStack(spacing: Space.s) {
                SymbolTile(symbol: WaterSymbol.forMl(Double(ml)), tint: WaterTint.fill, size: 44)
                    .contentTransition(.symbolEffect(.replace))
                Numeral(value: Format.number(Double(ml)), unit: "ml", style: .numeralLarge)
                Spacer(minLength: 0)
            }
            Picker("Amount", selection: $ml) {
                ForEach(Self.choices, id: \.self) { value in
                    Text("\(value) ml").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxHeight: 160)
            .accessibilityIdentifier("water.custom.picker")
            PrimaryButton(title: "Add") {
                add(Double(ml))
                dismiss()
            }
            .accessibilityIdentifier("water.custom.add")
        }
        .padding(Space.gutter)
        .frame(maxHeight: .infinity, alignment: .top)
        .tone(.canvas)
        .background(Palette.canvas)
        .sensoryFeedback(.selection, trigger: ml)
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
                    .foregroundStyle(Palette.onCanvas.opacity(0.8))
            }
            Toggle("From body weight", isOn: $isAutomatic)
                .textStyle(.body)
                .tint(Palette.volt)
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
        .frame(maxHeight: .infinity, alignment: .top)
        .tone(.canvas)
        .background(Palette.canvas)
        .onAppear {
            isAutomatic = goalOverride <= 0
            let start = goalOverride > 0 ? goalOverride : automaticMl
            manual = WaterGoal.manualChoices.min { abs(Double($0) - start) < abs(Double($1) - start) } ?? 2_500
        }
    }
}
