import SwiftUI
import Charts
import Accessibility
import FormCore

/// One pastel insight card. Numbers first, one short sentence, a small chart that VoiceOver reads.
struct OverviewInsightCard: View {
    let card: OverviewCard
    let onViewSummary: @MainActor () -> Void

    var body: some View {
        PastelCard(pastel) {
            VStack(alignment: .leading, spacing: Space.s) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("overview.card.\(card.id)")
    }

    private var pastel: Pastel {
        switch card {
        case .todayVsUsual: .pistachio
        case .weekSteps: .lemon
        case .yearSteps: .peach
        case .water: .sky
        case .stepCapsules: .blush
        case .sleep: .lilac
        case .protein: .mint
        }
    }

    @ViewBuilder
    private var content: some View {
        switch card {
        case .todayVsUsual(let c): TodayVsUsualCard(card: c)
        case .weekSteps(let c): WeekStepsCard(card: c)
        case .yearSteps(let c): YearStepsCard(card: c)
        case .water(let c): WaterWeekCard(card: c)
        case .stepCapsules(let c): StepCapsulesCard(card: c, onViewSummary: onViewSummary)
        case .sleep(let c): SleepCard(card: c)
        case .protein(let c): ProteinCard(card: c)
        }
    }
}

/// Big number with a small unit, the card's lead.
private struct CardNumber: View {
    let value: String
    let unit: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            Text(value).textStyle(.numeralLarge).lineLimit(1).minimumScaleFactor(0.5)
            if let unit { Text(unit).textStyle(.callout).foregroundStyle(Palette.inkSecondary) }
        }
        .foregroundStyle(Palette.ink)
    }
}

private func weekdayLabels(_ dates: [Date]) -> [String] {
    dates.map { String($0.formatted(.dateTime.weekday(.narrow))) }
}

// MARK: Today vs usual

private struct TodayVsUsualCard: View {
    let card: OverviewCard.TodayVsUsual

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                CardNumber(value: Format.number(card.today.last ?? 0), unit: nil)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("Your usual").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                Text(Format.number(card.usual[card.hour])).textStyle(.numeralMedium).foregroundStyle(Palette.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        TodayVsUsualChart(card: card)
            .frame(height: 120)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TodayVsUsualChart: View {
    let card: OverviewCard.TodayVsUsual

    var body: some View {
        Chart {
            ForEach(Array(card.usual.enumerated()), id: \.offset) { h, v in
                LineMark(x: .value("Hour", h + 1), y: .value("Steps", v), series: .value("Series", "Usual"))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))
                    .interpolationMethod(.monotone)
            }
            ForEach(Array(card.today.enumerated()), id: \.offset) { h, v in
                LineMark(x: .value("Hour", h + 1), y: .value("Steps", v), series: .value("Series", "Today"))
                    .foregroundStyle(Palette.ink)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = card.today.last {
                PointMark(x: .value("Hour", card.today.count), y: .value("Steps", last))
                    .foregroundStyle(Palette.ink)
                    .symbolSize(60)
            }
        }
        .chartXScale(domain: 0...24)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [0, 12, 24]) { value in
                AxisValueLabel {
                    if let h = value.as(Int.self) { Text(OverviewInsights.hourLabel(h)).textStyle(.caption) }
                }
            }
        }
        .chartLegend(.hidden)
        .accessibilityChartDescriptor(TodayVsUsualDescriptor(card: card))
        .accessibilityLabel("Steps today against your usual by hour")
    }
}

private struct TodayVsUsualDescriptor: AXChartDescriptorRepresentable {
    let card: OverviewCard.TodayVsUsual

    func makeChartDescriptor() -> AXChartDescriptor {
        let top = max(card.usual.max() ?? 1, card.today.max() ?? 1, 1)
        let x = AXNumericDataAxisDescriptor(title: "Hour", range: 0...24, gridlinePositions: []) { OverviewInsights.hourLabel(Int($0)) }
        let y = AXNumericDataAxisDescriptor(title: "Steps", range: 0...top, gridlinePositions: []) { "\(Format.number($0)) steps" }
        let today = AXDataSeriesDescriptor(name: "Today", isContinuous: true,
                                           dataPoints: card.today.enumerated().map { AXDataPoint(x: Double($0.offset + 1), y: $0.element) })
        let usual = AXDataSeriesDescriptor(name: "Your usual", isContinuous: true,
                                           dataPoints: card.usual.enumerated().map { AXDataPoint(x: Double($0.offset + 1), y: $0.element) })
        return AXChartDescriptor(title: "Steps today against your usual", summary: card.sentence, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [today, usual])
    }
}

// MARK: Week steps

private struct WeekStepsCard: View {
    let card: OverviewCard.WeekSteps

