import SwiftUI
import WidgetKit
import Charts
import FormCore

/// Large: 7-day average weight as a sparkline with axes, the milestone rule and progress.
struct WeightTrendWidget: Widget {
    let kind = "app.form.weightTrend"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            WeightTrendWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.canvas }
                .widgetURL(FormLink.journey)
        }
        .configurationDisplayName("Weight trend")
        .description("Your 7-day average and progress to your milestone.")
        .supportedFamilies([.systemLarge])
    }
}

struct WeightTrendWidgetView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.recent {
            content(snapshot)
        } else {
            WidgetMessage(symbol: "scalemass.fill", title: "Weight", message: "Weigh in to start")
        }
    }

    private func content(_ s: WidgetSnapshot) -> some View {
        let colors = WidgetColors(mode: mode)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "scalemass.fill").foregroundStyle(colors.progress).accessibilityHidden(true)
                Text("Weight").font(.headline).foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                if s.isDemo { WidgetDemoTag() }
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(s.weightAverageKg.map { WidgetFormat.number($0, decimals: 1) } ?? "—")
                    .font(.widgetNumeralLarge)
                    .foregroundStyle(colors.ink)
                    .contentTransition(.numericText())
                    .privacySensitive(!s.showsDetailOnLockScreen)
                if s.weightAverageKg != nil {
                    Text("kg").font(.widgetUnit).foregroundStyle(colors.ink2)
                }
                Spacer(minLength: 0)
                change(s, colors: colors)
            }

            if s.weightAverages.count >= 2 {
                WeightSparkline(points: s.weightAverages, milestoneKg: s.milestone?.targetKg)
                    .privacySensitive(!s.showsDetailOnLockScreen)
            } else {
                Label("Weigh in 2 more times", systemImage: "chart.xyaxis.line")
                    .font(.footnote).foregroundStyle(colors.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }

            if let m = s.milestone {
                MilestoneBar(milestone: m)
            }
            if !s.isCurrent(at: entry.date, calendar: .current) {
                Text("Updated \(s.generatedAt.formatted(.dateTime.weekday(.wide)))").font(.caption2).foregroundStyle(colors.ink3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Weekly change as an arrow and "0.6 kg/wk". Nothing until there's a trend.
    @ViewBuilder
    private func change(_ s: WidgetSnapshot, colors: WidgetColors) -> some View {
        if let w = s.weeklyChangeKg {
            let steady = abs(w) < 0.05
            Label {
                Text(steady ? "Steady" : "\(WidgetFormat.number(abs(w), decimals: 1)) kg/wk").monospacedDigit()
            } icon: {
                Image(systemName: steady ? "arrow.right" : (w < 0 ? "arrow.down.right" : "arrow.up.right"))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(colors.ink2)
            .privacySensitive(!s.showsDetailOnLockScreen)
            .accessibilityLabel(steady ? "Holding steady" : (w < 0 ? "Down" : "Up") + " \(WidgetFormat.number(abs(w), decimals: 1)) kilograms a week")
        }
    }
}

struct WeightSparkline: View {
    @Environment(\.widgetRenderingMode) private var mode
    let points: [DatedValue]
    let milestoneKg: Double?

    private var domain: ClosedRange<Double> {
        let values = points.map(\.value) + [milestoneKg].compactMap { $0 }
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 1) + 1
        return lo.rounded(.down)...hi.rounded(.up)
    }

    var body: some View {
        let colors = WidgetColors(mode: mode)
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("7-day average", p.value))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(colors.progress)
            }
            if let milestoneKg {
                RuleMark(y: .value("Milestone", milestoneKg))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(colors.ink)
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(colors.track)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(WidgetFormat.number(v)).font(.caption2).foregroundStyle(colors.ink2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .foregroundStyle(colors.ink2)
            }
        }
        .widgetAccentable()
        .frame(maxHeight: .infinity)
        .accessibilityLabel("7-day average weight over the last \(points.count) days")
    }
}

struct MilestoneBar: View {
    @Environment(\.widgetRenderingMode) private var mode
    let milestone: SnapshotMilestone

    var body: some View {
        let colors = WidgetColors(mode: mode)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("\(WidgetFormat.number(milestone.targetKg, decimals: 1)) kg", systemImage: "flag.checkered")
                    .font(.footnote.weight(.semibold)).foregroundStyle(colors.ink)
                Spacer(minLength: 0)
                if let p = milestone.progress {
                    Text(verbatim: "\(Int((p * 100).rounded()))%").font(.footnote.monospacedDigit()).foregroundStyle(colors.ink2)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(colors.track)
                    Capsule().fill(colors.progress)
                        .frame(width: geo.size.width * CGFloat(milestone.progress ?? 0))
                        .widgetAccentable()
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}
