import SwiftUI
import Charts
import FormCore

/// Apple Health style Movement page: one card per metric with its latest reading and the last 7
/// readings. Metrics without data are listed in a short note (Apple Watch ones apart) instead of
/// empty cards. Push inside a `NavigationStack`; a card opens its 7 or 30 day detail.
struct MovementView: View {
    @Environment(AppModel.self) private var model
    @State private var series: [MovementSeries]?

    private var metric: Bool { model.profile?.prefersMetric ?? (Locale.current.measurementSystem == .metric) }

    var body: some View {
        ScreenScroll {
            Text(model.isDemo ? "Sample data. Your own readings show here once Apple Health has some."
                              : "Your latest readings from Apple Health.")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
        } content: {
            if let series {
                let shown = series.filter { $0.latest != nil }
                let missing = series.filter { $0.latest == nil }
                if shown.isEmpty {
                    Text("No movement data yet. Allow these in Apple Health, carry your iPhone and wear your Apple Watch.")
                        .textStyle(.body)
                        .foregroundStyle(Palette.onCanvas)
                }
                VStack(spacing: Space.s) {
                    ForEach(shown) { item in
                        NavigationLink(value: item.metric) { MovementCard(series: item, metric: metric) }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                            .accessibilityIdentifier("movement.card.\(item.id)")
                    }
                }
                let watch = missing.filter(\.metric.needsWatch).map(\.metric.title)
                let phone = missing.filter { !$0.metric.needsWatch }.map(\.metric.title)
                if !watch.isEmpty {
                    MovementMissingNote(title: "Needs Apple Watch", names: watch)
                }
                if !phone.isEmpty, !model.isDemo {
                    MovementMissingNote(title: "No readings yet", names: phone)
                }
            } else {
                ProgressView().tint(Palette.onCanvas).frame(maxWidth: .infinity).padding(.top, Space.xl)
            }
        }
        .navigationTitle("Movement")
        .navigationBarTitleDisplayMode(.large)
        .canvasNavigationBar()
        .navigationDestination(for: MovementMetric.self) { m in
            if let item = series?.first(where: { $0.metric == m }) {
                MovementDetailView(series: item, metric: metric)
            }
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") {
            series = await MovementReader.shared.load(isDemo: model.isDemo)
        }
        .accessibilityIdentifier("movement.page")
    }
}

/// When a reading was taken: the time today, "Yesterday", the weekday this week, else the date.
private func readingTime(_ date: Date, now: Date = .now) -> String {
    let calendar = Calendar.current
    let hasTime = date != calendar.startOfDay(for: date)
    if calendar.isDateInToday(date) { return hasTime ? date.formatted(date: .omitted, time: .shortened) : "Today" }
    if calendar.isDateInYesterday(date) { return "Yesterday" }
    if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
        return date.formatted(.dateTime.weekday(.wide))
    }
    return date.formatted(.dateTime.day().month(.abbreviated))
}

/// A metric's card on the panel surface.
private struct MovementCard: View {
    let series: MovementSeries
    let metric: Bool

    var body: some View {
        MovementCardBody(series: series, metric: metric)
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .tone(.panel)
    }
}

private struct MovementCardBody: View {
    @Environment(\.surfaceTone) private var tone
    let series: MovementSeries
    let metric: Bool

    var body: some View {
        let m = series.metric
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Label(m.title, systemImage: m.symbol)
                    .textStyle(.headline)
                    .foregroundStyle(tone.accent)
                    .lineLimit(2)
                Spacer(minLength: Space.xs)
                if let latest = series.latest {
                    Text(readingTime(latest.date)).textStyle(.subheadline).foregroundStyle(tone.ink2)
                }
                Image(systemName: "chevron.right").textStyle(.footnote).foregroundStyle(tone.ink3)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .bottom, spacing: Space.m) {
                if let latest = series.latest {
                    let shown = m.format(latest.value, metric: metric)
                    Numeral(value: shown.value, unit: shown.unit, style: .numeralMedium)
                }
                Spacer(minLength: Space.xs)
                MovementMiniChart(readings: MovementInsights.lastReadings(series.daily))
                    .frame(width: 96, height: 40)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the last 30 days")
    }
}

/// The last 7 readings as small bars, the latest in the accent.
private struct MovementMiniChart: View {
    @Environment(\.surfaceTone) private var tone
    let readings: [DatedValue]

    var body: some View {
        Chart {
            ForEach(Array(readings.enumerated()), id: \.offset) { i, r in
                BarMark(x: .value("Reading", Double(i)), y: .value("Value", r.value), width: .ratio(0.6))
                    .foregroundStyle(i == readings.count - 1 ? tone.accent : tone.track)
                    .cornerRadius(3)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: -0.5...6.5)
        .accessibilityHidden(true)
    }
}

/// Metrics with no readings, named in one short card.
private struct MovementMissingNote: View {
    let title: String
    let names: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title).textStyle(.headline).foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            Text(names.joined(separator: ", ") + ".")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onCanvasSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Detail

/// One metric over the last 7 or 30 days, with the average of the days that have data.
struct MovementDetailView: View {
    let series: MovementSeries
    let metric: Bool
    @State private var days = 7

    private var points: [DatedValue] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: .now)) ?? .now
        return series.daily.filter { $0.date >= start }
    }

    var body: some View {
        let m = series.metric
        let points = points
        let average = points.isEmpty ? nil : points.reduce(0) { $0 + $1.value } / Double(points.count)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(m.isCumulative ? "Daily average" : "Average").textStyle(.subheadline)
                    .foregroundStyle(Palette.onCanvasSecondary)
                if let average {
                    let shown = m.format(average, metric: metric)
                    Numeral(value: shown.value, unit: shown.unit, style: .numeralLarge)
                } else {
                    Text("No readings in this range.").textStyle(.body).foregroundStyle(Palette.onCanvas)
                }
            }
            .accessibilityElement(children: .combine)
        } content: {
            Picker("Range", selection: $days) {
                Text("7 days").tag(7)
                Text("30 days").tag(30)
            }
            .pickerStyle(.segmented)
            .onChange(of: days) { _, _ in Haptics.tap() }
            .accessibilityIdentifier("movement.detail.range")
            Panel(title: m.title, subtitle: "\(points.count) of \(days) days have data") {
                MovementDetailChart(points: points, average: average, days: days, metricKind: m, metric: metric)
                    .frame(height: 220)
            }
        }
        .navigationTitle(m.title)
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .accessibilityIdentifier("movement.detail.\(m.id)")
    }
}

private struct MovementDetailChart: View {
    @Environment(\.surfaceTone) private var tone
    let points: [DatedValue]
    let average: Double?
    let days: Int
    let metricKind: MovementMetric
    let metric: Bool

    var body: some View {
        Chart {
            ForEach(points) { p in
                BarMark(x: .value("Day", p.date, unit: .day), y: .value("Value", p.value))
                    .foregroundStyle(p.id == points.last?.id ? tone.accent : tone.ink2.opacity(0.5))
            }
            if let average {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(tone.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: days == 7 ? 1 : 7)) { _ in
                AxisValueLabel(format: days == 7 ? .dateTime.weekday(.narrow) : .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(metricKind.format(v, metric: metric).value).textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metricKind.title), \(points.count) days with data out of \(days)")
    }

    private var domain: ClosedRange<Date> {
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: .now).addingTimeInterval(86_400)
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        return start...end
    }
}
