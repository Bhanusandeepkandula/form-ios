import SwiftUI
import FormCore

// Today landing pieces: the ring hero, the next-meal card and the meal action sheet.

/// Energy, protein and steps as rings with a legend beside them. Falls back to a stacked
/// layout when Dynamic Type makes the row too wide.
struct TodayRingHero: View {
    let ledger: DayLedger
    let calorieTarget: ValueRange?
    let proteinTarget: ValueRange?
    let stepsToday: Double?
    var stepGoal: Double = DailyInsights.defaultStepGoal
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 170
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rings: [RingStack.Ring] {
        [
            .init(id: "energy", progress: fraction(ledger.eatenKcal, of: calorieTarget?.lower), color: Palette.seriesEnergy),
            .init(id: "protein", progress: fraction(ledger.eatenProteinG, of: proteinTarget?.lower), color: Palette.seriesProtein),
            .init(id: "steps", progress: fraction(stepsToday ?? 0, of: stepGoal), color: Palette.seriesMove),
        ]
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) {
                ring
                legend
            }
            VStack(alignment: .leading, spacing: Space.m) {
                ring
                legend
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private var ring: some View {
        RingStack(rings: rings, lineWidth: 16, gap: 4)
            .frame(width: min(ringSize, 220), height: min(ringSize, 220))
            // A log made in the sheet fills the rings as soon as it closes.
            .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: ledger.eatenKcal)
            .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: ledger.eatenProteinG)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            RingLegendRow(color: Palette.seriesEnergy, label: "Energy, kcal", value: Format.number(ledger.eatenKcal),
                          target: calorieTarget.map { compactRange($0) } ?? "—")
            RingLegendRow(color: Palette.seriesProtein, label: "Protein, g", value: Format.number(ledger.eatenProteinG),
                          target: proteinTarget.map { Format.range($0.lower, $0.upper) } ?? "—")
            RingLegendRow(color: Palette.seriesMove, label: "Steps", value: stepsToday.map { Format.number($0) } ?? "—",
                          target: Format.compact(stepGoal))
            if ledger.estimatedKcal > 0 {
                ProvenanceTag(provenance: .estimated)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .animation(Motion.number, value: ledger.eatenKcal)
    }

    private func fraction(_ value: Double, of target: Double?) -> Double {
        guard let target, target > 0 else { return 0 }
        return value / target
    }

    private func compactRange(_ range: ValueRange) -> String {
        "\(Format.compact(range.lower))–\(Format.compact(range.upper))"
    }

    private var summary: String {
        var parts = ["Energy \(Format.number(ledger.eatenKcal)) kcal"]
        if let calorieTarget { parts[0] += " of \(Format.number(calorieTarget.lower)) to \(Format.number(calorieTarget.upper))" }
        var protein = "protein \(Format.number(ledger.eatenProteinG)) grams"
        if let proteinTarget { protein += " of \(Format.number(proteinTarget.lower)) to \(Format.number(proteinTarget.upper))" }
        parts.append(protein)
        parts.append(stepsToday.map { "steps \(Format.number($0)) of \(Format.number(stepGoal))" } ?? "steps missing")
        if ledger.estimatedKcal > 0 { parts.append("includes estimates") }
        return parts.joined(separator: ", ")
    }
}

extension InsightCard {
    /// Draws a FormCore insight with the app's card.
    init(_ insight: DailyInsight, actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil) {
        let kind: InsightCard.Kind = switch insight.kind {
        case .good: .good
        case .watch: .watch
        case .info: .info
        }
        self.init(kind: kind, symbol: insight.symbol, headline: insight.headline, evidence: insight.evidence,
                  series: insight.series, actionTitle: actionTitle, action: action)
    }
}

/// SF Symbol for a meal slot (`MealLog.slot` follows `MealSlot` order).
enum MealSymbols {
    static func slot(_ index: Int) -> MealSlot? {
        MealLogging.slot(order: index)
    }

    static func symbol(slot index: Int) -> String {
        slot(index)?.symbol ?? "fork.knife"
    }
}

/// Status, numbers and actions for one meal, as a bottom sheet.
struct MealActionSheet: View {
    @Bindable var meal: MealLog
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .top, spacing: Space.l) {
                        BigStat(label: "Energy", value: meal.kcal, unit: "kcal", provenance: meal.isEstimate ? .estimated : .measured)
                        BigStat(label: "Protein", value: meal.proteinG, unit: "g", provenance: meal.isEstimate ? .estimated : .measured)
                    }
                    VStack(spacing: Space.xs) {
                        status("Ate it", .eaten)
                        status("Skipped", .skipped)
                        status("Planned", .planned)
                    }
                }
                .padding(Space.gutter)
            }
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle(meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sensoryFeedback(.selection, trigger: meal.statusRaw)
    }

    private func status(_ title: String, _ value: MealEntry.Status) -> some View {
        let selected = meal.status == value || (value == .eaten && [.partial, .replaced].contains(meal.status))
        return ChoiceRow(title: title, isSelected: selected) {
            withAnimation(Motion.fill) { meal.status = value }
        }
        .accessibilityIdentifier("meal.status.\(value.rawValue)")
    }
}
