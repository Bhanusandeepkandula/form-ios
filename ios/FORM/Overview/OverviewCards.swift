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
            VStack(alignment: .leading, spacing: Space.s) {
                OverviewCardHeader(symbol: symbol, title: title)
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("overview.card.\(card.id)")
    }

    private var title: String {
        switch card {
        case .todayVsUsual: "Today vs your usual"
        case .weekSteps: "Steps this week"
        case .yearSteps: "This year"
        case .water: "Water"
        case .stepCapsules: "Step goal days"
        case .sleep: "Sleep"
        case .protein: "Protein"
        }
    }

    private var symbol: String {
        switch card {
        case .todayVsUsual: "figure.walk"
        case .weekSteps: "shoeprints.fill"
        case .yearSteps: "calendar"
        case .water: "drop.fill"
        case .stepCapsules: "checkmark.seal.fill"
        case .sleep: "moon.fill"
        case .protein: "fork.knife"
        }
    }

    private var pastel: Pastel {
        switch card {
        case .todayVsUsual: .pistachio
        case .weekSteps: .lemon
        case .yearSteps: .peach
        case .water: .mint
        case .stepCapsules: .blush
        case .sleep: .lilac
        case .protein: .sky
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

/// The top row of every insight card: the topic's symbol in a soft circle and its name.
struct OverviewCardHeader: View {
    let symbol: String
    let title: String
    /// The circle behind the symbol: a white wash on pastels, the panel grey on white.
    var chip: Color = .white.opacity(0.55)

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(chip))
            Text(title).textStyle(.headline)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Big number with a small unit, the card's lead, and an optional line saying what it is.
private struct CardNumber: View {
    let value: String
    let unit: String?
    var caption: String? = nil
    var color: Color = Palette.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(value).textStyle(.numeralLarge).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(color)
                if let unit { Text(unit).textStyle(.callout).foregroundStyle(Palette.inkSecondary) }
            }
            if let caption {
                Text(caption).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The one sentence at the foot of a card.
private struct CardFooter: View {
    let text: String

    var body: some View {
        Text(text).textStyle(.callout).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private func weekdayLabels(_ dates: [Date]) -> [String] {
    dates.map { String($0.formatted(.dateTime.weekday(.narrow))) }
}

// MARK: Today vs usual

private struct TodayVsUsualCard: View {
    let card: OverviewCard.TodayVsUsual

    var body: some View {
        // One number (today); the usual is the dashed line and the sentence.
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(Format.number(card.today.last ?? 0)).textStyle(.numeralLarge)
                .lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Palette.success)
            Text("steps today").textStyle(.subheadline).foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today \(Format.number(card.today.last ?? 0)) steps, average by this hour \(Format.number(card.usual[card.hour]))")
        TodayVsUsualChart(card: card)
            .frame(minHeight: 120, maxHeight: .infinity)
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
                    .foregroundStyle(Palette.ink)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))
                    .interpolationMethod(.monotone)
            }
            ForEach(Array(card.today.enumerated()), id: \.offset) { h, v in
                LineMark(x: .value("Hour", h + 1), y: .value("Steps", v), series: .value("Series", "Today"))
                    .foregroundStyle(Palette.success)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = card.today.last {
                PointMark(x: .value("Hour", card.today.count), y: .value("Steps", last))
                    .foregroundStyle(Palette.success)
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

    private var values: [Double?] { card.days.map { $0?.value } }
    private var top: Double { max(values.compactMap { $0 }.max() ?? 0, card.average, 1) }

    var body: some View {
        CardNumber(value: Format.number(card.average), unit: "steps a day", caption: "Average over the last 7 days",
                   color: Palette.attention)
        GeometryReader { geo in
            let height = geo.size.height - 20
            let ruleY = height * (1 - CGFloat(card.average / top))
            ZStack(alignment: .topLeading) {
                bars(height: height)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: ruleY))
                    p.addLine(to: CGPoint(x: geo.size.width, y: ruleY))
                }
                .stroke(Palette.attention, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 5]))
            }
        }
        .frame(minHeight: 140, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Steps each day, average \(Format.number(card.average)) a day over the last 7 days")
        .accessibilityValue(dayList)
    }

    private func bars(height: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(Array(card.dates.enumerated()), id: \.offset) { i, date in
                let isToday = i == card.dates.count - 1
                VStack(spacing: Space.xxs) {
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(Palette.attention.opacity(isToday ? 1 : 0.28))
                        .frame(height: values[i].map { max(10, height * CGFloat($0 / top)) } ?? 4)
                    Text(date.formatted(.dateTime.weekday(.narrow))).textStyle(.caption)
                        .foregroundStyle(isToday ? Palette.ink : Palette.inkSecondary)
                        .frame(height: 16)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var dayList: String {
        card.dates.enumerated().map { i, date in
            "\(date.formatted(.dateTime.weekday(.wide))) \(values[i].map { Format.number($0) } ?? "no data")"
        }.joined(separator: ", ")
    }
}

// MARK: Year

private struct YearStepsCard: View {
    let card: OverviewCard.YearSteps

    var body: some View {
        let top = max(card.average, card.previousAverage, 1)
        CardNumber(value: Format.number(card.average), unit: "steps a day", caption: "\(String(card.year)) so far",
                   color: Palette.attention)
        VStack(alignment: .leading, spacing: Space.s) {
            bar(year: card.year, value: card.average, top: top, strong: true)
            bar(year: card.year - 1, value: card.previousAverage, top: top, strong: false)
        }
        .padding(.top, Space.xs)
        Spacer(minLength: 0)
        CardFooter(text: card.sentence)
    }

    private func bar(year: Int, value: Double, top: Double, strong: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Capsule()
                .fill(strong ? Palette.attention : Palette.ink.opacity(0.1))
                .frame(height: 34)
                .overlay(alignment: .leading) {
                    Text(String(year)).textStyle(.headline).foregroundStyle(strong ? Color.white : Palette.ink)
                        .padding(.leading, Space.m)
                }
                .containerRelativeFrame(.horizontal) { width, _ in max(width * 0.6 * CGFloat(value / top), 84) }
            Text(Format.compact(value)).textStyle(.subheadline).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(String(year)), \(Format.number(value)) steps a day")
    }
}

// MARK: Water

private struct WaterWeekCard: View {
    let card: OverviewCard.WaterWeek
    /// Follows the Water page's unit (litres or ounces), like the progress pager above.
    @AppStorage(WaterUnit.storageKey) private var unitRaw = WaterUnit.ml.rawValue

    var body: some View {
        let oz = WaterUnit(rawValue: unitRaw) == .oz
        let shown: @Sendable (Double) -> Double = { ml in oz ? ml / WaterUnit.mlPerOz : ml / 1000 }
        CardNumber(value: Format.number(shown(card.average), decimals: oz ? 0 : 1), unit: oz ? "oz a day" : "L a day",
                   caption: "Average on the days you logged this week")
        CapsuleBarChart(values: card.days.map { $0.map(shown) }, labels: weekdayLabels(card.dates),
                        highlightIndex: card.days.indices.last, unit: oz ? "ounces" : "litres",
                        format: { Format.number($0, decimals: oz ? 0 : 1) })
            .frame(minHeight: 130, maxHeight: .infinity)
    }
}

// MARK: Capsules

private struct StepCapsulesCard: View {
    let card: OverviewCard.StepCapsules
    let onViewSummary: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        let logged = card.steps.compactMap { $0 }
        let met = logged.filter { $0 >= card.goal }.count
        CardNumber(value: "\(met)", unit: "of \(logged.count) \(logged.count == 1 ? "day" : "days")",
                   caption: "At your \(Format.number(card.goal)) step goal this week")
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
        .frame(minHeight: 120, maxHeight: .infinity)
        .onAppear {
            withAnimation(Motion.resolve(Motion.fill, reduceMotion: reduceMotion)) { grown = true }
        }
        Button {
            Haptics.tap()
            onViewSummary()
        } label: {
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
        CardNumber(value: Format.number(card.averageHours, decimals: 1), unit: "h a night", caption: "Last 2 weeks")
        VStack(alignment: .leading, spacing: Space.xs) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xxs), count: 7), spacing: Space.xxs) {
                ForEach(0..<card.nights, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(i < card.nightsInRange ? Palette.ink : Palette.ink.opacity(0.14))
                        .frame(height: 26)
                }
            }
            Text("\(card.nightsInRange) of \(card.nights) nights in your range").textStyle(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(.top, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.nightsInRange) of \(card.nights) nights in range")
        Spacer(minLength: 0)
        CardFooter(text: card.sentence)
    }
}

// MARK: Protein

private struct ProteinCard: View {
    let card: OverviewCard.ProteinDays

    var body: some View {
        CardNumber(value: "\(card.daysHit)", unit: "of \(card.loggedDays) days", caption: "At your protein target")
        HStack(spacing: Space.xs) {
            ForEach(0..<card.loggedDays, id: \.self) { i in
                let hit = i < card.daysHit
                Image(systemName: hit ? "checkmark" : "minus")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(hit ? Color.white : Palette.inkSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(hit ? Palette.ink : Palette.ink.opacity(0.1)))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, Space.xs)
        .accessibilityHidden(true)
        Spacer(minLength: 0)
        CardFooter(text: card.sentence)
    }
}
