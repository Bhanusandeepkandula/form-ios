import SwiftUI
import FormCore

// Pieces of the "Log meal" sheet: slot chips, result rows, unit chips, the quantity stepper
// and the live portion preview.

extension MealSlot {
    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .snack: "carrot.fill"
        case .dinner: "moon.stars.fill"
        }
    }
}

extension PortionMeasure.Kind {
    var symbol: String {
        switch self {
        case .serving: "fork.knife"
        case .katori: "circle.bottomhalf.filled"
        case .cup: "mug.fill"
        case .piece: "number"
        case .roti: "circle.fill"
        case .glass: "drop.fill"
        case .handful: "hand.raised.fill"
        case .tbsp: "drop.fill"
        case .tsp: "drop"
        case .grams, .cookedGrams: "scalemass.fill"
        }
    }
}

/// Breakfast, lunch, snack, dinner as four chips. Colours follow the surface.
struct MealSlotPicker: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var selection: MealSlot
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.xs) { chips }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.xs), GridItem(.flexible(), spacing: Space.xs)],
                      spacing: Space.xs) { chips }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Meal")
    }

    @ViewBuilder
    private var chips: some View {
        ForEach(MealSlot.allCases, id: \.self) { slot in
            chip(slot)
        }
    }

    private func chip(_ slot: MealSlot) -> some View {
        let isSelected = selection == slot
        return Button {
            Haptics.selection()
            withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { selection = slot }
        } label: {
            VStack(spacing: Space.xxs) {
                Image(systemName: slot.symbol)
                    .font(compact ? .body.weight(.semibold) : .title2.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.bounce, value: isSelected)
                    .frame(height: compact ? 22 : 30)
                Text(slot.title).textStyle(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? tone.onAccent : tone.ink)
            .frame(maxWidth: .infinity, minHeight: compact ? 52 : 76)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                .fill(isSelected ? tone.accent : tone.unselected))
            .contentShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("logMeal.slot.\(slot.rawValue)")
    }
}

/// A search result: dish art (or a food symbol), name, kcal and protein for a typical portion.
struct LogItemRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var art: FoodArtCategory? = nil
    var symbol: String? = nil
    let kcal: Double?
    let proteinG: Double?
    var portion: String? = nil
    var isFavourite = false
    var showsChevron = true
    /// How many times it has been logged; shown from 2 ("4× logged").
    var timesLogged = 0

    var body: some View {
        HStack(spacing: Space.s) {
            if let symbol, art == nil {
                SymbolTile(symbol: symbol, size: 44)
            } else {
                FoodArt(category: art, size: 48)
            }
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.xxs) {
                    Text(title).textStyle(.headline).foregroundStyle(tone.ink).lineLimit(2)
                    if isFavourite {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(tone.attention)
                            .accessibilityLabel("Favourite")
                    }
                }
                Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: Space.xs)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tone.ink3)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var detail: String {
        var parts: [String] = []
        if let portion { parts.append(portion) }
        parts.append(kcal.map { "\(Format.number($0)) kcal" } ?? "No estimate")
        if let proteinG { parts.append("\(Format.number(proteinG)) g protein") }
        if timesLogged >= 2 { parts.append("\(timesLogged)× logged") }
        return parts.joined(separator: " · ")
    }
}

/// Household measures as chips (katori, cup, roti, tbsp, g).
struct UnitChips: View {
    @Environment(\.surfaceTone) private var tone
    let measures: [PortionMeasure]
    @Binding var selection: PortionMeasure.Kind

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(measures) { measure in
                    chip(measure)
                }
            }
            // Chips scroll to the screen edges instead of clipping at the gutter.
            .padding(.horizontal, Space.gutter)
        }
        .padding(.horizontal, -Space.gutter)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("portion.unit")
    }

    private func chip(_ m: PortionMeasure) -> some View {
        let isSelected = selection == m.kind
        return Button {
            Haptics.selection()
            withAnimation(Motion.tap) { selection = m.kind }
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: m.kind.symbol).symbolRenderingMode(.hierarchical)
                Text(m.title).textStyle(.subheadline)
            }
            .foregroundStyle(isSelected ? tone.onAccent : tone.ink)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(isSelected ? tone.accent : tone.unselected))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.detail.map { "\(m.title), \($0)" } ?? m.title)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("portion.unit.\(m.kind.rawValue)")
    }
}

