import SwiftUI
import Charts
import FormCore

/// Apple Health style movement highlights on the Overview: steps today against the usual pace,
/// the last 7 days of distance, active energy and floors, and this month's steps against last
/// month's. Each card shows only with enough real data (sample data in demo mode); the section
/// hides when none qualifies.
struct OverviewMovementSection: View {
    @Environment(AppModel.self) private var model
    let metric: Bool

    @State private var data: Loaded?

    private struct Loaded {
        var pace: MovementInsights.StepsPace?
        var distance: MovementInsights.Week?
        var energy: MovementInsights.Week?
        var floors: MovementInsights.Week?
        var months: MovementInsights.Months?

        var isEmpty: Bool { pace == nil && distance == nil && energy == nil && floors == nil && months == nil }
    }

    var body: some View {
        Group {
            if let data, !data.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Movement")
                        .textStyle(.sectionTitle)
                        .foregroundStyle(Palette.onCanvas)
                        .accessibilityAddTraits(.isHeader)
                    if let pace = data.pace { StepsPaceCard(pace: pace) }
                    if let week = data.distance {
                        let avg = MovementMetric.distance.format(week.average, metric: metric)
                        MovementWeekCard(title: "Distance", week: week, figure: avg, scale: metric ? 0.001 : 1 / 1_609.344,
                                         sentence: "Over the last 7 days, you walked an average of \(avg.value) \(avg.unit) a day.")
                    }
                    if let week = data.energy {
                        let avg = MovementMetric.activeEnergy.format(week.average, metric: metric)
                        MovementWeekCard(title: "Active energy", week: week, figure: avg, scale: 1,
                                         sentence: "Over the last 7 days, you burned an average of \(avg.value) \(avg.unit) of active energy a day.")
                    }
                    if let week = data.floors {
                        let avg = MovementMetric.flights.format(week.average, metric: metric)
                        MovementWeekCard(title: "Flights climbed", week: week, figure: avg, scale: 1,
                                         sentence: "Over the last 7 days, you climbed an average of \(avg.value) \(avg.unit) a day.")
                    }
                    if let months = data.months { StepsMonthsCard(months: months) }
                }
                .accessibilityIdentifier("overview.movement")
            }
        }
        .task(id: "\(model.isDemo)-\(model.health.accessRevision)") { await load() }
    }

    private func load() async {
        let now = Date.now
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let hourlyStart = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let start = min(calendar.date(byAdding: .month, value: -1, to: monthStart) ?? today,
                        calendar.date(byAdding: .day, value: -6, to: today) ?? today)
        let hourly: [DatedValue]
        let activity: ActivityHistory
        if model.isDemo {
            hourly = SampleActivity.hourlySteps(from: hourlyStart, now: now, calendar: calendar)
            activity = HistoryDemo.activity(from: start, through: now, calendar: calendar)
        } else {
            hourly = await OverviewHealthReader.shared.hourlySteps(from: hourlyStart, now: now)
            activity = await model.health.activity(from: start, through: now)
        }
        data = Loaded(
            pace: MovementInsights.stepsPace(hourly: hourly, now: now, calendar: calendar),
            distance: MovementInsights.week(activity.distanceMeters, now: now, calendar: calendar),
            energy: MovementInsights.week(activity.activeKcal, now: now, calendar: calendar),
            floors: MovementInsights.week(activity.flights, now: now, calendar: calendar),
            months: MovementInsights.months(activity.steps, now: now, calendar: calendar))
    }
}

/// A labelled figure: small label above a number with its unit.
private struct MovementFigure: View {
    let label: String
    let value: String
    var unit: String? = nil
    var color: Color = Palette.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value).textStyle(.numeralMedium).foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let unit { Text(unit).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Steps today vs your usual

private struct StepsPaceCard: View {
    let pace: MovementInsights.StepsPace

    var body: some View {
        PastelCard(.pistachio) {
            Text("Steps today vs your usual").textStyle(.headline).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: Space.l) {
                MovementFigure(label: "Today", value: Format.number(pace.todayTotal), unit: "steps", color: Palette.success)
                MovementFigure(label: "Average", value: Format.number(pace.usualByNow), unit: "steps")
            }
            Chart {
                ForEach(Array(pace.usual.enumerated()), id: \.offset) { h, v in
                    LineMark(x: .value("Hour", h + 1), y: .value("Steps", v), series: .value("Series", "Average"))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(pace.today.enumerated()), id: \.offset) { h, v in
                    LineMark(x: .value("Hour", h + 1), y: .value("Steps", v), series: .value("Series", "Today"))
                        .foregroundStyle(Palette.success)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
            }
            .chartXScale(domain: 0...24)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisValueLabel {
                        if let h = value.as(Int.self) { Text(OverviewInsights.hourLabel(h)).textStyle(.caption) }
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: 140)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Steps by hour, today against your average of the last \(pace.daysCompared) days")
            Text(pace.pace.sentence).textStyle(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("overview.movement.pace")
    }
}

// MARK: This week

private struct MovementWeekCard: View {
    let title: String
    let week: MovementInsights.Week
    let figure: (value: String, unit: String)
    /// Base unit to the displayed unit, for the chart's scale.
    let scale: Double
    let sentence: String

    var body: some View {
        PastelCard(.sky) {
            Text(title).textStyle(.headline).accessibilityAddTraits(.isHeader)
            MovementFigure(label: "Daily average, last 7 days", value: figure.value, unit: figure.unit)
            Chart {
                ForEach(Array(week.dates.enumerated()), id: \.offset) { i, date in
                    if let v = week.values[i] {
                        BarMark(x: .value("Day", date, unit: .day), y: .value(title, v * scale), width: .ratio(0.55))
                            .foregroundStyle(Palette.ink.opacity(0.8))
                            .cornerRadius(3)
                    }
                }
                RuleMark(y: .value("Average", week.average * scale))
                    .foregroundStyle(Palette.success)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title) each day for the last 7 days")
            Text(sentence).textStyle(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("overview.movement.week.\(title)")
    }
}

// MARK: Long term

private struct StepsMonthsCard: View {
    let months: MovementInsights.Months

    var body: some View {
        let top = max(months.thisAverage, months.lastAverage, 1)
        PastelCard(.peach) {
            Text("Steps, long term").textStyle(.headline).accessibilityAddTraits(.isHeader)
            row(label: months.thisMonth.formatted(.dateTime.month(.wide)), value: months.thisAverage,
                fraction: months.thisAverage / top, color: Palette.success)
            row(label: months.lastMonth.formatted(.dateTime.month(.wide)), value: months.lastAverage,
                fraction: months.lastAverage / top, color: Palette.inkSecondary)
            Text(months.sentence).textStyle(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("overview.movement.months")
    }

    private func row(label: String, value: Double, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: Space.xs)
                Text("\(Format.number(value)) steps a day").textStyle(.subheadline).foregroundStyle(Palette.ink)
            }
            GeometryReader { proxy in
                Capsule().fill(color).frame(width: max(12, proxy.size.width * min(max(fraction, 0), 1)))
            }
            .frame(height: 14)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
