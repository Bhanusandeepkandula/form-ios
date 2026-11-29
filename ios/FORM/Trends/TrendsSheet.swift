import SwiftUI
import SwiftData
import FormCore

/// Trends for one tracker, opened from the page's round trends button: a period picker in the
/// title (Day, Week, Month, Year), then one row per metric with the big value on the left and
/// its average on the right, separated by dashed rules. Year adds month-by-month capsules, this
/// year against the same stretch of last year, and the best month and day. Free for everyone.
/// Missing data shows a dash, never a zero. Sits on the tracker's own canvas (night for Sleep).
///
///     .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .steps) }
///
/// `extras` (optional) sits under the rows, above the sources: a tracker's insight cards or links
/// that should leave the page's first screen. It is drawn on the tracker's tone.
struct TrendsSheet<Extras: View>: View {
    let tracker: Tracker
    private let extras: Extras

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var period: TrendPeriod
    @State private var data: TrendsData?

    init(tracker: Tracker, period: TrendPeriod = .week, @ViewBuilder extras: () -> Extras) {
        self.tracker = tracker
        self.extras = extras()
        _period = State(initialValue: period)
    }

    private var calendar: Calendar { .current }
    private var tone: SurfaceTone { tracker.tone }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                if let data {
                    content(data, now: .now)
                } else {
                    ProgressView()
                        .tint(tone.ink)
                        .frame(maxWidth: .infinity, minHeight: 240)
                        .accessibilityLabel("Loading trends")
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xxl)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .tone(tone)
        .background {
            ZStack {
                tone.background
                if tracker.usesNightCanvas { GlowBackground(.dusk) }
            }
            .ignoresSafeArea()
        }
        // System menus and alerts are white: they take the panel accent, never the canvas one.
        .tint(Palette.panelAccent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.sheet)
        .presentationBackground(tone.background)
        .sensoryFeedback(.selection, trigger: period)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: period)
        .task { data = await TrendsLoader.load(tracker, model: model, context: context) }
        .accessibilityIdentifier("trends.sheet")
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Label(tracker.title, systemImage: tracker.symbol)
                    .textStyle(.headline)
                    .foregroundStyle(tone.ink2)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) { titleWord; periodMenu }
                    VStack(alignment: .leading, spacing: Space.xxs) { titleWord; periodMenu }
                }
            }
            .accessibilityElement(children: .contain)
            Spacer(minLength: 0)
            GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                .accessibilityIdentifier("trends.close")
        }
    }

    private var titleWord: some View {
        Text("Trend")
            .textStyle(.title)
            .foregroundStyle(tone.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var periodMenu: some View {
        Menu {
            Picker("Period", selection: $period) {
                ForEach(TrendPeriod.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: Space.xs) {
                Text(phrase(period)).textStyle(.title).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.headline)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(tone.ink)
            .frame(minHeight: Size.minTouch)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Period")
        .accessibilityValue(period.title)
        .accessibilityHint("Choose day, week, month or year")
        .accessibilityIdentifier("trends.period")
    }

    private func phrase(_ period: TrendPeriod) -> String {
        switch period {
        case .day: tracker == .sleep ? "last night" : "today"
        case .week: "this week"
        case .month: "this month"
        case .year: "this year"
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ data: TrendsData, now: Date) -> some View {
        let rows = makeRows(data, now: now)
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { DashedHairline() }
                TrendRowView(row: row)
            }
        }
        if period == .year, let primary = data.primary {
            DashedHairline()
            YearSection(metric: primary, bestWord: data.bestWord, now: now, calendar: calendar)
        }
        extras
        footnotes(data)
    }

    private func footnotes(_ data: TrendsData) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(data.source)
            if let note = data.rule?.note { Text(note) }
            Text("Days without data are left out of averages, never counted as zero.")
            DemoBanner()
        }
        .textStyle(.footnote)
        .foregroundStyle(tone.ink2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Space.xs)
    }

    // MARK: Rows

    private func makeRows(_ data: TrendsData, now: Date) -> [TrendRow] {
        let interval = TrendsReport.interval(period, now: now, calendar: calendar)
        let baseline = TrendsReport.baselineInterval(period, now: now, calendar: calendar)
        var rows = data.metrics.map { metricRow($0, interval: interval, baseline: baseline) }
        if let rule = data.rule, let metric = data.metrics.first(where: { $0.id == rule.metricID }) {
            rows.append(ruleRow(rule, metric: metric, interval: interval))
        }
        if let nights = data.nights {
            rows += sleepRows(nights, interval: interval, baseline: baseline, now: now)
        }
        return rows
    }

    private func metricRow(_ m: TrendsData.Metric, interval: DateInterval, baseline: DateInterval) -> TrendRow {
        let figure = TrendsReport.figure(m.daily, kind: m.kind, in: interval)
        let shown = figure.value.map(m.format)
        let estimated = m.estimatedDays.contains { $0 >= interval.start && $0 < interval.end }
        let label = period == .day ? (m.dayLabel ?? m.label) : m.label
        // Walking speed: the slowest to fastest day, with the period's average beside it.
        if m.showsRange, period != .day, let low = figure.low, let high = figure.high {
            let lo = m.format(low), hi = m.format(high), mean = figure.dailyAverage.map(m.format)
            return TrendRow(id: m.id, symbol: m.symbol, label: "\(m.label) range",
                            value: lo.value == hi.value ? hi.value : "\(lo.value) to \(hi.value)", unit: hi.unit,
                            side: mean?.value, sideUnit: mean?.unit, sideLabel: m.averageLabel,
                            provenance: estimated ? .estimated : nil)
        }
        // An average over the period would repeat the big number, so averaged metrics show how
        // many days it rests on instead.
        if m.kind == .mean, period != .day {
            return TrendRow(id: m.id, symbol: m.symbol, label: label, value: shown?.value, unit: shown?.unit,
                            side: figure.days > 0 ? "\(figure.days)" : nil, sideUnit: nil,
                            sideLabel: tracker == .sleep || m.id == "sleep" ? "Nights" : "Days with data",
                            provenance: estimated ? .estimated : nil)
        }
        let average = TrendsReport.figure(m.daily, kind: m.kind, in: baseline).dailyAverage.map(m.format)
        return TrendRow(id: m.id, symbol: m.symbol, label: label, value: shown?.value, unit: shown?.unit,
                        side: average?.value, sideUnit: average?.unit,
                        sideLabel: period == .day ? "7-day average" : m.averageLabel,
                        provenance: estimated ? .estimated : nil)
    }

    private func ruleRow(_ rule: TrendsData.DayRule, metric: TrendsData.Metric, interval: DateInterval) -> TrendRow {
        guard let test = rule.test else {
            return TrendRow(id: "rule", symbol: rule.symbol, label: rule.label, value: nil, unit: nil,
                            side: nil, sideUnit: nil, sideLabel: "Of logged days", provenance: nil)
        }
        let count = TrendsReport.daysMeeting(metric.daily, in: interval, test)
        guard count.days > 0 else {
            return TrendRow(id: "rule", symbol: rule.symbol, label: rule.label, value: nil, unit: nil,
                            side: nil, sideUnit: nil, sideLabel: "Of logged days", provenance: nil)
        }
        let percent = Int((Double(count.met) / Double(count.days) * 100).rounded())
        return TrendRow(id: "rule", symbol: rule.symbol, label: rule.label, value: "\(count.met)",
                        unit: "of \(count.days) \(count.days == 1 ? "day" : "days")",
                        side: "\(percent)", sideUnit: "%", sideLabel: "Of logged days", provenance: nil)
    }

    /// Bedtime and how steady it is. On the Day view consistency looks at the last week of nights,
    /// since one night has no spread.
    private func sleepRows(_ nights: [SleepNight], interval: DateInterval, baseline: DateInterval, now: Date) -> [TrendRow] {
        let window = period == .day ? DateInterval(start: baseline.start, end: interval.end) : interval
        let bed = TrendsReport.bedtime(nights, in: interval)
        let spread = TrendsReport.bedtime(nights, in: window)
        let counted = nights.filter { $0.bedtime != nil && $0.night >= window.start && $0.night < window.end }.count
        return [
            TrendRow(id: "bedtime", symbol: "bed.double.fill", label: period == .day ? "Bedtime" : "Average bedtime",
                     value: bed.averageMinutes.map { clock($0, now: now) }, unit: nil,
                     side: spread.spreadMinutes.map { "± \(Int($0.rounded()))" }, sideUnit: "min",
                     sideLabel: period == .day ? "Spread, last 8 nights" : "Spread", provenance: nil),
            TrendRow(id: "consistency", symbol: "metronome.fill", label: "Consistency",
                     value: spread.consistency?.shortTitle, unit: nil,
                     side: counted > 0 ? "\(counted)" : nil, sideUnit: nil,
                     sideLabel: period == .day ? "Nights, last 8" : "Nights", provenance: nil),
        ]
    }

    private func clock(_ minutesAfterMidnight: Double, now: Date) -> String {
        let date = calendar.startOfDay(for: now).addingTimeInterval(minutesAfterMidnight.rounded() * 60)
        return date.formatted(date: .omitted, time: .shortened)
    }
}

