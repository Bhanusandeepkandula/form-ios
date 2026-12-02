import Foundation

/// When the AI's estimate and the food database disagree, the person picks one. `swapAfter` AI
/// picks in a row for the same food make the AI's value (the average of those picks) that food's
/// number for this person: "your value". A database pick in between starts the count again, and
/// `reset` goes back to the database. Kept on the phone only; the bundled database never changes.
public struct FoodValueMemory: Codable, Sendable, Equatable {
    public static let swapAfter = 3

    /// Per 100 g. Carbs and fat are nil when the pick didn't give them (photo scans).
    public struct Value: Codable, Sendable, Equatable {
        public var kcal: Double
        public var protein: Double?
        public var carbs: Double?
        public var fat: Double?

        public init(kcal: Double, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil) {
            self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        }

        public init(_ n: Nutrients) { self.init(kcal: n.kcal, protein: n.proteinG, carbs: n.carbsG, fat: n.fatG) }

        /// `base` (per 100 g or any amount) with this value in place of `reference`, the database's
        /// per 100 g. Anything this value or the database doesn't give stays as it was.
        public func applied(to base: Nutrients, reference: Value) -> Nutrients {
            func factor(_ mine: Double?, _ theirs: Double?) -> Double {
                guard let mine, let theirs, theirs > 0 else { return 1 }
                return mine / theirs
            }
            var out = base
            out.kcal = (base.kcal * factor(kcal, reference.kcal)).rounded()
            out.proteinG = base.proteinG * factor(protein, reference.protein)
            out.carbsG = base.carbsG * factor(carbs, reference.carbs)
            out.fatG = base.fatG * factor(fat, reference.fat)
            return out
        }

        /// The value for `grams`, with anything missing taken from `fallback` (per 100 g).
        public func nutrients(grams: Double, fallback: Nutrients? = nil) -> Nutrients {
            let f = max(grams, 0) / 100
            return Nutrients(kcal: (kcal * f).rounded(), proteinG: (protein ?? fallback?.proteinG ?? 0) * f,
                             carbsG: (carbs ?? fallback?.carbsG ?? 0) * f, fatG: (fat ?? fallback?.fatG ?? 0) * f)
        }
    }

    public struct Entry: Codable, Sendable, Equatable {
        /// AI picks in a row, newest last.
        public var picks: [Value] = []
        public var yours: Value?
        /// The database value the picks were compared with.
        public var database: Value?
    }

    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    public static func key(_ kind: MealDatabaseMatch.Kind) -> String {
        switch kind {
        case .food(let id): "food:\(id)"
        case .recipe(let id): "recipe:\(id)"
        }
    }

    public func entry(_ key: String) -> Entry? { entries[key] }
    public func yours(_ key: String) -> Value? { entries[key]?.yours }

    /// Records one choice. Returns true when this pick just swapped the food to a new value.
    @discardableResult
    public mutating func record(_ key: String, pickedAI: Bool, ai: Value, database: Value) -> Bool {
        var entry = entries[key] ?? Entry()
        entry.database = database
        guard pickedAI, ai.kcal > 0, ai.kcal <= 902 else {
            entry.picks = []
            entries[key] = entry
            return false
        }
        entry.picks = Array((entry.picks + [ai]).suffix(Self.swapAfter))
        var swapped = false
        if entry.picks.count == Self.swapAfter {
            let next = Self.average(entry.picks)
            swapped = next != entry.yours
            entry.yours = next
        }
        entries[key] = entry
        return swapped
    }

    /// The person typed their own value: it is used at once, with no count of picks.
    public mutating func set(_ key: String, yours: Value, database: Value) {
        guard yours.kcal >= 0, yours.kcal <= 902 else { return }
        entries[key] = Entry(picks: [], yours: yours, database: database)
    }

    /// Back to the database value.
    public mutating func reset(_ key: String) { entries[key] = nil }

    static func average(_ values: [Value]) -> Value {
        func mean(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : (xs.reduce(0, +) / Double(xs.count) * 10).rounded() / 10 }
        return Value(kcal: mean(values.map(\.kcal)) ?? 0, protein: mean(values.compactMap(\.protein)),
                     carbs: mean(values.compactMap(\.carbs)), fat: mean(values.compactMap(\.fat)))
    }
}
