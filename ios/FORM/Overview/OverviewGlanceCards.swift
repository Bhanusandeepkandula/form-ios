import SwiftUI
import Charts
import FormCore

// The Overview's "At a glance" section: the last 7 days in one grid, recovery and weight.
// Real data only; a row or card without data is left out, and a missing day is a dash.

// MARK: - Last 7 days

/// One column a day (today last), one row per tracker that has any data in the 7 days.
struct OverviewWeekGlance {
    struct Row: Identifiable {
        let id: String
        let symbol: String
        /// The unit the cells are in, for the legend. nil when the row needs none (steps).
        let unit: String?
        let values: [Double?]
        let text: (Double) -> String
        let spoken: (Double) -> String
    }

    let days: [Date]
    let rows: [Row]

    /// `sleepHours` is the Sleep page's nights (the preferred source), so both show the same hours.
    init(context: OverviewContext, kcalByDay: [Date: Double], sleepHours: [DatedValue], waterUnit: WaterUnit, calendar: Calendar) {
        let today = calendar.startOfDay(for: context.now)
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let days = OverviewDates.days(from: start, calendar: calendar).map { calendar.startOfDay(for: $0) }
        func values(_ series: [DatedValue]) -> [Double?] {
            let byDay = OverviewDates.byDay(series, calendar: calendar)
            return days.map { byDay[$0] }
        }
        let rows = [
            Row(id: "Steps", symbol: "shoeprints.fill", unit: nil, values: values(context.steps),
                text: { Format.compact($0) }, spoken: { "\(Format.number($0)) steps" }),
            Row(id: "Water", symbol: "drop.fill", unit: waterUnit == .ml ? "L" : "oz", values: values(context.waterMl),
                text: { waterUnit == .ml ? Format.number($0 / 1_000, decimals: 1) : waterUnit.amount($0) },
                spoken: { "water \(waterUnit.spoken($0))" }),
            Row(id: "Food", symbol: "fork.knife", unit: "kcal", values: days.map { kcalByDay[$0] },
                text: { Format.compact($0) }, spoken: { "\(Format.number($0)) kcal eaten" }),
            Row(id: "Exercise", symbol: "figure.run", unit: "min", values: values(context.activeMinutes),
                text: { Format.number($0) }, spoken: { "\(Format.number($0)) exercise minutes" }),
            Row(id: "Sleep", symbol: "moon.fill", unit: "h", values: values(sleepHours),
                text: { Format.number($0, decimals: 1) }, spoken: { "\(Format.number($0, decimals: 1)) hours asleep" }),
        ]
        self.days = days
        self.rows = rows.filter { $0.values.contains { $0 != nil } }
    }

    /// "Water in L, food in kcal, sleep in h."
    var legend: String? {
        let parts = rows.compactMap { row in row.unit.map { "\(row.id.lowercased()) in \($0)" } }
        guard let first = parts.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ") + "."
    }

    /// One day for VoiceOver: "Monday 24 November, 8,200 steps, sleep no data".
    func spoken(day index: Int) -> String {
        let date = days[index].formatted(.dateTime.weekday(.wide).day().month(.wide))
        let values = rows.map { row in row.values[index].map(row.spoken) ?? "\(row.id.lowercased()) no data" }
        return ([date] + values).joined(separator: ", ")
    }
}

