import SwiftUI
import FormCore

/// Destinations inside the Nutrition tab.
enum NutritionRoute: Hashable {
    case recipes
    case recipe(String)
    case plan
    case groceries
    case pantry
    case prep
}

/// A tappable row inside a panel: title, one quiet detail line, chevron.
struct NutritionNavRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                if let detail {
                    Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2)
                }
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.minTouch)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Hairline divider that matches the surface.
struct NutritionDivider: View {
    @Environment(\.surfaceTone) private var tone
    var body: some View { Rectangle().fill(tone.hairline).frame(height: 1) }
}

/// Energy and macros for a portion, with where the numbers came from.
struct NutrientPreview: View {
    @Environment(\.surfaceTone) private var tone
    let nutrients: Nutrients
    var kcalRange: ValueRange? = nil
    var provenance: Provenance = .estimated
    var sourceLine: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                if let kcalRange {
                    Numeral(value: Format.range(kcalRange.lower, kcalRange.upper), unit: "kcal", style: .numeralLarge)
                } else {
                    Numeral(value: Format.number(nutrients.kcal), unit: "kcal", style: .numeralLarge)
                        .animation(Motion.number, value: nutrients.kcal)
                }
                Spacer()
                ProvenanceTag(provenance: provenance)
            }
            HStack(alignment: .top, spacing: Space.s) {
                macro("Protein", nutrients.proteinG, "g")
                macro("Carbs", nutrients.carbsG, "g")
                macro("Fat", nutrients.fatG, "g")
            }
            HStack(alignment: .top, spacing: Space.s) {
                macro("Fibre", nutrients.fiberG, "g")
                macro("Sugars", nutrients.sugarsG, "g")
                macro("Sodium", nutrients.sodiumMg, "mg")
            }
            Text("Saturated fat \(Format.number(nutrients.saturatedFatG, decimals: 1)) g")
                .textStyle(.footnote).foregroundStyle(tone.ink2)
            if let sourceLine {
                Text(sourceLine).textStyle(.footnote).foregroundStyle(tone.ink3)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ label: String, _ value: Double, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Numeral(value: Format.number(value), unit: unit, style: .numeralMedium)
                .animation(Motion.number, value: value)
            Text(label).textStyle(.footnote).foregroundStyle(tone.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label and value on one line.
struct NutritionValueRow: View {
    @Environment(\.surfaceTone) private var tone
    let label: String
    let value: String
    var isAttention = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).textStyle(.body).foregroundStyle(tone.ink)
            Spacer(minLength: Space.s)
            Text(value)
                .textStyle(TextStyle(textStyle: .body, weight: .semibold, design: .rounded, monospacedDigits: true))
                .foregroundStyle(isAttention ? tone.attention : tone.ink)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .combine)
    }
}

/// Grams and servings stepper with a typed field. Values stay positive.
struct NutritionAmountField: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    @Binding var value: Double
    var step: Double = 10
    var range: ClosedRange<Double> = 1...3000
    var unit = "g"
    var decimals = 0

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: title)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField(title, value: $value, format: .number.precision(.fractionLength(0...decimals)))
                        .keyboardType(decimals > 0 ? .decimalPad : .numberPad)
                        .textStyle(.numeralMedium)
                        .foregroundStyle(tone.ink)
                        .fixedSize()
                        .accessibilityLabel(title)
                    Text(unit).textStyle(.callout).foregroundStyle(tone.ink2)
                }
            }
            Spacer()
            Stepper(title, value: $value, in: range, step: step)
                .labelsHidden()
                .accessibilityLabel(title)
        }
        .onChange(of: value) { _, newValue in
            if newValue < range.lowerBound { value = range.lowerBound }
            if newValue > range.upperBound { value = range.upperBound }
        }
    }
}
