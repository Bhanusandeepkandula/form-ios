import SwiftUI
import SwiftData
import FormCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @State private var showProfile = false

    private var todaysMeals: [MealLog] {
        let start = Calendar.current.startOfDay(for: .now)
        return allMeals.filter { Calendar.current.isDate($0.day, inSameDayAs: start) }
    }

    private var ledger: DayLedger { DayLedger(entries: todaysMeals.map(\.entry)) }

    var body: some View {
        NavigationStack {
            HeroPage {
                hero
            } content: {
                mealsSection
                movementSection
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showProfile = true } label: { Image(systemName: "person.crop.circle") }
                        .tint(Palette.onHero)
                        .accessibilityLabel("profile and settings")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sheet(isPresented: $showProfile) { ProfileSheet() }
        }
    }

    // MARK: Hero — today's energy against the plan

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).lowercased())
                    .textStyle(.caption)
                    .foregroundStyle(Palette.onHeroSecondary)
                Spacer()
                DemoBanner()
            }
            Text(headline)
                .textStyle(.display)
                .foregroundStyle(Palette.onHero)
                .accessibilityAddTraits(.isHeader)
            if let target = model.plan?.calories {
                RulerGauge(title: "energy", value: ledger.eatenKcal, estimatedPortion: ledger.estimatedKcal,
                           planned: ledger.plannedRemainingKcal, target: target, unit: "kcal", surface: .hero)
                    .accessibilityIdentifier("today.energy")
            }
            if let protein = model.plan?.protein {
                RulerGauge(title: "protein", value: ledger.eatenProteinG, planned: ledger.plannedRemainingProteinG,
                           target: protein, unit: "g", surface: .hero)
            }
            if model.plan?.calories == nil {
                Text(model.plan?.blockers.first?.message ?? "finish your profile to see targets.")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onHeroSecondary)
            }
        }
    }

    private var headline: String {
        guard let target = model.plan?.calories else { return "today." }
        if ledger.eatenKcal == 0 { return "fresh start." }
        if ledger.eatenKcal > target.upper { return "a bigger day. that's fine." }
        return "today, so far."
    }

    // MARK: Meals

    private var mealsSection: some View {
        SheetSection(title: "meals", subtitle: ledger.plannedRemainingKcal > 0
                     ? "\(Format.number(ledger.plannedRemainingKcal)) kcal still planned" : nil) {
            AddPill { addQuickMeal() }
                .accessibilityIdentifier("today.addMeal")
        } content: {
            ContentStateView(state: todaysMeals.isEmpty ? .empty : .loaded(todaysMeals),
                             emptyTitle: "no meals logged yet.",
                             emptyMessage: "log what you eat — estimates are fine, you can correct them later.") { meals in
                VStack(spacing: 0) {
                    ForEach(meals) { meal in
                        MealRow(meal: meal)
                        if meal.id != meals.last?.id { Divider().overlay(Palette.hairline) }
                    }
                }
            }
        }
    }

    private func addQuickMeal() {
        let slot = (todaysMeals.map(\.slot).max() ?? -1) + 1
        withAnimation(Motion.fill) {
            context.insert(MealLog(day: .now, slot: slot, name: "snack (estimate)", status: .eaten,
                                   kcal: 200, proteinG: 8, isEstimate: true, isDemo: model.isDemo))
            try? context.save()
        }
    }

    // MARK: Movement

    private var movementSection: some View {
        SheetSection(title: "movement", subtitle: model.stepsWeek.isEmpty ? nil : "steps · last 7 days") {
            ContentStateView(state: model.stepsWeek.isEmpty ? .empty : .loaded(model.stepsWeek),
                             emptyTitle: "no step data.",
                             emptyMessage: "connect Apple Health in profile, or this stays empty — FORM never guesses steps.") { days in
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline) {
                        Numeral(value: Format.number(days.last?.value ?? 0), unit: "steps today", style: .numeralLarge)
                        Spacer()
                        ProvenanceTag(provenance: model.isDemo ? .estimated : .measured)
                    }
                    CapsuleColumns(days: days, goal: 6000, surface: .sheet)
                    Text("goal 6,000 — builds slowly toward 150 active minutes a week.")
                        .textStyle(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
        }
    }
}

struct MealRow: View {
    @Bindable var meal: MealLog

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(meal.status == .planned ? Palette.inkTertiary : Palette.heroCanvas)
                .frame(width: 28)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name).textStyle(.headline.original).foregroundStyle(Palette.ink)
                    .strikethrough(meal.status == .skipped, color: Palette.inkTertiary)
                HStack(spacing: Space.xs) {
                    Text("\(Format.number(meal.kcal)) kcal · \(Format.number(meal.proteinG)) g protein")
                        .textStyle(.caption).foregroundStyle(Palette.inkSecondary)
                    if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                }
            }
            Spacer()
            Menu {
                Button("ate it", systemImage: "checkmark") { set(.eaten) }
                Button("skipped", systemImage: "forward") { set(.skipped) }
                Button("back to planned", systemImage: "calendar") { set(.planned) }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityLabel("change \(meal.name)")
        }
        .padding(.vertical, Space.s)
        .opacity(meal.status == .skipped ? 0.55 : 1)
        .sensoryFeedback(.success, trigger: meal.status == .eaten)
    }

    private var symbol: String {
        switch meal.status {
        case .planned: "circle.dashed"
        case .eaten, .replaced, .partial: "checkmark.circle.fill"
        case .skipped: "forward.circle"
        }
    }

    private func set(_ status: MealEntry.Status) {
        withAnimation(Motion.fill) { meal.status = status }
    }
}
