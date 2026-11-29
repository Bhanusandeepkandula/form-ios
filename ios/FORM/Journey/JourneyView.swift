import SwiftUI
import SwiftData
import FormCore

struct JourneyView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \WeightLog.date) private var logs: [WeightLog]
    @Query(sort: \MealLog.day) private var meals: [MealLog]
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]
    @AppStorage("body.lengthUnit") private var unitRaw = BodyLengthUnit.centimeters.rawValue
    @State private var range: TimeRange = .month
    @State private var showAddWeight = false
    @State private var showMeasure = false
    @State private var showPhotos = false
    @State private var showReview = false
    @State private var showHistory = false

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
    private var unit: BodyLengthUnit { BodyLengthUnit(rawValue: unitRaw) ?? .centimeters }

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

    /// Daily food totals. Demo mode uses the labelled sample series; real days without logs are absent.
    private var intake: [IntakeDay] {
        if model.isDemo {
            return DemoSeries.dailyKcal(calendar: calendar).map { IntakeDay(date: $0.date, kcal: $0.value, proteinG: nil) }
        }
        let eaten = meals.filter { [.eaten, .partial, .replaced].contains($0.status) }
        let grouped = Dictionary(grouping: eaten) { calendar.startOfDay(for: $0.day) }
        return grouped.map { day, entries in
            let ledger = DayLedger(entries: entries.map(\.entry))
            return IntakeDay(date: day, kcal: ledger.eatenKcal, proteinG: ledger.eatenProteinG)
        }
        .sorted { $0.date < $1.date }
    }

    private var dailyEnergy: [DatedValue] {
        intake.compactMap { day in day.kcal.map { DatedValue(date: day.date, value: $0) } }
    }

    var body: some View {
        let trend = self.trend
        let intake = self.intake
        NavigationStack {
            ScreenScroll {
                summary(trend)
            } content: {
                insightList(trend, intake: intake)
                weightPanel(trend)
                tiles(intake)
                energyPanel
                BodyJourneySection()
            }
            .navigationTitle("Journey")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle(headline(trend))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: { Image(systemName: "calendar") }
                        .accessibilityLabel("History")
                        .accessibilityIdentifier("journey.history")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddWeight = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add a weigh-in")
                        .accessibilityIdentifier("journey.addWeight")
                }
            }
            .navigationDestination(isPresented: $showReview) { WeeklyReviewView() }
            .navigationDestination(isPresented: $showHistory) { HistoryView() }
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                switch request {
                case .weighIn:
                    _ = PlatformRouter.shared.consumeRequest()
                    showAddWeight = true
                case .weeklyReview:
                    _ = PlatformRouter.shared.consumeRequest()
                    showReview = true
                default:
                    break
                }
            }
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet(lastKg: weights.last?.value ?? model.profile?.weightKg, isDemo: model.isDemo)
                    .formSheet()
            }
            .sheet(isPresented: $showMeasure) {
                AddMeasurementSheet(unit: unit, isDemo: model.isDemo).formSheet()
            }
            .sheet(isPresented: $showPhotos) {
                NavigationStack {
                    ProgressPhotosView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showPhotos = false }
                            }
                        }
                }
                .formSheet(detents: [.large])
            }
        }
    }

    private func headline(_ trend: WeightTrend) -> String {
        guard let w = trend.weeklyChangeKg else { return "Your trend starts here" }
        return w < -0.05 ? "Trending down" : (w > 0.05 ? "Up a little" : "Holding steady")
    }

    // MARK: Hero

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
                })
                .accessibilityIdentifier("journey.hero")
            QuickActionRow(actions: [
                QuickAction("Weigh", symbol: "scalemass") { showAddWeight = true },
                QuickAction("Measure", symbol: "ruler") { showMeasure = true },
                QuickAction("Photo", symbol: "camera") { showPhotos = true },
                QuickAction("Review", symbol: "calendar.badge.checkmark") { showReview = true },
            ])
        }
    }

    // MARK: Insights

    private func insightList(_ trend: WeightTrend, intake: [IntakeDay]) -> some View {
        let insights = DailyInsights.journey(JourneyInsightInput(
            trend: trend, expectedWeeklyLossKg: model.plan?.expectedWeeklyLossKg, weights: weights,
            loggedDays: intake.filter(\.isLogged).map(\.date), now: .now, calendar: calendar))
        return VStack(spacing: Space.s) {
            ForEach(insights) { insight in
                switch insight.topic {
                case .weighIns, .trend where trend.confidence == .insufficient:
                    InsightCard(insight, actionTitle: "Weigh in") { showAddWeight = true }
                case .trend where trend.isRapidLoss || trend.isPlateau:
                    InsightCard(insight, actionTitle: "Open review") { showReview = true }
                default:
                    InsightCard(insight)
                }
            }
        }
        .accessibilityIdentifier("journey.insights")
    }

    // MARK: Weight chart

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
        Panel(title: "Weight", subtitle: trendSubtitle(trend)) {
            Picker("Range", selection: $range.animation(Motion.step)) {
                ForEach(TimeRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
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

    private func trendSubtitle(_ trend: WeightTrend) -> String? {
        switch trend.confidence {
        case .insufficient: "Needs 2 weeks of weigh-ins"
        case .low: "Low confidence"
        case .moderate, .high: nil
        }
    }

    // MARK: Tiles

    private func tiles(_ intake: [IntakeDay]) -> some View {
        let waist = measurements.last(where: { $0.waistCm != nil && $0.provenance == .measured })?.waistCm
        let bodyFat = measurements.last(where: { $0.bodyFatPercent != nil && $0.provenance == .measured })?.bodyFatPercent
        let logged = intake.filter(\.isLogged).map(\.date)
        let streak = LoggingStats.streak(logged, now: .now, calendar: calendar)
        let average = LoggingStats.average(intake, lastDays: 7, now: .now, calendar: calendar)
        return TileGrid {
            NavigationLink { BodyMeasurementsView() } label: {
                ProvenanceStatTile(symbol: "ruler", value: waist.map { unit.fromCentimeters($0) }, decimals: 1,
                                   unit: unit.symbol, label: "Waist")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("journey.tile.waist")
            NavigationLink { BodyMeasurementsView() } label: {
                ProvenanceStatTile(symbol: "percent", value: bodyFat, decimals: 1, unit: "%", label: "Body fat")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("journey.tile.bodyFat")
            ProvenanceStatTile(symbol: "flame", value: logged.isEmpty ? nil : Double(streak),
                               unit: streak == 1 ? "day" : "days", label: "Logging streak")
                .accessibilityIdentifier("journey.tile.streak")
            ProvenanceStatTile(symbol: "fork.knife", value: average, unit: "kcal", label: "7-day average",
                               provenance: model.isDemo ? .estimated : .measured)
                .accessibilityIdentifier("journey.tile.kcal")
        }
    }

    // MARK: Energy

    private var energyPanel: some View {
        let series = dailyEnergy
        return Panel(title: "Energy", subtitle: "Last 30 days") {
            ContentStateView(state: series.count < 3 || model.plan?.calories == nil ? .empty : .loaded(series),
                             emptyTitle: "Log 3 days to see this") { series in
                if let target = model.plan?.calories {
                    let inRange = series.filter { target.contains($0.value) }.count
                    Numeral(value: "\(inRange)", unit: "of \(series.count) days in range")
                    HairlineHistogram(series: series, target: target)
                }
            }
        }
    }
}

struct AddWeightSheet: View {
    @Environment(\.surfaceTone) private var tone
    let lastKg: Double?
    let isDemo: Bool
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kg: Double = 150
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.l) {
                Numeral(value: Format.number(kg, decimals: 1), unit: "kg", style: .numeralHero)
                    .animation(Motion.number, value: kg)
                Stepper("Weight", value: $kg, in: 30...350, step: 0.1).labelsHidden()
                DatePicker("When", selection: $date, in: ...Date.now)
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
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(WeightLog(date: date, kg: (kg * 10).rounded() / 10, source: isDemo ? .demo : .manual))
                        try? context.save()
                        dismiss()
                    }
                    .accessibilityIdentifier("weight.save")
                }
            }
        }
        .onAppear { kg = lastKg ?? 150 }
    }
}