extension TrendsSheet where Extras == EmptyView {
    init(tracker: Tracker, period: TrendPeriod = .week) {
        self.init(tracker: tracker, period: period) { EmptyView() }
    }
}

// MARK: - Row

struct TrendRow: Identifiable {
    let id: String
    let symbol: String
    let label: String
    let value: String?
    let unit: String?
    let side: String?
    let sideUnit: String?
    let sideLabel: String
    let provenance: Provenance?
}

/// Big value with its unit over the label and icon, the average on the right. Stacks at
/// accessibility sizes. A missing value is a dash (VoiceOver: "No data").
private struct TrendRowView: View {
    let row: TrendRow
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.s))
        layout {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Numeral(value: row.value ?? Format.missing, unit: row.value == nil ? nil : row.unit, style: .numeralLarge)
                HStack(spacing: Space.xs) {
                    Image(systemName: row.symbol)
                        .font(.subheadline)
                        .foregroundStyle(tone.accent)
                        .accessibilityHidden(true)
                    Text(row.label).textStyle(.subheadline).foregroundStyle(tone.ink)
                    if let provenance = row.provenance { ProvenanceTag(provenance: provenance) }
                }
            }
            if !stacked { Spacer(minLength: Space.s) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                Numeral(value: row.side ?? Format.missing, unit: row.side == nil ? nil : row.sideUnit, style: .headline)
                Text(row.sideLabel)
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
                    .multilineTextAlignment(stacked ? .leading : .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.label)
        .accessibilityValue(spoken)
        .accessibilityIdentifier("trends.row.\(row.id)")
    }

    private var spoken: String {
        let main = row.value.map { [$0, row.unit].compactMap { $0 }.joined(separator: " ") } ?? "No data"
        let side = row.side.map { [$0, row.sideUnit].compactMap { $0 }.joined(separator: " ") } ?? "no data"
        let estimate = row.provenance == .estimated ? ", estimated" : ""
        return "\(main)\(estimate). \(row.sideLabel), \(side)"
    }
}

