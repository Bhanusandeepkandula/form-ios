import SwiftUI
import SwiftData
import FormCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @State private var showProfile = false

    private var todaysMeals: [MealLog] {
        allMeals.filter { Calendar.current.isDateInToday($0.day) }
    }

    private var ledger: DayLedger { DayLedger(entries: todaysMeals.map(\.entry)) }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                summary
            } content: {
                mealsPanel
                movementPanel
            }
            .navigationTitle("Today")
            .formNavigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showProfile = true } label: { Image(systemName: "person") }
                        .accessibilityLabel("Profile and settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addQuickMeal() } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log a meal")
                        .accessibilityIdentifier("today.addMeal")
                }
            }
            .sheet(isPresented: $showProfile) { ProfileSheet() }
        }
    }

    // MARK: Summary — today's energy against the plan

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DemoBanner()
            if let target = model.plan?.calories {
                RulerGauge(title: "Energy", value: ledger.eatenKcal, estimatedPortion: ledger.estimatedKcal,
                           planned: ledger.plannedRemainingKcal, target: target, unit: "kcal")
                    .accessibilityIdentifier("today.energy")
            }
            if let protein = model.plan?.protein {
                RulerGauge(title: "Protein", value: ledger.eatenProteinG, planned: ledger.plannedRemainingProteinG,
                           target: protein, unit: "g")
            }
            if model.plan?.calories == nil {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
            }
        }
    }

    // MARK: Meals

    private var mealsPanel: some View {
        Panel(title: "Meals", subtitle: ledger.plannedRemainingKcal > 0
              ? "\(Format.number(ledger.plannedRemainingKcal)) kcal still planned" : nil) {
            ContentStateView(state: todaysMeals.isEmpty ? .empty : .loaded(todaysMeals),
                             emptyTitle: "No meals logged yet",
                             emptyMessage: "Log what you eat. Estimates are fine — you can correct them later.") { meals in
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
            context.insert(MealLog(day: .now, slot: slot, name: "Snack (estimate)", status: .eaten,
                                   kcal: 200, proteinG: 8, isEstimate: true, isDemo: model.isDemo))
            try? context.save()
        }
    }

    // MARK: Movement

    private var movementPanel: some View {
        Panel(title: "Movement", subtitle: model.stepsWeek.isEmpty ? nil : "Steps, last 7 days") {
            ContentStateView(state: model.stepsWeek.isEmpty ? .empty : .loaded(model.stepsWeek),
                             emptyTitle: "No step data",
                             emptyMessage: "Connect Apple Health in your profile. FORM never guesses steps.") { days in
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: Format.number(days.last?.value ?? 0), unit: "steps today")
                    Spacer()
                    ProvenanceTag(provenance: .measured)
                }
                CapsuleColumns(days: days, goal: 6000)
                Text("Goal 6,000 — building slowly toward 150 active minutes a week.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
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
                .foregroundStyle(meal.status == .planned ? Palette.inkTertiary : Palette.accent)
                .frame(width: 28)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name).textStyle(.headline).foregroundStyle(Palette.ink)
                    .strikethrough(meal.status == .skipped, color: Palette.inkTertiary)
                HStack(spacing: Space.xs) {
                    Text("\(Format.number(meal.kcal)) kcal · \(Format.number(meal.proteinG)) g protein")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                }
            }
            Spacer()
            Menu {
                Button("Ate It", systemImage: "checkmark") { set(.eaten) }
                Button("Skipped", systemImage: "forward") { set(.skipped) }
                Button("Back to Planned", systemImage: "calendar") { set(.planned) }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityLabel("Change \(meal.name)")
        }
        .padding(.vertical, Space.xs)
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