    var body: some View {
        Text("Average steps").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
        CardNumber(value: Format.number(card.average), unit: "a day")
        CapsuleBarChart(values: card.days.map { $0?.value }, labels: weekdayLabels(card.dates),
                        highlightIndex: card.days.indices.last, goal: card.average, unit: "steps", format: { Format.compact($0) })
            .frame(height: 130)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Year

private struct YearStepsCard: View {
    let card: OverviewCard.YearSteps

    var body: some View {
        Text("This year against last").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
        let top = max(card.average, card.previousAverage, 1)
        VStack(alignment: .leading, spacing: Space.m) {
            yearRow(year: card.year, value: card.average, top: top, emphasised: true)
            yearRow(year: card.year - 1, value: card.previousAverage, top: top, emphasised: false)
        }
        Spacer(minLength: 0)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func yearRow(year: Int, value: Double, top: Double, emphasised: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(Format.number(value)).textStyle(emphasised ? .numeralMedium : .headline)
                Text("steps a day").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
            }
            Capsule()
                .fill(emphasised ? Palette.ink : Palette.ink.opacity(0.18))
                .frame(height: 28)
                .overlay(alignment: .leading) {
                    Text(String(year)).textStyle(.caption).foregroundStyle(emphasised ? Color.white : Palette.ink)
                        .padding(.leading, Space.s)
                }
                .containerRelativeFrame(.horizontal) { width, _ in max(width * 0.75 * CGFloat(value / top), 72) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(String(year)), \(Format.number(value)) steps a day")
    }
}

// MARK: Water

private struct WaterWeekCard: View {
    let card: OverviewCard.WaterWeek

    var body: some View {
        CardNumber(value: Format.number(card.average / 1000, decimals: 1), unit: "L a day")
        Text("Average water, last 7 days").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
        CapsuleBarChart(values: card.days.map { $0.map { $0 / 1000 } }, labels: weekdayLabels(card.dates),
                        highlightIndex: card.days.indices.last, unit: "litres", format: { Format.number($0, decimals: 1) })
            .frame(height: 130)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Capsules

private struct StepCapsulesCard: View {
    let card: OverviewCard.StepCapsules
    let onViewSummary: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        Text(card.sentence).textStyle(.headline).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(Array(card.dates.enumerated()), id: \.offset) { i, date in
                VStack(spacing: Space.xxs) {
                    Capsule()
                        .fill(Palette.ink.opacity(0.12))
                        .overlay(alignment: .bottom) {
                            GeometryReader { geo in
                                let f = CGFloat(grown ? (card.fractions[i] ?? 0) : 0)
                                Capsule()
                                    .fill(Palette.ink)
                                    .frame(height: f > 0 ? max(geo.size.width, geo.size.height * f) : 0)
                                    .frame(maxHeight: .infinity, alignment: .bottom)
                            }
                        }
                        .frame(maxWidth: 30)
                    Text(date.formatted(.dateTime.weekday(.narrow))).textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(i, date))
            }
        }
        .frame(height: 140)
        .onAppear {
            withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { grown = true }
        }
        Button(action: onViewSummary) {
            Label("View summary", systemImage: "chevron.right")
                .labelStyle(TrailingIconLabel())
                .textStyle(.headline)
                .padding(.horizontal, Space.m)
                .frame(minHeight: Size.minTouch)
                .background(Capsule().fill(Palette.ink))
                .foregroundStyle(Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("overview.viewSummary")
    }

    private func label(_ i: Int, _ date: Date) -> String {
        let day = date.formatted(.dateTime.weekday(.wide))
        guard let steps = card.steps[i] else { return "\(day), no data" }
        return "\(day), \(Format.number(steps)) steps\(steps >= card.goal ? ", goal reached" : "")"
    }
}

/// "View summary >" with the chevron after the title.
struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xxs) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

// MARK: Sleep

private struct SleepCard: View {
    let card: OverviewCard.SleepConsistency

    var body: some View {
        Text("Sleep, last 2 weeks").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
        CardNumber(value: Format.number(card.averageHours, decimals: 1), unit: "h a night")
        HStack(spacing: Space.xxs) {
            ForEach(0..<card.nights, id: \.self) { i in
                Capsule()
                    .fill(i < card.nightsInRange ? Palette.ink : Palette.ink.opacity(0.18))
                    .frame(height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.nightsInRange) of \(card.nights) nights in range")
        Spacer(minLength: 0)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Protein

private struct ProteinCard: View {
    let card: OverviewCard.ProteinDays

    var body: some View {
        Text("Protein days").textStyle(.caption).foregroundStyle(Palette.inkSecondary)
        CardNumber(value: "\(card.daysHit)", unit: "of \(card.loggedDays) days")
        HStack(spacing: Space.xs) {
            ForEach(0..<card.loggedDays, id: \.self) { i in
                Image(systemName: i < card.daysHit ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(i < card.daysHit ? Palette.ink : Palette.inkSecondary)
            }
        }
        .accessibilityHidden(true)
        Spacer(minLength: 0)
        Text(card.sentence).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Week summary sheet

/// "View summary": this week's steps day by day, from the capsules card.
struct OverviewWeekSummary: View {
    let card: OverviewCard.StepCapsules
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("This week").textStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                CapsuleBarChart(values: card.steps, labels: weekdayLabels(card.dates),
                                highlightIndex: card.steps.lastIndex { $0 != nil }, goal: card.goal,
                                unit: "steps", format: { Format.compact($0) })
                    .frame(height: 220)
                GroupedPanel(nil) {
                    ForEach(Array(card.dates.enumerated()), id: \.offset) { i, date in
                        HStack {
                            Text(date.formatted(.dateTime.weekday(.wide))).textStyle(.body)
                            Spacer()
                            Text(card.steps[i].map { Format.number($0) } ?? Format.missing)
                                .textStyle(.headline).monospacedDigit()
                            if let s = card.steps[i], s >= card.goal {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success)
                                    .accessibilityLabel("Goal reached")
                            }
                        }
                        .frame(minHeight: 48)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("Goal \(Format.number(card.goal)) steps. Steps from Apple Health.")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            .padding(Space.gutter)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}
