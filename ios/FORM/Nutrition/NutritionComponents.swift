import SwiftUI
import UIKit
import FormCore

/// Inner Food screens. Each opens as a bottom sheet from the Food page.
enum NutritionSheet: Identifiable, Hashable {
    case recipes
    case recipe(String)
    case plan
    case groceries
    case pantry
    case prep
    case restaurant
    /// The log sheet, optionally opened on a planned meal.
    case log(plannedID: UUID?)
    case scan

    var id: String {
        switch self {
        case .recipe(let id): "recipe-\(id)"
        case .recipes: "recipes"
        case .plan: "plan"
        case .groceries: "groceries"
        case .pantry: "pantry"
        case .prep: "prep"
        case .restaurant: "restaurant"
        case .log(let id): "log-\(id?.uuidString ?? "new")"
        case .scan: "scan"
        }
    }
}

extension View {
    /// Bottom sheet on the theme canvas for the deeper kitchen screens (recipes, plan, groceries).
    /// Logging sheets use `formSheetStyle()` (white) instead.
    /// Canvas controls must set their own tint: panelAccent stays ambient for alerts and menus.
    func canvasSheet(_ detents: Set<PresentationDetent> = [.large]) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(Radius.sheet)
            .presentationBackground(Palette.canvas)
            .presentationContentInteraction(.scrolls)
            .tint(Palette.panelAccent)
    }
}

/// Navigation bar and a close button for a screen shown as a sheet.
struct SheetStack<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .canvasNavigationBar()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            Haptics.tap()
                            dismiss()
                        } label: { Image(systemName: "xmark") }
                            .canvasBarButton()
                            .accessibilityLabel("Close")
                            .accessibilityIdentifier("sheet.close")
                    }
                }
        }
    }
}

// MARK: - Food art

extension FoodArtCategory {
    /// Soft backdrop tint that matches the dish.
    var tint: Color {
        switch self {
        case .rice, .dal, .oats, .roti, .khichdi, .pongal, .upma, .poha, .paratha, .chapatiCurry, .biryani, .banana: Color(hex: 0xF2B63C)
        case .curry, .chicken, .fish, .sambar, .rajma, .chole, .soup, .pizza, .pasta, .burger, .apple: Color(hex: 0xE2532A)
        case .egg, .dosa, .vada, .sweets, .chai, .coffee, .nuts, .noodles, .sandwich: Color(hex: 0xF2A93B)
        case .idli, .greens, .salad: Color(hex: 0x43A047)
        case .curd, .milk, .yogurtBowl, .proteinShake: Color(hex: 0xD59E5E)
        case .snack, .fruit, .paneer: Color(hex: 0x8CC152)
        case .smoothie: Color(hex: 0xFF5FA2)
        }
    }
}

/// Flat dish illustration, optionally on a soft tinted circle. Illustrative only. Falls back to an SF Symbol.
struct FoodArt: View {
    @Environment(\.surfaceTone) private var tone
    let category: FoodArtCategory?
    var size: CGFloat = 120
    var backdrop = true

    init(category: FoodArtCategory?, size: CGFloat = 120, backdrop: Bool = true) {
        self.category = category
        self.size = size
        self.backdrop = backdrop
    }

    init(recipe: Recipe, size: CGFloat = 120, backdrop: Bool = true) {
        self.init(category: FoodArtCategory.category(for: recipe), size: size, backdrop: backdrop)
    }

    private var tint: Color { category?.tint ?? tone.accent }

    var body: some View {
        ZStack {
            if backdrop {
                Circle().fill(tone == .panel ? tint.opacity(0.14) : Palette.onCanvas.opacity(0.12))
            }
            if let category {
                Image(category.assetName)
                    .resizable()
                    .scaledToFit()
                    .padding(backdrop ? size * 0.07 : 0)
            } else {
                Image(systemName: "fork.knife")
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tone == .panel ? tint : tone.ink)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A logging-state illustration (`Logging/scan-plate`, `meal-logged`, `empty-plate`...) with a
/// symbol stand-in until the art is bundled.
struct LoggingArt: View {
    @Environment(\.surfaceTone) private var tone
    let name: String
    let symbol: String
    var size: CGFloat = 120

    var body: some View {
        Group {
            if UIImage(named: "Logging/\(name)") != nil {
                Image("Logging/\(name)").resizable().scaledToFit()
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tone.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Circle().fill(tone.unselected))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// White scrolling step inside a logging sheet: panel tone, gutter, keyboard dismissal.
struct FoodStepScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) { content }
                .padding(.horizontal, Space.gutter)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .readableWidth()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .dismissesKeyboardOnTap()
        .tone(.panel)
        .background(Palette.surface)
    }
}

/// Step dots and the step's question: "What did you eat?", "How much?", "Look right?".
struct FoodStepHeader: View {
    @Environment(\.surfaceTone) private var tone
    let step: Int
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            StepCapsules(current: step, total: 3)
            Text(title).textStyle(.largeTitle).foregroundStyle(tone.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Marks art as illustrative, never a photo of the meal.
struct IllustrationTag: View {
    var body: some View {
        Label("Illustration", systemImage: "paintbrush.pointed.fill")
            .labelStyle(.titleAndIcon)
            .textStyle(.caption)
            .foregroundStyle(Palette.onCanvas)
            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
            .background(Capsule().fill(Palette.onVolt.opacity(0.35)))
            .accessibilityLabel("Illustration, not a photo")
    }
}

/// Symbol and short value in a capsule ("420 kcal", "32 g", "25 min").
struct MetaChip: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let text: String
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: Space.xxs) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint ?? tone.accent)
            Text(text).textStyle(.caption).foregroundStyle(tone.ink)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
        .background(Capsule().fill(tone.unselected))
    }
}

extension FoodCategory {
    var symbol: String {
        switch self {
        case .protein: "fork.knife"
        case .grain: "laurel.leading"
        case .legume: "circle.grid.2x2.fill"
        case .dairy: "cup.and.saucer.fill"
        case .vegetable: "carrot.fill"
        case .fruit: "basket.fill"
        case .fat: "drop.fill"
        case .nutSeed: "leaf.fill"
        case .spice: "flame.fill"
        }
    }
}

// MARK: - Rows

/// A tappable row inside a panel: title, one quiet detail line, chevron.
struct NutritionNavRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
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
            if let sourceLine {
                Text(sourceLine).textStyle(.footnote).foregroundStyle(tone.ink3)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ label: String, _ value: Double, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: Format.number(value), unit: unit, style: .numeralMedium)
                .animation(Motion.number, value: value)
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Protein, carbs and fat as bars sized by their share of the energy.
struct MacroBars: View {
    @Environment(\.surfaceTone) private var tone
    let nutrients: Nutrients
    // Label and value columns grow with Dynamic Type so "Protein" and "120 g" never truncate.
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .headline) private var valueWidth: CGFloat = 56

