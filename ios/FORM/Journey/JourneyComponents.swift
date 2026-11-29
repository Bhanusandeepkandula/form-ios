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
    var metric = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: currentKg.map { Format.number(metric ? $0 : Units.pounds(kilograms: $0), decimals: 1) } ?? Format.missing,
                        unit: currentKg == nil ? nil : (metric ? "kg" : "lb"), style: .numeralHero)
                Text("7-day average").textStyle(.subheadline).foregroundStyle(tone.ink2)
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: Space.l) {
                ChangeStat(deltaKg: sinceStartKg, decimals: 1, label: "Since start", metric: metric)
                ChangeStat(deltaKg: weeklyKg, decimals: 2, label: "Per week", provenance: .estimated, metric: metric)
            }
            if let milestone {
                GoalProgress(targetKg: milestone.targetKg, progress: progress, weeks: weeksToGoal, metric: metric)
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
    var metric = true

    private var symbol: String {
        guard let deltaKg else { return "minus" }
        if deltaKg < -0.05 { return "arrow.down.right" }
        if deltaKg > 0.05 { return "arrow.up.right" }
        return "arrow.right"
    }

    private var text: String {
        guard let deltaKg else { return Format.missing }
        let delta = metric ? abs(deltaKg) : Units.pounds(kilograms: abs(deltaKg))
        return (deltaKg < 0 ? "−" : "+") + Format.number(delta, decimals: decimals) + (metric ? " kg" : " lb")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tone.accent)
                .frame(width: 24, height: 24)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(text).textStyle(.numeralMedium)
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
    var metric = true

    private var target: String { AccountFormat.weight(targetKg, metric: metric) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Image(systemName: "flag.checkered")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tone.accent)
                    .accessibilityHidden(true)
                Text(target).textStyle(.subheadline).foregroundStyle(tone.ink)
                Spacer(minLength: Space.xs)
                if let weeks {
                    Text("\(Format.range(weeks.lower.rounded(), weeks.upper.rounded())) wk")
                        .textStyle(.subheadline).foregroundStyle(tone.ink2)
                    ProvenanceTag(provenance: .projected)
                } else if let progress {
                    Text(progress.formatted(.percent.precision(.fractionLength(0))))
                        .textStyle(.subheadline).foregroundStyle(tone.ink2)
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
        var text = "Milestone \(target)"
        if let progress { text += ", \(progress.formatted(.percent.precision(.fractionLength(0)))) of the way" }
        if let weeks { text += ", projected \(Format.number(weeks.lower.rounded())) to \(Format.number(weeks.upper.rounded())) weeks" }
        return text
    }
}

/// The body figure beside its numbers: start as a dashed outline, now filled. On appear the fill
/// begins at the start body and settles on the current one, so progress reads as the figure
/// shrinking (a crossfade under Reduce Motion).
struct JourneyBodyCard: View {
    @Environment(\.surfaceTone) private var tone
    let start: BodySize?
    let current: BodySize?
    var metric = true
    @State private var settled = false

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            BodyFigure(start: start, current: settled ? current : (start ?? current), metric: metric)
                .frame(height: 200)
                .accessibilityIdentifier("journey.bodyFigure")
            VStack(alignment: .leading, spacing: Space.m) {
                if current != nil, let value = value(start) {
                    BodyFigureKey(.start, label: "Start", value: value)
                }
                if let value = value(current ?? start) {
                    BodyFigureKey(.current, label: "Now", value: value)
                } else {
                    Text("Add a weigh-in to shape your figure").textStyle(.subheadline).foregroundStyle(tone.ink2)
                }
            }
            Spacer(minLength: 0)
        }
        .task {
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            settled = true
        }
    }

    /// Weight when there is one, else the waist. Never a made-up number.
    private func value(_ size: BodySize?) -> String? {
        if let kg = size?.weightKg { return AccountFormat.weight(kg, metric: metric) }
        if let cm = size?.waistCm {
            return metric ? "\(Format.number(cm, decimals: 1)) cm waist" : "\(Format.number(cm / Units.cmPerInch, decimals: 1)) in waist"
        }
        return nil
    }
}
