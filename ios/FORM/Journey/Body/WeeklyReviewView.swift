import SwiftUI
import SwiftData
import FormCore

/// The last 7 days: wins, adherence, the weight trend with its confidence, what is uncertain,
/// and suggestions. Suggestions change nothing on their own.
struct WeeklyReviewView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \MealLog.day) private var meals: [MealLog]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]

    private var calendar: Calendar { .current }
    private var metric: Bool { model.profile?.prefersMetric ?? true }

    /// A weight (or weight change) in the user's unit.
    private func weight(_ kg: Double) -> Double { metric ? kg : Units.pounds(kilograms: kg) }
    private var weightUnit: String { metric ? "kg" : "lb" }
    private var weekStart: Date {
        calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? calendar.startOfDay(for: .now)
    }

    private var review: WeeklyReview {
        let start = weekStart
        let days: [ReviewDay] = (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let logged = meals.filter { calendar.isDate($0.day, inSameDayAs: day) && $0.status != .planned }
            guard !logged.isEmpty else { return ReviewDay(date: day, eatenKcal: nil, proteinG: nil) }
            let ledger = DayLedger(entries: logged.map(\.entry))
            return ReviewDay(date: day, eatenKcal: ledger.eatenKcal, proteinG: ledger.eatenProteinG,
                             hasEstimates: ledger.estimatedKcal > 0)
        }
        let waist = measurements.compactMap { m in m.waistCm.map { BodyPoint(date: m.date, value: $0, provenance: m.provenance) } }
        let workouts = PlatformRouter.shared.weekWorkouts
        return ReviewBuilder.build(ReviewInput(
            weekStart: start, days: days,
            calorieTarget: model.plan?.calories, proteinTarget: model.plan?.protein,
            weights: weights.filter { $0.supersededBy == nil }.map { DatedValue(date: $0.date, value: $0.kg) },
            expectedWeeklyLossKg: model.plan?.expectedWeeklyLossKg,
            workoutsPlanned: workouts?.planned, workoutsCompleted: workouts?.completed,
            waistChange: BodyMath.change(waist, site: .waist, calendar: calendar),
            now: .now, calendar: calendar))
    }

    var body: some View {
        let r = review
        ScreenScroll {
            summary(r)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                winsPanel(r)
                adherencePanel(r)
                trendPanel(r)
                if !r.uncertainties.isEmpty { uncertaintyPanel(r) }
                suggestionsPanel(r)
            }
        }
        .navigationTitle("Weekly review")
        .canvasNavigationBar()
        .formNavigationSubtitle("\(r.weekStart.formatted(.dateTime.day().month(.abbreviated)))–\(Date.now.formatted(.dateTime.day().month(.abbreviated)))")
    }

    private func summary(_ r: WeeklyReview) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            HStack(alignment: .top, spacing: Space.m) {
                BigStat(label: "Days logged", value: Double(r.adherence.daysLogged), unit: "of 7")
                BigStat(label: "In energy range", value: model.plan?.calories == nil ? nil : Double(r.adherence.energyDaysInRange),
                        unit: "days", provenance: .estimated)
                BigStat(label: "Per week", value: r.trend.weeklyChangeKg.map { weight($0) }, decimals: 2, unit: weightUnit, provenance: .estimated)
            }
            if r.trend.isRapidLoss {
                Notice(text: "Losing faster than 1% a week. Let's add food back.", isAttention: true)
            }
        }
    }

    private func winsPanel(_ r: WeeklyReview) -> some View {
        Panel(title: "Wins") {
            ContentStateView(state: r.achievements.isEmpty ? .empty : .loaded(r.achievements),
                             emptyTitle: "Wins show up here",
                             emptyMessage: "Log a few days and weigh in to see them.") { items in
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(items) { item in
                        ReviewLine(text: item.text, systemImage: "checkmark.circle.fill", emphasis: true)
                    }
                }
            }
        }
    }

    private func adherencePanel(_ r: WeeklyReview) -> some View {
        let a = r.adherence
        return Panel(title: "Adherence", subtitle: a.daysLogged == 0 ? nil : "Counted over \(a.daysLogged) logged days") {
            VStack(spacing: 0) {
                ReviewRow(title: "Meals logged", value: "\(a.daysLogged) of 7 days")
                Divider().overlay(Palette.hairline)
                ReviewRow(title: "Energy in range", value: model.plan?.calories == nil ? "No range yet" : "\(a.energyDaysInRange) days")
                Divider().overlay(Palette.hairline)
                ReviewRow(title: "Below range", value: "\(a.energyDaysBelowRange) days")
                Divider().overlay(Palette.hairline)
                ReviewRow(title: "Protein reached", value: model.plan?.protein == nil ? "No range yet" : "\(a.proteinDaysInRange) days")
                if let planned = a.workoutsPlanned, let done = a.workoutsCompleted {
                    Divider().overlay(Palette.hairline)
                    ReviewRow(title: "Workouts", value: "\(done) of \(planned)")
                }
            }
        }
    }

    private func trendPanel(_ r: WeeklyReview) -> some View {
        let t = r.trend
        return Panel(title: "Trend", subtitle: confidenceText(t.confidence)) {
            VStack(spacing: 0) {
                ReviewRow(title: "7-day average", value: t.latestAverageKg.map { "\(Format.number(weight($0), decimals: 1)) \(weightUnit)" } ?? Format.missing)
                Divider().overlay(Palette.hairline)
                ReviewRow(title: "Change per week", value: t.weeklyChangeKg.map { "\(Format.number(weight($0), decimals: 2)) \(weightUnit)" } ?? "Not enough data")
                Divider().overlay(Palette.hairline)
                ReviewRow(title: "Weigh-ins this week", value: "\(t.weighInsThisWeek)")
            }
            if t.isPlateau {
                Notice(text: "Steady for 3 weeks. That's normal.")
            }
        }
    }

    private func confidenceText(_ c: WeightTrend.Confidence) -> String {
        switch c {
        case .insufficient: "Needs 2 weeks of weigh-ins"
        case .low: "Low confidence"
        case .moderate: "Moderate confidence"
        case .high: "High confidence"
        }
    }

    private func uncertaintyPanel(_ r: WeeklyReview) -> some View {
        Panel(title: "What's uncertain") {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(r.uncertainties, id: \.self) { note in
                    ReviewLine(text: note, systemImage: "questionmark.circle", emphasis: false)
                }
            }
        }
    }

    private func suggestionsPanel(_ r: WeeklyReview) -> some View {
        Panel(title: "Suggestions", subtitle: r.suggestions.isEmpty ? nil : "Nothing changes unless you choose to") {
            ContentStateView(state: r.suggestions.isEmpty ? .empty : .loaded(r.suggestions),
                             emptyTitle: "No changes suggested",
                             emptyMessage: "Keep going with the plan you have.") { items in
                VStack(alignment: .leading, spacing: Space.m) {
                    ForEach(items) { s in
                        SuggestionCard(suggestion: s)
                    }
                }
            }
        }
    }
}

struct ReviewRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).textStyle(.body).foregroundStyle(tone.ink)
            Spacer()
            Text(value).textStyle(.headline).foregroundStyle(tone.ink)
                .contentTransition(.numericText())
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
    }
}

struct ReviewLine: View {
    @Environment(\.surfaceTone) private var tone
    let text: String
    let systemImage: String
    let emphasis: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: systemImage)
                .foregroundStyle(emphasis ? tone.accent : tone.ink3)
                .accessibilityHidden(true)
            Text(text).textStyle(.body).foregroundStyle(tone.ink)
        }
    }
}

struct SuggestionCard: View {
    @Environment(\.surfaceTone) private var tone
    let suggestion: ReviewSuggestion

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(suggestion.title).textStyle(.headline).foregroundStyle(tone.ink)
                Spacer()
                Text("Suggestion")
                    .textStyle(.footnote)
                    .foregroundStyle(tone.ink2)
                    .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
                    .background(Capsule().fill(tone.track))
                    .fixedSize()
            }
            Text(suggestion.reason).textStyle(.footnote).foregroundStyle(tone.ink2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("review.suggestion.\(suggestion.kind.rawValue)")
    }
}
