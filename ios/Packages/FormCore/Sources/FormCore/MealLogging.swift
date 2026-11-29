import Foundation

/// Pure rules behind the "Log meal" flow: which slot to start on, where a new log goes on the
/// day, household portions (katori, cup, roti…) and their nutrients, and what the day looks
/// like once the portion is logged. The app only stores and draws the results.
public enum MealLogging {
    // MARK: Slot

    /// Breakfast from 4 am, lunch from 11, a snack from 4 pm and dinner from 6 pm until 4 am.
    public static func defaultSlot(hour: Int) -> MealSlot {
        switch hour {
        case 4..<11: .breakfast
        case 11..<16: .lunch
        case 16..<18: .snack
        default: .dinner
        }
    }

    public static func defaultSlot(for date: Date, calendar: Calendar = .current) -> MealSlot {
        defaultSlot(hour: calendar.component(.hour, from: date))
    }

    /// `MealLog.slot` stores `MealSlot.order`. Values outside 0...3 (older logs) have no slot.
    public static func slot(order: Int) -> MealSlot? {
        MealSlot.allCases.indices.contains(order) ? MealSlot.allCases[order] : nil
    }

    // MARK: Placement

    /// One stored meal on the day, as far as placement cares.
    public struct DayMeal: Sendable, Equatable {
        public var id: UUID
        public var slot: Int
        public var status: MealEntry.Status

        public init(id: UUID, slot: Int, status: MealEntry.Status) {
            self.id = id
            self.slot = slot
            self.status = status
        }
    }

    public enum Placement: Sendable, Equatable {
        /// The slot's planned meal becomes what was eaten (the week plan keeps the original).
        case replacePlanned(UUID)
        /// A new row in the slot.
        case insert(slot: Int)
    }

    /// The still-planned meal for a slot, if any.
    public static func planned(for slot: MealSlot, in meals: [DayMeal]) -> UUID? {
        meals.first { $0.slot == slot.order && $0.status == .planned }?.id
    }

    /// Logging into a slot that still has a plan records what was eaten in its place, so the
    /// plan stops showing as next and nothing is counted twice. Otherwise it adds a row.
    public static func placement(for slot: MealSlot, in meals: [DayMeal], replacePlanned: Bool = true) -> Placement {
        if replacePlanned, let id = planned(for: slot, in: meals) { return .replacePlanned(id) }
        return .insert(slot: slot.order)
    }

    // MARK: Ledger

    /// The day after logging `added`, with `replacing` (a planned meal) taken off the plan.
    public static func projected(_ entries: [MealEntry], adding added: MealEntry, replacing id: UUID? = nil) -> DayLedger {
        DayLedger(entries: entries.filter { $0.id != id } + [added])
    }

    /// What one log changes on the day.
    public struct LedgerDelta: Sendable, Equatable {
        public var eatenKcal: Double
        public var eatenProteinG: Double
        public var plannedRemainingKcal: Double

        public init(before: DayLedger, after: DayLedger) {
            eatenKcal = after.eatenKcal - before.eatenKcal
            eatenProteinG = after.eatenProteinG - before.eatenProteinG
            plannedRemainingKcal = after.plannedRemainingKcal - before.plannedRemainingKcal
        }
    }

    public static func delta(_ entries: [MealEntry], adding added: MealEntry, replacing id: UUID? = nil) -> LedgerDelta {
        LedgerDelta(before: DayLedger(entries: entries), after: projected(entries, adding: added, replacing: id))
    }

    /// A planned meal eaten in a different amount. Under the plan is partial, at or over it is eaten.
    public static func adjusted(_ planned: MealEntry, portion: Double) -> MealEntry {
        let p = max(0, portion)
        var e = planned
        e.status = p < 1 ? .partial : .eaten
        e.kcal = (planned.kcal * p).rounded()
        e.proteinG = (planned.proteinG * p).rounded()
        if p == 0 { e.status = .skipped; e.kcal = planned.kcal; e.proteinG = planned.proteinG }
        return e
    }

    // MARK: Portions

    /// Steps a quantity and keeps it inside the range, snapped to the step.
    public static func step(_ value: Double, by delta: Double, in range: ClosedRange<Double>) -> Double {
        let snapped = ((value + delta) / abs(delta)).rounded() * abs(delta)
        return min(range.upperBound, max(range.lowerBound, snapped))
    }

