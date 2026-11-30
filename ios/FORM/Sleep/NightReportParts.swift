import SwiftUI
import FormCore

/// One day in the report's week strip: the weekday letter over the date in a score ring.
/// Days without a tracked night are dimmed and can't be picked.
struct NightDayChip: View {
    let day: Date
    let score: Int?
    let hasNight: Bool
    let selected: Bool
    let action: () -> Void

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.xxs) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .textStyle(.caption)
                    .foregroundStyle(selected ? tone.ink : tone.ink2)
                ZStack {
                    Circle().stroke(tone.track, lineWidth: 3)
                    if let score {
                        Circle()
                            .trim(from: 0, to: CGFloat(min(max(Double(score) / 100, 0.02), 1)))
                            .stroke(tone.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Text(day.formatted(.dateTime.day()))
                        .textStyle(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(hasNight ? tone.ink : tone.ink2)
                }
                .frame(width: 36, height: 36)
            }
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            .background {
                if selected { Capsule().fill(tone.ink.opacity(0.16)) }
            }
            .opacity(hasNight ? 1 : 0.55)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!hasNight)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(hasNight ? (score.map { "Score \($0)" } ?? "Tracked") : "No night tracked")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The sleep score in a half ring of ticks, lit up to the score.
struct NightScoreGauge: View {
    let value: Int?

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        ZStack(alignment: .bottom) {
            Canvas { context, size in
                let ticks = 52
                let center = CGPoint(x: size.width / 2, y: size.height - 2)
                let radius = min(size.width / 2, size.height) - 4
                let lit = Double(value ?? 0) / 100
                for i in 0..<ticks {
                    let t = Double(i) / Double(ticks - 1)
                    let angle = Double.pi + t * Double.pi
                    let outer = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                    let inner = CGPoint(x: center.x + cos(angle) * (radius - 16), y: center.y + sin(angle) * (radius - 16))
                    var tick = Path()
                    tick.move(to: inner)
                    tick.addLine(to: outer)
                    let on = value != nil && t <= lit
                    context.stroke(tick, with: .color(on ? tone.accent : tone.track),
                                   style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                }
            }
            VStack(spacing: 0) {
                Numeral(value: value.map(String.init) ?? Format.missing, style: .numeralHero)
                HStack(spacing: Space.xs) {
                    Text(value == nil ? "Too short to score" : "Sleep score")
                        .textStyle(.subheadline)
                        .foregroundStyle(tone.ink2)
                    if value != nil { ProvenanceTag(provenance: .estimated) }
                }
            }
        }
        .frame(maxWidth: 320)
        .frame(height: 176)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map { "Sleep score \($0) of 100, estimate" } ?? "Too short to score")
    }
}

/// One of the four quality bars: title and percent over a thin bar.
struct NightQualityBar: View {
    let title: String
    let value: Double?

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).textStyle(.subheadline).foregroundStyle(tone.ink2)
                Spacer(minLength: Space.xs)
                Text(value.map { "\(Int(($0 * 100).rounded()))%" } ?? Format.missing)
                    .textStyle(.headline)
                    .monospacedDigit()
                    .foregroundStyle(tone.ink)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(tone.track)
                    if let value {
                        Capsule()
                            .fill(value < 0.5 ? tone.attention : tone.accent)
                            .frame(width: max(6, geo.size.width * CGFloat(min(max(value, 0), 1))))
                    }
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded())) percent" } ?? "Not enough data")
    }
}

/// The one tip of the night, under the bars.
struct NightFocusCard: View {
    let focus: NightQuality.Focus

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label {
                Text(focus.title).textStyle(.headline).foregroundStyle(tone.ink)
            } icon: {
                Image(systemName: "lightbulb.fill").foregroundStyle(tone.accent).accessibilityHidden(true)
            }
            Text(focus.text).textStyle(.subheadline).foregroundStyle(tone.ink2)
        }
        .padding(Space.l - Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(tone.well))
        .accessibilityElement(children: .combine)
    }
}

/// A night metric with its week: title, value, week average and verdict on the left, seven
/// small bars (this night in the accent) on the right.
struct NightMetricCard: View {
    let symbol: String
    let title: String
    let value: String
    let unit: String?
    let detail: String
    let status: NightStatus?
    let bars: [Double?]
    let labels: [String]
    let selected: Int
    /// Dashed reference line in the bars' unit.
    let goal: Double?

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label(title, systemImage: symbol)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                Numeral(value: value, unit: unit, style: .numeralMedium)
                if !detail.isEmpty {
                    Text(detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                if let status {
                    Label(status.title, systemImage: status.isGood ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .textStyle(.footnote)
                        .foregroundStyle(status.isGood ? Palette.success : Palette.attention)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NightWeekBars(bars: bars, labels: labels, selected: selected, goal: goal)
                .frame(width: 128, height: 88)
                .accessibilityHidden(true)
        }
        .padding(Space.l - Space.xxs)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.elevated))
        .accessibilityElement(children: .combine)
    }
}

/// Seven thin bars with weekday letters and an optional dashed goal line.
struct NightWeekBars: View {
    let bars: [Double?]
    let labels: [String]
    let selected: Int
    let goal: Double?

    var body: some View {
        let top = max(bars.compactMap { $0 }.max() ?? 0, goal ?? 0, 0.0001) * 1.1
        VStack(spacing: Space.xxs) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    if let goal {
                        Path { p in
                            let y = geo.size.height * (1 - goal / top)
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        .stroke(Palette.attention.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(bars.indices, id: \.self) { i in
                            ZStack(alignment: .bottom) {
                                Capsule().fill(Palette.hairline).frame(width: 8, height: 4)
                                if let v = bars[i] {
                                    Capsule()
                                        .fill(i == selected ? Palette.panelAccent : Palette.inkTertiary.opacity(0.35))
                                        .frame(width: 8, height: max(4, geo.size.height * v / top))
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(labels.indices, id: \.self) { i in
                    Text(labels[i])
                        .textStyle(.caption)
                        .foregroundStyle(i == selected ? Palette.ink : Palette.inkTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// The room's loudness through the night in 15 minute bars, loud stretches in the attention colour.
struct NightNoiseChart: View {
    let noise: NightNoise
    let start: Date
    let end: Date

    var body: some View {
        let top = max(noise.buckets.map(\.aboveQuiet).max() ?? 0, 15)
        VStack(spacing: Space.xxs) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(noise.buckets) { bucket in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(bucket.aboveQuiet >= NightEstimator.loudDecibels ? Palette.attention : Palette.panelAccent.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(3, geo.size.height * bucket.aboveQuiet / top))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 72)
            HStack {
                Text(NightReportView.time(start))
                Spacer()
                Text(NightReportView.time(end))
            }
            .textStyle(.caption)
            .foregroundStyle(Palette.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Room loudness through the night")
        .accessibilityValue("\(noise.verdict.title), \(noise.loudMinutes) loud minutes")
    }
}
