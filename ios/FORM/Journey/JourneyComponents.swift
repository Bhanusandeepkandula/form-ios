import SwiftUI
import FormCore

// Journey landing pieces: the weight hero, goal progress and tiles that show a dash, never zero.

/// Current 7-day average, change since start, weekly rate and progress to the milestone.
struct JourneyHero: View {
    @Environment(\.surfaceTone) private var tone
    let currentKg: Double?
    let sinceStartKg: Double?
    let weeklyKg: Double?
    let milestone: Milestone?
    let progress: Double?
    let weeksToGoal: ValueRange?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: currentKg.map { Format.number($0, decimals: 1) } ?? "—",
                        unit: currentKg == nil ? nil : "kg", style: .numeralDisplay)
                Text("7-day average").textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: Space.l) {
                ChangeStat(deltaKg: sinceStartKg, decimals: 1, label: "Since start")
                ChangeStat(deltaKg: weeklyKg, decimals: 2, label: "Per week", provenance: .estimated)
            }
            if let milestone {
                GoalProgress(targetKg: milestone.targetKg, progress: progress, weeks: weeksToGoal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A signed change with a direction arrow. Missing shows a dash.
struct ChangeStat: View {
    @Environment(\.surfaceTone) private var tone
    let deltaKg: Double?
    var decimals = 1
    let label: String
    var provenance: Provenance = .measured

    private var symbol: String {
        guard let deltaKg else { return "minus" }
        if deltaKg < -0.05 { return "arrow.down.right" }
        if deltaKg > 0.05 { return "arrow.up.right" }
        return "arrow.right"
    }

    private var text: String {
        guard let deltaKg else { return "—" }
        return (deltaKg < 0 ? "−" : "+") + Format.number(abs(deltaKg), decimals: decimals) + " kg"
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.headline.weight(.bold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tone.accent)
                .frame(width: 24, height: 24)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).textStyle(TextStyle(textStyle: .headline, weight: .semibold, design: .rounded, monospacedDigits: true))
                    .foregroundStyle(tone.ink)
                    .contentTransition(.numericText())
                HStack(spacing: Space.xxs) {
                    Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
                    // Only estimates carry a tag; a missing value already shows a dash.
                    if deltaKg != nil, provenance == .estimated {
                        ProvenanceTag(provenance: .estimated)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Thin volt bar toward the milestone with the projected weeks beside it.
struct GoalProgress: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let targetKg: Double
    let progress: Double?
    let weeks: ValueRange?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Image(systemName: "flag.checkered")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tone.accent)
                    .accessibilityHidden(true)
                Text("\(Format.number(targetKg, decimals: 1)) kg").textStyle(.callout).foregroundStyle(tone.ink)
                Spacer(minLength: Space.xs)
                if let weeks {
                    Text("\(Format.range(weeks.lower.rounded(), weeks.upper.rounded())) wk")
                        .textStyle(.callout).foregroundStyle(tone.ink2)
                    ProvenanceTag(provenance: .projected)
                } else if let progress {
                    Text(progress.formatted(.percent.precision(.fractionLength(0))))
                        .textStyle(.callout).foregroundStyle(tone.ink2)
                }
            }
            GeometryReader { geo in
                Capsule().fill(tone.track)
                    .overlay(alignment: .leading) {
                        Capsule().fill(tone.accent)
                            .frame(width: max(8, geo.size.width * min(max(progress ?? 0, 0), 1)))
                            .opacity(progress == nil ? 0 : 1)
                    }
            }
            .frame(height: 8)
            .animation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion), value: progress)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier("journey.goal")
    }

    private var accessibilitySummary: String {
        var text = "Milestone \(Format.number(targetKg, decimals: 1)) kilograms"
        if let progress { text += ", \(progress.formatted(.percent.precision(.fractionLength(0)))) of the way" }
        if let weeks { text += ", projected \(Format.number(weeks.lower.rounded())) to \(Format.number(weeks.upper.rounded())) weeks" }
        return text
    }
}

/// StatTile that shows a dash when there is no value, never zero, and tags estimates.
struct ProvenanceStatTile: View {
    let symbol: String
    let value: Double?
    var decimals = 0
    var unit: String? = nil
    let label: String
    var provenance: Provenance = .measured

    var body: some View {
        StatTile(symbol: symbol, value: value.map { Format.number($0, decimals: decimals) } ?? "—",
                 unit: value == nil ? nil : unit, label: label)
            .overlay(alignment: .topTrailing) {
                // Only estimates carry a tag; a missing value already shows a dash.
                if value != nil, provenance == .estimated {
                    ProvenanceTag(provenance: .estimated)
                        .tone(.panel)
                        .padding(Space.s)
                }
            }
            .accessibilityElement(children: .combine)
    }
}