    /// "1", "1.5", "0.25".
    public static func quantityText(_ q: Double) -> String {
        if q.rounded() == q { return String(Int(q)) }
        let two = (q * 100).rounded() / 100
        return two.formatted(.number.precision(.fractionLength(0...2)))
    }
}

/// A household measure for one food or dish: a katori of dal, a cup of rice, a roti, a tablespoon of ghee, grams.
public struct PortionMeasure: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case serving, katori, cup, piece, roti, glass, handful, tbsp, tsp, grams, cookedGrams
    }

    public var kind: Kind
    /// Chip title: "Katori", "Cup", "g".
    public var title: String
    /// Plain meaning: "150 g cooked", "1 cup cooked, about 210 g".
    public var detail: String?
    /// Grams for one unit, in `weighed` state. For a recipe serving, the cooked grams (may be 0).
    public var gramsPerUnit: Double
    public var weighed: FoodState
    public var step: Double
    public var range: ClosedRange<Double>
    public var defaultQuantity: Double

    public var id: String { kind.rawValue }
    public var isWeight: Bool { kind == .grams || kind == .cookedGrams }

    public init(kind: Kind, title: String, detail: String? = nil, gramsPerUnit: Double, weighed: FoodState,
                step: Double = 0.5, range: ClosedRange<Double> = 0.5...10, defaultQuantity: Double = 1) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.gramsPerUnit = gramsPerUnit
        self.weighed = weighed
        self.step = step
        self.range = range
        self.defaultQuantity = defaultQuantity
    }

    /// Unit text after a quantity ("1.5 katori", "200 g").
    public func unitText(_ quantity: Double) -> String {
        switch kind {
        case .grams: weighed == .raw ? "g raw" : "g"
        case .cookedGrams: "g cooked"
        case .serving: quantity == 1 ? "serving" : "servings"
        case .roti: quantity == 1 ? "roti" : "rotis"
        case .piece: quantity == 1 ? "piece" : "pieces"
        case .cup: quantity == 1 ? "cup" : "cups"
        case .glass: quantity == 1 ? "glass" : "glasses"
        case .handful: quantity == 1 ? "handful" : "handfuls"
        case .katori: "katori"
        case .tbsp: "tbsp"
        case .tsp: "tsp"
        }
    }

    /// Total grams for a quantity, in `weighed` state.
    public func grams(_ quantity: Double) -> Double { gramsPerUnit * quantity }
}

extension MealLogging {
    /// One katori (small steel bowl) of cooked dal, curry or curd.
    public static let katoriGrams: Double = 150
    /// A tablespoon is three teaspoons.
    static let tbspPerTsp: Double = 3

    /// Measures for a catalog food, most natural first. Grams are always offered.
    public static func measures(for food: Food) -> [PortionMeasure] {
        var out: [PortionMeasure] = []
        if let g = food.servingGrams, g > 0 {
            let label = food.servingLabel ?? "1 serving, \(Int(g.rounded())) g"
            let kind = servingKind(label: label, category: food.category)
            out.append(PortionMeasure(kind: kind, title: title(kind, label: label), detail: label, gramsPerUnit: g,
                                      weighed: food.state))
            if kind == .tsp {
                out.append(PortionMeasure(kind: .tbsp, title: "Tbsp", detail: "\(Int((g * tbspPerTsp).rounded())) g",
                                          gramsPerUnit: g * tbspPerTsp, weighed: food.state))
            }
        }
        let bowlFood = food.category == .legume || (food.category == .dairy && food.state != .raw)
        if bowlFood, !out.contains(where: { $0.kind == .katori }) {
            if food.state == .raw, food.cookedYield != nil {
                out.append(PortionMeasure(kind: .katori, title: "Katori", detail: "150 g cooked", gramsPerUnit: katoriGrams,
                                          weighed: .cooked))
            } else if food.state != .raw {
                out.append(PortionMeasure(kind: .katori, title: "Katori", detail: "150 g", gramsPerUnit: katoriGrams,
                                          weighed: food.state))
            }
        }
        if food.state == .raw, food.cookedYield != nil {
            out.append(PortionMeasure(kind: .cookedGrams, title: "g cooked", gramsPerUnit: 1, weighed: .cooked,
                                      step: 10, range: 10...2000, defaultQuantity: defaultCookedGrams(food)))
        }
        out.append(PortionMeasure(kind: .grams, title: food.state == .raw ? "g raw" : "g", gramsPerUnit: 1,
                                  weighed: food.state, step: food.isSeasoning ? 1 : 10, range: 1...3000,
                                  defaultQuantity: (food.servingGrams ?? 100).rounded()))
        // Keep one chip per kind.
        var seen = Set<PortionMeasure.Kind>()
        return out.filter { seen.insert($0.kind).inserted }
    }