// MARK: - Year

/// Month by month capsules (this month highlighted, tap a bar to read it), this year against the
/// same stretch of last year in words with an arrow, and the best month and day.
private struct YearSection: View {
    let metric: TrendsData.Metric
    let bestWord: String
    let now: Date
    let calendar: Calendar

    @Environment(\.surfaceTone) private var tone

    var body: some View {
        let year = TrendsReport.year(metric.daily, now: now, calendar: calendar)
        VStack(alignment: .leading, spacing: Space.l) {
            // Section title to its content: 12 pt, like every other titled section.
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Month by month")
                    .textStyle(.sectionTitle)
                    .foregroundStyle(tone.ink)
                    .accessibilityAddTraits(.isHeader)
                CapsuleBarChart(values: year.months, labels: calendar.shortMonthSymbols,
                                highlightIndex: year.currentMonth, unit: metric.chartUnit, format: metric.chartFormat)
                    .frame(height: 260)
                    .accessibilityIdentifier("trends.year.chart")
            }
            comparison(year)
            VStack(spacing: 0) {
                DashedHairline()
                TrendRowView(row: bestMonth(year))
                DashedHairline()
                TrendRowView(row: bestDay(year))
            }
        }
        .padding(.top, Space.l)
    }

    private func comparison(_ year: TrendsReport.Year) -> some View {
        let (symbol, words): (String, String) = switch year.change {
        case .up(let p): ("arrow.up.right", "Up \(p)% on this time last year")
        case .down(let p): ("arrow.down.right", "Down \(p)% on this time last year")
        case .same: ("equal", "Level with this time last year")
        case nil: ("calendar", "Needs a week of data in both years to compare")
        }
        var detail: String?
        if year.change != nil, let this = year.thisYearAverage, let last = year.lastYearAverage {
            detail = "\(metric.chartFormat(this)) vs \(metric.chartFormat(last)) \(metric.chartUnit)"
        }
        return HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tone.onAccent)
                .frame(width: Size.minTouch, height: Size.minTouch)
                .background(Circle().fill(tone.accent))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("This year vs last year").textStyle(.callout).foregroundStyle(tone.ink2)
                Text(words).textStyle(.headline).foregroundStyle(tone.ink)
                if let detail { Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trends.year.change")
    }

    private func bestMonth(_ year: TrendsReport.Year) -> TrendRow {
        let value = year.bestMonth.flatMap { year.months[$0] }
        return TrendRow(id: "bestMonth", symbol: "calendar", label: "\(bestWord) month",
                        value: year.bestMonth.map { calendar.monthSymbols[$0] }, unit: nil,
                        side: value.map(metric.chartFormat), sideUnit: nil,
                        sideLabel: metric.chartUnit.isEmpty ? "Daily average" : metric.chartUnit.capitalizedFirst,
                        provenance: nil)
    }

    private func bestDay(_ year: TrendsReport.Year) -> TrendRow {
        let shown = year.bestDay.map { metric.format($0.value) }
        return TrendRow(id: "bestDay", symbol: "star.fill", label: "\(bestWord) day",
                        value: year.bestDay.map { $0.date.formatted(.dateTime.day().month(.abbreviated)) }, unit: nil,
                        side: shown?.value, sideUnit: shown?.unit, sideLabel: "That day", provenance: nil)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
