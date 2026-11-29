import SwiftUI
import SwiftData
import FormCore

/// Weight trend, pushed from You. Hero on the canvas, one insight, the chart. It does not own
/// a NavigationStack; `YouView` does, and handles the weigh-in and weekly-review requests.
struct JourneyView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \WeightLog.date) private var logs: [WeightLog]
    @Query(sort: \MealLog.day) private var meals: [MealLog]
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]
    @State private var range: TimeRange = .month
    @State private var showAddWeight = false

    enum TimeRange: String, CaseIterable, Identifiable {
        case month = "4W", quarter = "3M", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .month: 28
            case .quarter: 90
            case .all: nil
            }
        }
    }

    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    private var weights: [DatedValue] {
        logs.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
    }

    private var trend: WeightTrend { Trends.weightTrend(weights, asOf: .now, calendar: calendar) }

    private var visible: [DatedValue] {
        guard let days = range.days, let start = calendar.date(byAdding: .day, value: -days, to: .now) else { return weights }
        return weights.filter { $0.date >= start }
    }

    private var milestone: Milestone? {
        model.plan?.milestones.first { $0.percent == model.profile?.milestonePercent } ?? model.plan?.milestones.first
    }

    /// Days with food logs (the insight checks logging consistency). Demo uses the sample series.
    private var loggedDays: [Date] {
        if model.isDemo { return DemoSeries.dailyKcal(calendar: calendar).map(\.date) }
        return meals.filter { [.eaten, .partial, .replaced].contains($0.status) }.map(\.day)
    }

    var body: some View {
        let trend = self.trend
        ScreenScroll(funFact: .you) {
            summary(trend)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                insight(trend)
                weightPanel(trend)
            }
        }
        .navigationTitle("Weight")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add a weigh-in", systemImage: "plus") {
                    Haptics.tap()
                    showAddWeight = true
                }
                    .canvasBarButton()
                    .accessibilityIdentifier("journey.addWeight")
            }
        }
        .sheet(isPresented: $showAddWeight) {
            AddWeightSheet(lastKg: weights.last?.value ?? model.profile?.weightKg, isDemo: model.isDemo, metric: metric)
                .formSheetStyle(detents: [.medium, .large])
        }
    }

    private func summary(_ trend: WeightTrend) -> some View {
        let current = trend.latestAverageKg
        let start = model.profile?.weightKg
        return VStack(alignment: .leading, spacing: Space.l) {
            DemoBanner()
            JourneyHero(
                currentKg: current,
                sinceStartKg: current.flatMap { c in start.map { c - $0 } },
                weeklyKg: trend.weeklyChangeKg,
                milestone: milestone,
                progress: BodyMath.milestoneProgress(startKg: start, currentKg: current, targetKg: milestone?.targetKg),
                weeksToGoal: current.flatMap { c in
                    milestone.flatMap { Trends.weeksToTarget(currentKg: c, targetKg: $0.targetKg, weeklyChangeKg: trend.weeklyChangeKg) }
                },
                metric: metric)
                .accessibilityIdentifier("journey.hero")
            JourneyBodyCard(start: startSize, current: currentSize(trend), metric: metric)
        }
    }

    // MARK: Body figure

    /// Start: the profile (or first weigh-in) and the first measured sites. Only real values;
    /// anything missing leaves the figure neutral there.
    private var startSize: BodySize? {
        let kg = model.profile?.weightKg ?? weights.first?.value
        let waist = model.profile?.waistCm ?? first(\.waistCm)
        guard kg != nil || waist != nil else { return nil }
        return BodySize(heightCm: model.profile?.heightCm, weightKg: kg,
                        chestCm: first(\.chestCm), waistCm: waist, hipsCm: first(\.hipsCm))
    }

    /// Current: the latest 7-day average (or weigh-in) and the latest measured sites.
    private func currentSize(_ trend: WeightTrend) -> BodySize? {
        let kg = trend.latestAverageKg ?? weights.last?.value
        let waist = last(\.waistCm)
        guard kg != nil || waist != nil else { return nil }
        return BodySize(heightCm: model.profile?.heightCm, weightKg: kg ?? startSize?.weightKg,
                        chestCm: last(\.chestCm), waistCm: waist ?? model.profile?.waistCm, hipsCm: last(\.hipsCm))
    }

    private func first(_ site: KeyPath<BodyMeasurement, Double?>) -> Double? {
        measurements.lazy.compactMap { $0[keyPath: site] }.first
    }

    private func last(_ site: KeyPath<BodyMeasurement, Double?>) -> Double? {
        measurements.reversed().lazy.compactMap { $0[keyPath: site] }.first
    }

    /// The single most useful insight, as a pastel card.
    @ViewBuilder
    private func insight(_ trend: WeightTrend) -> some View {
        let top = DailyInsights.journey(JourneyInsightInput(
            trend: trend, expectedWeeklyLossKg: model.plan?.expectedWeeklyLossKg, weights: weights,
            loggedDays: loggedDays, now: .now, calendar: calendar)).first
        PastelCard(top?.kind == .watch ? .peach : .lemon) {
            Text(top?.headline ?? "Weigh in for 2 weeks to see your trend").textStyle(.headline)
            if let evidence = top?.evidence {
                Text(evidence).textStyle(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("journey.insights")
    }

    private var projection: [WeightTrendChart.ProjectionPoint] {
        let trend = self.trend
        guard let rate = trend.weeklyChangeKg, rate < 0, let last = trend.movingAverage.last else { return [] }
        return (0...6).compactMap { week in
            guard let d = calendar.date(byAdding: .day, value: week * 7, to: last.date) else { return nil }
            let w = Double(week)
            return .init(date: d, low: last.value + rate * 1.25 * w, high: last.value + rate * 0.75 * w)
        }
    }

    private func weightPanel(_ trend: WeightTrend) -> some View {
        Panel(title: "Trend") {
            Picker("Range", selection: $range.animation(Motion.step)) {
                ForEach(TimeRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: range) { Haptics.selection() }
            .accessibilityIdentifier("journey.range")
            ContentStateView(state: visible.count < 2 ? .empty : .loaded(visible),
                             emptyTitle: "Two weigh-ins start a line") { points in
                WeightTrendChart(points: points,
                                 movingAverage: trend.movingAverage.filter { $0.date >= (points.first?.date ?? .distantPast) },
                                 milestoneKg: milestone?.targetKg,
                                 projection: projection)
                    .accessibilityIdentifier("journey.weightChart")
            }
        }
    }
}

struct AddWeightSheet: View {
    @Environment(\.surfaceTone) private var tone
    let isDemo: Bool
    let metric: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// The weight in the unit shown (kg or lb). Set in init so the stepper haptic does not play on appear.
    @State private var value: Double
    @State private var date = Date.now

    init(lastKg: Double?, isDemo: Bool, metric: Bool = true) {
        self.isDemo = isDemo
        self.metric = metric
        let kg = lastKg ?? 70
        _value = State(initialValue: metric ? kg : Units.pounds(kilograms: kg))
    }

    private var kg: Double { metric ? value : Units.kilograms(pounds: value) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.l) {
                Numeral(value: Format.number(value, decimals: 1), unit: metric ? "kg" : "lb", style: .numeralHero)
                    .animation(Motion.number, value: value)
                Stepper("Weight", value: $value, in: metric ? 30...350 : 66...772, step: 0.1).labelsHidden()
                    .stepperFeedback(value)
                    .accessibilityValue("\(Format.number(value, decimals: 1)) \(metric ? "kilograms" : "pounds")")
                DatePicker("When", selection: $date, in: ...Date.now)
                    .onChange(of: date) { Haptics.selection() }
                Label("Your plan follows the 7-day average", systemImage: "waveform.path.ecg")
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
                Spacer()
            }
            .padding(Space.gutter)
            .tone(.panel)
            .background(Palette.surface)
            .navigationTitle("Weigh-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Haptics.press()
                        context.insert(WeightLog(date: date, kg: (kg * 10).rounded() / 10, source: isDemo ? .demo : .manual))
                        try? context.save()
                        dismiss()
                    }
                    .accessibilityIdentifier("weight.save")
                }
            }
        }
    }
}