/// Big minus and plus around a large rolling number. VoiceOver swipes up and down to adjust.
/// Tapping the number types an amount, sums included ("120+35").
struct QuantityStepper: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var value: Double
    let step: Double
    let range: ClosedRange<Double>
    let unit: String
    @State private var typing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.m) {
            button("minus", label: "Less", id: "portion.less", delta: -step)
                .disabled(value <= range.lowerBound)
            VStack(spacing: 0) {
                if typing {
                    TextField(MealLogging.quantityText(value), text: $typed)
                        .textStyle(.numeralHero)
                        .foregroundStyle(tone.ink)
                        .multilineTextAlignment(.center)
                        .keyboardType(.numbersAndPunctuation)
                        .submitLabel(.done)
                        .focused($focused)
                        .onAppear { focused = true }
                        .onSubmit(commit)
                        .onChange(of: focused) { _, on in if !on { commit() } }
                        .accessibilityIdentifier("portion.quantityField")
                } else {
                    Text(MealLogging.quantityText(value))
                        .textStyle(.numeralHero)
                        .foregroundStyle(tone.ink)
                        .contentTransition(.numericText(value: value))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                Text(typing ? "Type an amount, sums like 120+35 work" : unit)
                    .textStyle(.subheadline).foregroundStyle(tone.ink2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !typing else { return }
                Haptics.tap()
                typed = ""
                typing = true
            }
            .accessibilityElement(children: typing ? .contain : .ignore)
            .accessibilityLabel("Amount")
            .accessibilityValue("\(MealLogging.quantityText(value)) \(unit)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(step)
                case .decrement: change(-step)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("portion.quantity")
            button("plus", label: "More", id: "portion.more", delta: step)
                .disabled(value >= range.upperBound)
        }
    }

    private func button(_ symbol: String, label: String, id: String, delta: Double) -> some View {
        Button { change(delta) } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .foregroundStyle(tone.onAccent)
                .frame(width: 60, height: 60)
                .background(Circle().fill(tone.accent))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// The typed amount, kept inside the range; anything that isn't a number leaves the value.
    private func commit() {
        guard typing else { return }
        typing = false
        guard let amount = AmountExpression.evaluate(typed) else { return }
        Haptics.selection()
        withAnimation(Motion.number) { value = min(max(amount, range.lowerBound), range.upperBound) }
    }

    /// One selection tick per step, also while a button repeats.
    private func change(_ delta: Double) {
        Haptics.selection()
        withAnimation(Motion.number) { value = MealLogging.step(value, by: delta, in: range) }
    }
}

/// This portion against the day: a ring for energy (today so far, then this portion) and bars
/// for protein, carbs and fat. Without a target the ring is left out, never drawn empty.
struct PortionPreview: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let kcal: Double
    let proteinG: Double
    /// Full macros when known; planned meals only carry energy and protein.
    var macros: Nutrients? = nil
    /// Eaten today before this portion.
    var eatenBefore: Double = 0
    var target: Double? = nil

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            ring
            VStack(alignment: .leading, spacing: Space.s) {
                if let macros {
                    MacroBars(nutrients: macros)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Protein").textStyle(.subheadline).foregroundStyle(tone.ink2)
                        Spacer()
                        Text("\(Format.number(proteinG)) g").textStyle(.headline).foregroundStyle(tone.ink)
                            .monospacedDigit().contentTransition(.numericText(value: proteinG))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: kcal)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    @ViewBuilder
    private var ring: some View {
        let size: CGFloat = 116
        ZStack {
            if let target, target > 0 {
                let start = min(eatenBefore / target, 1)
                let end = min((eatenBefore + kcal) / target, 1)
                Circle().stroke(tone.track, lineWidth: 12)
                Circle().trim(from: 0, to: start)
                    .stroke(tone.accent.opacity(0.35), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle().trim(from: start, to: max(end, start))
                    .stroke(tone.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(Format.number(kcal)).textStyle(.numeralMedium).foregroundStyle(tone.ink)
                    .contentTransition(.numericText(value: kcal))
                Text("kcal").textStyle(.caption).foregroundStyle(tone.ink2)
            }
        }
        .frame(width: size, height: size)
    }

    private var summary: String {
        var s = "\(Format.number(kcal)) kilocalories, \(Format.number(proteinG)) grams protein"
        if let macros { s += ", \(Format.number(macros.carbsG)) grams carbs, \(Format.number(macros.fatG)) grams fat" }
        if let target, target > 0 {
            s += ". Today \(Format.number(eatenBefore + kcal)) of \(Format.number(target))"
        }
        return s
    }
}

/// One of the big portion choices: the dish drawn at the helping's size, its name and amount.
struct PortionPresetTile: View {
    @Environment(\.surfaceTone) private var tone
    let preset: FoodPortionPreset
    let art: FoodArtCategory?
    let amount: String
    let kcal: Double?
    let isSelected: Bool
    let select: @MainActor () -> Void

    private var scale: CGFloat {
        switch preset.size {
        case .small: 0.62
        case .regular: 0.8
        case .large: 0.96
        case .double: 0.7
        }
    }

    var body: some View {
        Button {
            Haptics.selection()
            select()
        } label: {
            VStack(spacing: Space.xs) {
                ZStack {
                    if preset.size == .double {
                        FoodArt(category: art, size: 76 * scale, backdrop: false).offset(x: -12, y: -6)
                        FoodArt(category: art, size: 76 * scale, backdrop: false).offset(x: 12, y: 6)
                    } else {
                        FoodArt(category: art, size: 76 * scale, backdrop: false)
                    }
                }
                .frame(height: 80)
                Text(preset.size.title).textStyle(.headline)
                Text(amount).textStyle(.footnote).foregroundStyle(isSelected ? tone.onAccent : tone.ink2)
                    .lineLimit(1).minimumScaleFactor(0.8)
                if let kcal {
                    Text("\(Format.number(kcal)) kcal").textStyle(.footnote).monospacedDigit()
                        .foregroundStyle(isSelected ? tone.onAccent : tone.ink2)
                }
            }
            .foregroundStyle(isSelected ? tone.onAccent : tone.ink)
            .padding(Space.s)
            .frame(maxWidth: .infinity, minHeight: 168)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .fill(isSelected ? tone.accent : tone.unselected))
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.size.title), \(amount)\(kcal.map { ", \(Format.number($0)) kilocalories" } ?? "")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("portion.preset.\(preset.size.rawValue)")
    }
}
