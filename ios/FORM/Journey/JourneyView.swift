import SwiftUI
import SwiftData
import FormCore

struct JourneyView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \WeightLog.date) private var logs: [WeightLog]
    @Query(sort: \MealLog.day) private var meals: [MealLog]
    @State private var range: TimeRange = .month
    @State private var showAddWeight = false

    enum TimeRange: String, CaseIterable, Identifiable {
        case week = "7d", month = "30d", quarter = "3m", half = "6m", year = "1y", all = "all"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            case .half: 182
            case .year: 365
            case .all: nil
            }
        }
    }

    private var weights: [DatedValue] {
        logs.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) }
    }

    private var trend: WeightTrend { Trends.weightTrend(weights, asOf: .now, calendar: .current) }

    private var visible: [DatedValue] {
        guard let days = range.days, let start = Calendar.current.date(byAdding: .day, value: -days, to: .now) else { return weights }
        return weights.filter { $0.date >= start }
    }

    private var milestone: Milestone? {
        model.plan?.milestones.first { $0.percent == model.profile?.milestonePercent } ?? model.plan?.milestones.first
    }

    var body: some View {
        NavigationStack {
            HeroPage {
                hero
            } content: {
                trendSection
                energySection
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAddWeight) {
                AddWeightSheet(lastKg: weights.last?.value ?? model.profile?.weightKg, isDemo: model.isDemo)
                    .presentationDetents([.medium])
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack { Text("journey").textStyle(.label).foregroundStyle(Palette.onHeroSecondary); Spacer(); DemoBanner() }
            Text(heroLine).textStyle(.display).foregroundStyle(Palette.onHero).accessibilityAddTraits(.isHeader)
            HStack(alignment: .top) {
                BigStat(label: "7-day average", value: trend.latestAverageKg, decimals: 1, unit: "kg", provenance: .measured, onHero: true)
                BigStat(label: "per week", value: trend.weeklyChangeKg, decimals: 2, unit: "kg", provenance: .estimated, onHero: true)
                BigStat(label: "to milestone", value: toMilestone, decimals: 1, unit: "kg", provenance: .projected, onHero: true)
            }
            if trend.isRapidLoss {
                Label("you're losing faster than 1% a week. let's add food back — fast loss isn't the goal.", systemImage: "exclamationmark.circle")
                    .textStyle(.callout).foregroundStyle(Palette.onHero)
                    .padding(Space.s)
                    .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(Palette.flare.opacity(0.35)))
            } else if trend.isPlateau {
                Text("steady for 3 weeks. plateaus are normal — we'll review together at your weekly check-in.")
                    .textStyle(.callout).foregroundStyle(Palette.onHeroSecondary)
            }
        }
    }

    private var heroLine: String {
        guard let w = trend.weeklyChangeKg else { return "your trend starts here." }
        return w < -0.05 ? "trending down, steadily." : (w > 0.05 ? "up a little. it happens." : "holding steady.")
    }

    private var toMilestone: Double? {
        guard let m = milestone, let current = trend.latestAverageKg else { return nil }
        return max(0, current - m.targetKg)
    }

    private var projection: [WeightTrendChart.ProjectionPoint] {
        guard let rate = trend.weeklyChangeKg, rate < 0, let last = trend.movingAverage.last else { return [] }
        return (0...6).compactMap { week in
            guard let d = Calendar.current.date(byAdding: .day, value: week * 7, to: last.date) else { return nil }
            let w = Double(week)
            return .init(date: d, low: last.value + rate * 1.25 * w, high: last.value + rate * 0.75 * w)
        }
    }

    private var trendSection: some View {
        SheetSection(title: "weight", subtitle: trendSubtitle) {
            AddPill(title: "weigh-in") { showAddWeight = true }
                .accessibilityIdentifier("journey.addWeight")
        } content: {
            Picker("range", selection: $range.animation(Motion.step)) {
                ForEach(TimeRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            ContentStateView(state: visible.count < 2 ? .empty : .loaded(visible),
                             emptyTitle: "two weigh-ins to start a line.",
                             emptyMessage: "weigh in at the same time of day, a few times a week. one day never decides anything.") { points in
                WeightTrendChart(points: points,
                                 movingAverage: trend.movingAverage.filter { $0.date >= (points.first?.date ?? .distantPast) },
                                 milestoneKg: milestone?.targetKg,
                                 projection: range == .week ? [] : projection)
                    .accessibilityIdentifier("journey.weightChart")
            }
            legend
        }
    }

    private var trendSubtitle: String {
        switch trend.confidence {
        case .insufficient: "trend needs 2 weeks of weigh-ins"
        case .low: "trend · low confidence"
        case .moderate: "trend · moderate confidence"
        case .high: "trend · high confidence"
        }
    }

    private var legend: some View {
        HStack(spacing: Space.m) {
            legendItem(Circle().fill(Palette.inkTertiary.opacity(0.55)).frame(width: 8, height: 8), "weigh-ins")
            legendItem(Capsule().fill(Palette.heroCanvas).frame(width: 18, height: 3), "7-day avg")
            legendItem(RoundedRectangle(cornerRadius: 2).fill(Palette.heroCanvas.opacity(0.14)).frame(width: 18, height: 10), "projection")
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ mark: some View, _ text: String) -> some View {
        HStack(spacing: 6) { mark; Text(text).textStyle(.caption).foregroundStyle(Palette.inkSecondary) }
    }

    private var dailyEnergy: [DatedValue] {
        if model.isDemo { return DemoSeries.dailyKcal(calendar: .current) }
        let eaten = meals.filter { [.eaten, .partial, .replaced].contains($0.status) }
        let grouped = Dictionary(grouping: eaten) { Calendar.current.startOfDay(for: $0.day) }
        return grouped.map { DatedValue(date: $0.key, value: $0.value.map(\.kcal).reduce(0, +)) }.sorted { $0.date < $1.date }
    }

    private var energySection: some View {
        SheetSection(title: "energy", subtitle: "last 30 days against your range") {
            ContentStateView(state: dailyEnergy.count < 3 || model.plan?.calories == nil ? .empty : .loaded(dailyEnergy),
                             emptyTitle: "a few days of logs first.",
                             emptyMessage: "once you've logged 3 days, this shows how your days sit against your range.") { series in
                if let target = model.plan?.calories {
                    let inRange = series.filter { target.contains($0.value) }.count
                    Text("\(inRange) of \(series.count) days in range.").textStyle(.headline).foregroundStyle(Palette.ink)
                    HairlineHistogram(series: series, target: target)
                }
            }
        }
    }
}

struct AddWeightSheet: View {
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
                Stepper("weight", value: $kg, in: 30...350, step: 0.1).labelsHidden()
                DatePicker("when", selection: $date, in: ...Date.now)
                Text("one weigh-in never changes your plan — the 7-day average does, gently.")
                    .textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                Spacer()
                Button("save weigh-in") {
                    context.insert(WeightLog(date: date, kg: (kg * 10).rounded() / 10, source: isDemo ? .demo : .manual))
                    try? context.save()
                    dismiss()
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("weight.save")
            }
            .padding(Space.gutter)
            .navigationTitle("weigh-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
        }
        .onAppear { kg = lastKg ?? 150 }
    }
}