    private struct Row: Identifiable {
        let label: String
        let grams: Double
        let share: Double
        let color: Color
        var id: String { label }
    }

    private var rows: [Row] {
        let p = nutrients.proteinG * 4, c = nutrients.carbsG * 4, f = nutrients.fatG * 9
        let total = max(p + c + f, 1)
        return [Row(label: "Protein", grams: nutrients.proteinG, share: p / total, color: tone == .canvas ? Palette.seriesProtein : Color(hex: 0xD9622B)),
                Row(label: "Carbs", grams: nutrients.carbsG, share: c / total, color: tone.accent),
                Row(label: "Fat", grams: nutrients.fatG, share: f / total, color: tone == .canvas ? Palette.seriesMove : Palette.success)]
    }

    var body: some View {
        VStack(spacing: Space.s) {
            ForEach(rows) { row in
                let label = row.label, grams = row.grams, share = row.share, color = row.color
                HStack(spacing: Space.s) {
                    Text(label).textStyle(.subheadline).foregroundStyle(tone.ink2).frame(width: labelWidth, alignment: .leading)
                    GeometryReader { geo in
                        Capsule().fill(tone.track)
                            .overlay(alignment: .leading) {
                                Capsule().fill(color).frame(width: max(6, geo.size.width * share))
                            }
                    }
                    .frame(height: 8)
                    Text("\(Format.number(grams)) g").textStyle(.headline).foregroundStyle(tone.ink)
                        .monospacedDigit().frame(width: valueWidth, alignment: .trailing)
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label) \(Format.number(grams)) grams, \(Format.number(share * 100)) percent of energy")
            }
        }
        .animation(Motion.fill, value: nutrients.proteinG)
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
                .textStyle(.headline)
                .monospacedDigit()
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
            VStack(alignment: .leading, spacing: Space.xxs) {
                FieldLabel(text: title)
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                    TextField(title, value: $value, format: .number.precision(.fractionLength(0...decimals)))
                        .keyboardType(decimals > 0 ? .decimalPad : .numberPad)
                        .textStyle(.numeralMedium)
                        .foregroundStyle(tone.ink)
                        .fixedSize()
                        .accessibilityLabel(title)
                    Text(unit).textStyle(.subheadline).foregroundStyle(tone.ink2)
                }
            }
            Spacer()
            // The haptic plays for stepper taps only, not for typing or a sheet setting its start value.
            Stepper(title, value: Binding(get: { value }, set: { newValue in
                Haptics.selection()
                value = newValue
            }), in: range, step: step)
                .labelsHidden()
                .readableSystemControls()
                .accessibilityLabel(title)
        }
        .onChange(of: value) { _, newValue in
            if newValue < range.lowerBound { value = range.lowerBound }
            if newValue > range.upperBound { value = range.upperBound }
        }
    }
}

/// Search capsule for the kitchen sheets (pantry, eating out), with dictation at its trailing
/// edge. Return or a scroll ends editing; the clear button empties the query and keeps the keyboard up.
struct NutritionSearchField: View {
    @Environment(\.surfaceTone) private var tone
    let prompt: String
    @Binding var text: String
    let accessibilityID: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(tone.ink2)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(tone.ink2))
                .textStyle(.body)
                .foregroundStyle(tone.ink)
                .tint(tone.ink)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { focused = false }
                .accessibilityIdentifier(accessibilityID)
            if text.isEmpty {
                VoiceInputButton(text: $text)
            } else {
                Button {
                    Haptics.tap()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(tone.ink2)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, Space.m)
        .frame(minHeight: Size.pill + 4)
        .background(Capsule().fill(tone.unselected))
        .contentShape(Capsule())
        .onTapGesture { focused = true }
    }
}
