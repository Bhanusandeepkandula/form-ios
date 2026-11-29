import SwiftUI
import Charts
import FormCore

/// Capsule bars on tracks (or a line for weight) for one metric and range, on the blue canvas.
/// Drag or tap to read a bar; the target sits as a dashed rule.
struct HistoryChart: View {
    @Environment(\.surfaceTone) private var tone
    let metric: HistoryMetric
    let series: HistorySeries
    let targets: [Double]

    @State private var selection: Date?

    private var unit: Calendar.Component { series.range.bucketUnit }
    private var points: [HistoryBucket] { series.buckets.filter { $0.value != nil } }

    private var selected: HistoryBucket? {
        guard let selection else { return nil }
        let calendar = Calendar.current
        return series.buckets.first { calendar.isDate($0.start, equalTo: selection, toGranularity: unit) }
    }

    private var top: Double {
        let peak = max(points.compactMap(\.value).max() ?? 0, targets.max() ?? 0)
        return peak > 0 ? peak * 1.12 : 1
    }

    private var lineDomain: ClosedRange<Double> {
        let values = points.compactMap(\.value)
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 1) + 1
        return lo.rounded(.down)...hi.rounded(.up)
    }

    private var barWidth: MarkDimension {
        switch series.range {
        case .week: .ratio(0.62)
        case .month: .ratio(0.55)
        case .year: .ratio(0.55)
        case .all: .ratio(0.6)
        }
    }

    var body: some View {
        Group {
            if metric.isLine { lineChart } else { barChart }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: strideUnit, count: strideCount)) { value in
                AxisValueLabel(centered: !metric.isLine) {
                    if let date = value.as(Date.self) {
                        Text(axisLabel(date)).textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                }
            }
        }
        .chartXSelection(value: $selection)
        .sensoryFeedback(.selection, trigger: selected?.start)
        .frame(height: 200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.title) chart")
        .accessibilityValue(accessibilitySummary)
        .accessibilityIdentifier("history.chart")
    }

    // MARK: Bars

    private var barChart: some View {
        Chart {
            ForEach(series.buckets) { bucket in
                BarMark(x: .value("Date", bucket.start, unit: unit),
                        yStart: .value("Track", 0.0), yEnd: .value("Track", top), width: barWidth)
                    .foregroundStyle(tone.track.opacity(0.6))
                    .clipShape(Capsule())
                if let value = bucket.value {
                    BarMark(x: .value("Date", bucket.start, unit: unit),
                            yStart: .value(metric.title, 0.0), yEnd: .value(metric.title, max(value, top * 0.06)),
                            width: barWidth)
                        .foregroundStyle(bucket.isCurrent ? tone.accent : tone.ink)
                        .clipShape(Capsule())
                        .opacity(selected == nil || selected?.start == bucket.start ? 1 : 0.35)
                }
            }
            ForEach(targets, id: \.self) { target in
                RuleMark(y: .value("Target", target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(tone.ink3)
            }
            selectionMark
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .trailing, values: targets) { value in
                AxisValueLabel {
                    Text(metric.compact(value.as(Double.self) ?? 0)).textStyle(.caption).foregroundStyle(tone.ink2)
                }
            }
        }
    }

    // MARK: Line

    private var lineChart: some View {
        Chart {
            ForEach(points) { bucket in
                if let value = bucket.value {
                    LineMark(x: .value("Date", bucket.start, unit: unit), y: .value(metric.title, value))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(tone.accent)
                    PointMark(x: .value("Date", bucket.start, unit: unit), y: .value(metric.title, value))
                        .symbolSize(bucket.isCurrent ? 70 : 24)
                        .foregroundStyle(bucket.isCurrent ? tone.accent : tone.ink)
                }
            }
            selectionMark
        }
        .chartYScale(domain: lineDomain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel {
                    Text(metric.compact(value.as(Double.self) ?? 0)).textStyle(.caption).foregroundStyle(tone.ink2)
                }
            }
        }
    }

    // MARK: Selection

    @ChartContentBuilder
    private var selectionMark: some ChartContent {
        if let selected {
            RuleMark(x: .value("Selected", selected.start, unit: unit))
                .foregroundStyle(tone.ink3.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    VStack(spacing: 0) {
                        Text(selected.value.map { "\(metric.format($0)) \(metric.unit)" } ?? Format.missing)
                            .textStyle(.headline)
                        Text(bucketLabel(selected.start)).textStyle(.caption)
                    }
                    .foregroundStyle(tone.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(tone.accent))
                }
        }
    }

    // MARK: Labels

    private var strideUnit: Calendar.Component {
        switch series.range {
        case .week, .month: .day
        case .year, .all: .month
        }
    }

    private var strideCount: Int {
        switch series.range {
        case .week: 1
        case .month: 7
        case .year: 1
        case .all: max(1, series.buckets.count / 6)
        }
    }

    private func axisLabel(_ date: Date) -> String {
        switch series.range {
        case .week: date.formatted(.dateTime.weekday(.narrow))
        case .month: date.formatted(.dateTime.day())
        case .year: date.formatted(.dateTime.month(.narrow))
        case .all: date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        }
    }

    private func bucketLabel(_ date: Date) -> String {
        unit == .day ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                     : date.formatted(.dateTime.month(.abbreviated).year())
    }

    private var accessibilitySummary: String {
        let logged = points.compactMap { b in b.value.map { "\(bucketLabel(b.start)) \(metric.format($0)) \(metric.unit)" } }
        guard !logged.isEmpty else { return "No data" }
        return logged.joined(separator: ", ")
    }
}
