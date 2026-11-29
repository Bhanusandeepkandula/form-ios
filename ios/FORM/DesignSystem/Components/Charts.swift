import SwiftUI
import Charts
import Accessibility
import FormCore

/// "Barcode" daily series with a target band (DESIGN.md §5.4).
struct HairlineHistogram: View {
    @Environment(\.surfaceTone) private var tone
    let series: [DatedValue]
    let target: ValueRange
    var unit: String = "kcal"

    @State private var selection: Date?

    private var selected: DatedValue? {
        guard let selection else { return nil }
        return series.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    var body: some View {
        Chart {
            if let first = series.first?.date, let last = series.last?.date {
                RectangleMark(xStart: .value("start", first, unit: .day), xEnd: .value("end", last, unit: .day),
                              yStart: .value("target low", target.lower), yEnd: .value("target high", target.upper))
                    .foregroundStyle(tone.accent.opacity(0.35))
                    .accessibilityHidden(true)
            }
            ForEach(series) { point in
                BarMark(x: .value("day", point.date, unit: .day), y: .value(unit, point.value), width: .fixed(3))
                    .foregroundStyle(point.value > target.upper ? tone.attention : tone.ink)
                    .cornerRadius(1.5)
                    .opacity(selected == nil || selected?.date == point.date ? 1 : 0.35)
                    .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue("\(Format.number(point.value)) \(unit)")
            }
            if let selected {
                RuleMark(x: .value("selected", selected.date, unit: .day))
                    .foregroundStyle(tone.ink3)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(Format.number(selected.value)) \(unit)")
                            .textStyle(.caption)
                            .foregroundStyle(tone.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(tone.accent))
                    }
            }
        }
        .chartYScale(domain: 0...(max(series.map(\.value).max() ?? 0, target.upper) * 1.1))
        .chartYAxis {
            AxisMarks(position: .trailing, values: [target.lower, target.upper]) { value in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel { Text(Format.compact(value.as(Double.self) ?? 0)).textStyle(.caption).foregroundStyle(tone.ink2) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .foregroundStyle(tone.ink2)
            }
        }
        .chartXSelection(value: $selection)
        // One tick per data point reached while scrubbing, not per pixel.
        .onChange(of: selected?.date) { _, date in if date != nil { Haptics.selection() } }
        .frame(minHeight: 180, maxHeight: 260)
    }
}

/// Weight trend: daily dots, 7-day average line, milestone rule, projection cone (DESIGN.md §5.5).
struct WeightTrendChart: View {
    @Environment(\.surfaceTone) private var tone
    let points: [DatedValue]
    let movingAverage: [DatedValue]
    var milestoneKg: Double?
    var projection: [ProjectionPoint] = []

    struct ProjectionPoint: Identifiable {
        var id: Date { date }
        let date: Date
        let low: Double
        let high: Double
    }

    @State private var selection: Date?

    private var domain: ClosedRange<Double> {
        let all = points.map(\.value) + projection.flatMap { [$0.low, $0.high] } + [milestoneKg].compactMap { $0 }
        let lo = (all.min() ?? 0) - 2, hi = (all.max() ?? 1) + 2
        return lo.rounded(.down)...hi.rounded(.up)
    }

    private var selectedAverage: DatedValue? {
        guard let selection else { return nil }
        return movingAverage.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    var body: some View {
        Chart {
            ForEach(projection) { p in
                AreaMark(x: .value("date", p.date), yStart: .value("low", p.low), yEnd: .value("high", p.high))
                    .foregroundStyle(tone.accent.opacity(0.14))
                    .accessibilityLabel("projection")
                    .accessibilityValue("\(Format.number(p.low, decimals: 1)) to \(Format.number(p.high, decimals: 1)) kilograms")
            }
            ForEach(points) { p in
                PointMark(x: .value("date", p.date), y: .value("weight", p.value))
                    .symbolSize(22)
                    .foregroundStyle(tone.muted)
                    .accessibilityLabel(p.date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue("\(Format.number(p.value, decimals: 1)) kilograms measured")
            }
            if let end = projection.last {
                PointMark(x: .value("date", end.date), y: .value("projection", (end.low + end.high) / 2))
                    .symbolSize(0)
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Projection").textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                    .accessibilityHidden(true)
            }
            ForEach(movingAverage) { p in
                LineMark(x: .value("date", p.date), y: .value("7-day average", p.value))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(tone.accent)
                    .accessibilityHidden(true)
            }
            if let milestoneKg {
                RuleMark(y: .value("milestone", milestoneKg))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(tone.ink)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Milestone \(Format.number(milestoneKg, decimals: 1)) kg").textStyle(.caption).foregroundStyle(tone.ink2)
                    }
            }
            if let s = selectedAverage {
                RuleMark(x: .value("selected", s.date))
                    .foregroundStyle(tone.hairline)
                PointMark(x: .value("date", s.date), y: .value("avg", s.value))
                    .symbolSize(90)
                    .foregroundStyle(tone.accent)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text("\(Format.number(s.value, decimals: 1)) kg").textStyle(.headline)
                            Text(s.date.formatted(.dateTime.day().month(.abbreviated))).textStyle(.caption)
                        }
                        .foregroundStyle(tone.onAccent)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(tone.accent))
                    }
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .trailing) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel().foregroundStyle(tone.ink2)
            }
        }
        .chartXSelection(value: $selection)
        .onChange(of: selectedAverage?.date) { _, date in if date != nil { Haptics.selection() } }
        .frame(minHeight: 220, maxHeight: 320)
        .accessibilityChartDescriptor(WeightChartDescriptor(points: movingAverage))
    }
}

struct WeightChartDescriptor: AXChartDescriptorRepresentable {
    let points: [DatedValue]

    func makeChartDescriptor() -> AXChartDescriptor {
        let dates = points.map(\.date)
        let values = points.map(\.value)
        let x = AXNumericDataAxisDescriptor(
            title: "date",
            range: (dates.first?.timeIntervalSince1970 ?? 0)...(dates.last?.timeIntervalSince1970 ?? 1),
            gridlinePositions: []) { Date(timeIntervalSince1970: $0).formatted(date: .abbreviated, time: .omitted) }
        let y = AXNumericDataAxisDescriptor(
            title: "7-day average weight",
            range: (values.min() ?? 0)...(values.max() ?? 1),
            gridlinePositions: []) { "\(Format.number($0, decimals: 1)) kilograms" }
        let series = AXDataSeriesDescriptor(name: "7-day average", isContinuous: true,
                                            dataPoints: points.map { .init(x: $0.date.timeIntervalSince1970, y: $0.value) })
        return AXChartDescriptor(title: "weight trend", summary: nil, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}