    /// Measures for a recipe: servings, then a katori for bowl dishes, then cooked grams.
    public static func measures(for recipe: Recipe) -> [PortionMeasure] {
        let cooked = recipe.cookedGramsPerServing
        var out = [PortionMeasure(kind: .serving, title: "Serving", detail: recipe.servingLabel, gramsPerUnit: cooked,
                                  weighed: .cooked)]
        guard cooked > 0 else { return out }
        let art = FoodArtCategory.category(for: recipe)
        if [.dal, .curry, .curd, .greens].contains(art) || recipe.role == .side {
            out.append(PortionMeasure(kind: .katori, title: "Katori", detail: "150 g cooked", gramsPerUnit: katoriGrams,
                                      weighed: .cooked))
        }
        if recipe.servingLabel.localizedCaseInsensitiveContains("roti") {
            let count = leadingCount(recipe.servingLabel) ?? 2
            out.append(PortionMeasure(kind: .roti, title: "Roti", detail: "\(Int((cooked / count).rounded())) g cooked",
                                      gramsPerUnit: cooked / count, weighed: .cooked, step: 1, range: 1...12,
                                      defaultQuantity: count))
        }
        out.append(PortionMeasure(kind: .cookedGrams, title: "g cooked", gramsPerUnit: 1, weighed: .cooked, step: 10,
                                  range: 10...2000, defaultQuantity: cooked.rounded()))
        return out
    }

    /// Nutrients for a quantity of a catalog food. nil when a cooked weight has no yield.
    public static func nutrients(_ food: Food, _ measure: PortionMeasure, quantity: Double) -> Nutrients? {
        food.nutrients(grams: measure.grams(quantity), weighed: measure.weighed)
    }

    /// Nutrients for a quantity of a recipe.
    public static func nutrients(_ nutrition: RecipeNutrition, _ measure: PortionMeasure, quantity: Double) -> Nutrients? {
        if measure.kind == .serving { return nutrition.nutrients(servings: quantity) }
        guard nutrition.cookedGramsPerServing > 0 else { return nil }
        return nutrition.nutrients(cookedGrams: measure.grams(quantity))
    }

    static func servingKind(label: String, category: FoodCategory) -> PortionMeasure.Kind {
        let l = label.lowercased()
        if l.contains("teaspoon") || l.contains("tsp") { return .tsp }
        if l.contains("tablespoon") || l.contains("tbsp") { return .tbsp }
        if l.contains("roti") || l.contains("chapati") { return .roti }
        if l.contains("bowl") || l.contains("katori") { return .katori }
        if l.contains("glass") { return .glass }
        if l.contains("cup") { return .cup }
        if l.contains("handful") { return .handful }
        if l.contains("egg") || l.contains("piece") || l.contains("fillet") || l.contains("medium") || l.contains("large") {
            return .piece
        }
        return .serving
    }

    static func title(_ kind: PortionMeasure.Kind, label: String) -> String {
        switch kind {
        case .serving: "Serving"
        case .katori: "Katori"
        case .cup: "Cup"
        case .piece: "Piece"
        case .roti: "Roti"
        case .glass: "Glass"
        case .handful: "Handful"
        case .tbsp: "Tbsp"
        case .tsp: "Tsp"
        case .grams: "g"
        case .cookedGrams: "g cooked"
        }
    }

    private static func defaultCookedGrams(_ food: Food) -> Double {
        guard let g = food.servingGrams, let y = food.cookedYield else { return 150 }
        return (y.cookedGrams(fromRaw: g) / 10).rounded() * 10
    }

    private static func leadingCount(_ label: String) -> Double? {
        let digits = label.prefix { $0.isNumber }
        return Double(digits).flatMap { $0 > 0 ? $0 : nil }
    }
}
