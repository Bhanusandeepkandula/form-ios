import Foundation

/// Daily nutrition totals for the RulerGauge. Planned meals are never counted as eaten;
/// skipped meals keep their plan but add nothing; estimates stay flagged.
public struct MealEntry: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable { case planned, eaten, partial, skipped, replaced }

    public var id: UUID
    public var name: String
    public var status: Status
    public var kcal: Double
    public var proteinG: Double
    public var isEstimate: Bool

    public init(id: UUID = UUID(), name: String, status: Status, kcal: Double, proteinG: Double, isEstimate: Bool = false) {
        self.id = id; self.name = name; self.status = status; self.kcal = kcal; self.proteinG = proteinG; self.isEstimate = isEstimate
    }
}

public struct DayLedger: Codable, Sendable, Equatable {
    public var eatenKcal: Double
    public var estimatedKcal: Double      // portion of eatenKcal that is an estimate
    public var plannedRemainingKcal: Double
    public var eatenProteinG: Double
    public var plannedRemainingProteinG: Double

    public init(entries: [MealEntry]) {
        let consumed = entries.filter { [.eaten, .partial, .replaced].contains($0.status) }
        eatenKcal = consumed.map(\.kcal).reduce(0, +)
        estimatedKcal = consumed.filter(\.isEstimate).map(\.kcal).reduce(0, +)
        eatenProteinG = consumed.map(\.proteinG).reduce(0, +)
        let planned = entries.filter { $0.status == .planned }
        plannedRemainingKcal = planned.map(\.kcal).reduce(0, +)
        plannedRemainingProteinG = planned.map(\.proteinG).reduce(0, +)
    }

    /// Remaining to the *lower* bound of the target — FORM never tells someone to eat to zero.
    public func remaining(to target: ValueRange) -> ValueRange {
        ValueRange(max(0, target.lower - eatenKcal), max(0, target.upper - eatenKcal))
    }
}