struct OverviewWeekGlanceCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let glance: OverviewWeekGlance

    var body: some View {
        PastelCard(.mint) {
            Text("Last 7 days").textStyle(.headline).accessibilityAddTraits(.isHeader)
            Group {
                if dynamicTypeSize.isAccessibilitySize { list } else { grid }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glance.days.indices.reversed().map { glance.spoken(day: $0) }.joined(separator: ". "))
            if let legend = glance.legend {
                Text(legend).textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("overview.glance.week")
    }

    private var isToday: (Int) -> Bool { { $0 == glance.days.count - 1 } }

    private var grid: some View {
        Grid(alignment: .trailing, horizontalSpacing: Space.xs, verticalSpacing: Space.s) {
            GridRow {
                Color.clear.frame(width: 1, height: 1).gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(glance.days.indices, id: \.self) { i in
                    Text(glance.days[i].formatted(.dateTime.weekday(.narrow)))
                        .textStyle(.caption)
                        .foregroundStyle(isToday(i) ? Palette.ink : Palette.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            ForEach(glance.rows) { row in
                GridRow {
                    Image(systemName: row.symbol).font(.footnote).foregroundStyle(Palette.ink)
                        .gridColumnAlignment(.leading)
                    ForEach(row.values.indices, id: \.self) { i in
                        Text(row.values[i].map(row.text) ?? Format.missing)
                            .textStyle(.footnote).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(row.values[i] == nil ? Palette.inkSecondary : Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.top, Space.xs)
    }

    /// Accessibility sizes: one line a day, newest first, so nothing has to shrink.
    private var list: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(glance.days.indices.reversed(), id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(glance.days[i].formatted(.dateTime.weekday(.wide).day())).textStyle(.subheadline)
                        .foregroundStyle(Palette.ink)
                    Text(glance.rows.map { row in
                        let value = row.values[i].map(row.text) ?? Format.missing
                        return "\(row.id) \(value)\(row.unit.map { " \($0)" } ?? "")"
                    }.joined(separator: " · "))
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Recovery

/// Today's readiness (sleep, how you feel and heart data from Apple Health), resting heart
/// rate, HRV and the 7-night sleep average. Opens the Recovery page.
struct OverviewRecoveryCard: View {
    let snapshot: RecoverySnapshot.Result
    let restingHeartRate: [DatedValue]
    let hrv: [DatedValue]
    let onOpen: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onOpen()
        } label: {
            PastelCard(.lilac) {
                HStack {
                    Text("Recovery").textStyle(.headline).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(Palette.inkSecondary)
                        .accessibilityHidden(true)
                }
                HStack(alignment: .center, spacing: Space.m) {
                    ReadinessRing(level: snapshot.assessment.level, size: 92, lineWidth: 9)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(RecoveryView.headline(snapshot.assessment.proposal)).textStyle(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        if let reason = RecoveryView.mainReason(snapshot) {
                            Text(reason).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Palette.ink)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.l) { figures }
                    VStack(alignment: .leading, spacing: Space.s) { figures }
                }
                .padding(.top, Space.xs)
            }
        }
        .buttonStyle(.plain)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityHint("Opens Recovery")
        .accessibilityIdentifier("overview.glance.recovery")
    }

    @ViewBuilder
    private var figures: some View {
        figure("Resting HR", restingHeartRate.last?.value, unit: "bpm", decimals: 0)
        figure("HRV", hrv.last?.value, unit: "ms", decimals: 0)
        figure("Sleep, 7 nights", snapshot.week.averageAsleepSeconds.map { $0 / 3600 }, unit: "h", decimals: 1)
    }

    private func figure(_ label: String, _ value: Double?, unit: String, decimals: Int) -> some View {
        MovementFigure(label: label, value: value.map { Format.number($0, decimals: decimals) } ?? Format.missing,
                       unit: value == nil ? nil : unit)
    }
}

// MARK: - Weight

/// Latest weigh-in, the weekly change from the 7-day average, the gap to the first milestone,
/// and the last 90 days as dots under the average line.
struct OverviewWeightCard: View {
    /// kg, oldest first, at least one.
    let weighIns: [DatedValue]
    let milestoneKg: Double?
    let metric: Bool
    let now: Date

    private var unit: String { metric ? "kg" : "lb" }
    private func shown(_ kg: Double) -> Double { metric ? kg : Units.pounds(kilograms: kg) }

    var body: some View {
        let trend = Trends.weightTrend(weighIns, asOf: now, calendar: .current)
        let start = Calendar.current.date(byAdding: .day, value: -90, to: now) ?? now
        let recent = weighIns.filter { $0.date >= start }
        PastelCard(.blush) {
            Text("Weight").textStyle(.headline).accessibilityAddTraits(.isHeader)
            if let latest = weighIns.last {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.l) { figures(latest: latest.value, trend: trend) }
                    VStack(alignment: .leading, spacing: Space.s) { figures(latest: latest.value, trend: trend) }
                }
                if recent.count >= 2 {
                    chart(recent: recent, average: trend.movingAverage.filter { $0.date >= start })
                }
                Text("Last weigh-in \(latest.date.formatted(.relative(presentation: .named)))")
                    .textStyle(.caption).foregroundStyle(Palette.inkSecondary)
            }
        }
        .accessibilityIdentifier("overview.glance.weight")
    }

    @ViewBuilder
    private func figures(latest: Double, trend: WeightTrend) -> some View {
        MovementFigure(label: "Latest", value: Format.number(shown(latest), decimals: metric ? 1 : 0), unit: unit)
        if let change = trend.weeklyChangeKg {
            let value = shown(change)
            MovementFigure(label: "Per week", value: (value > 0 ? "+" : "") + Format.number(value, decimals: 1), unit: unit)
        }
        if let milestone = milestoneKg, abs(latest - milestone) >= 0.05 {
            MovementFigure(label: "To milestone", value: Format.number(abs(shown(latest) - shown(milestone)), decimals: 1), unit: unit)
        }
    }

    private func chart(recent: [DatedValue], average: [DatedValue]) -> some View {
        Chart {
            ForEach(recent.indices, id: \.self) { i in
                PointMark(x: .value("Date", recent[i].date), y: .value("Weight", shown(recent[i].value)))
                    .foregroundStyle(Palette.inkSecondary)
                    .symbolSize(24)
            }
            ForEach(average.indices, id: \.self) { i in
                LineMark(x: .value("Date", average[i].date), y: .value("Average", shown(average[i].value)))
                    .foregroundStyle(Palette.success)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .frame(height: 120)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weigh-ins over the last 90 days, with the 7-day average")
    }
}
