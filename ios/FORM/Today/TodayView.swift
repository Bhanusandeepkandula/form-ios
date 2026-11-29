import SwiftUI
import SwiftData
import FormCore

struct TodayView: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @State private var showProfile = false
    @State private var showScan = false
    @State private var showLog = false
    @State private var nutrition = NutritionStore()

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
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showProfile = true } label: { Image(systemName: "person") }
                        .accessibilityLabel("Profile and settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showScan = true } label: { Image(systemName: "camera") }
                        .accessibilityLabel("Scan a meal")
                        .accessibilityIdentifier("today.scan")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLog = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log a meal")
                        .accessibilityIdentifier("today.addMeal")
                }
            }
            .sheet(isPresented: $showProfile) { ProfileSheet() }
            .sheet(isPresented: $showLog) { FoodLogSheet().environment(nutrition) }
            .sheet(isPresented: $showScan) { ScanFlowView(host: .live(model: model, context: context)) }
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                if request == .notificationSettings {
                    _ = PlatformRouter.shared.consumeRequest()
                    showProfile = true
                }
            }
        }
    }

    // MARK: Summary, today's energy against the plan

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
                             emptyMessage: "Estimates are fine.") { meals in
                VStack(spacing: 0) {
                    ForEach(meals) { meal in
                        MealRow(meal: meal)
                        if meal.id != meals.last?.id { Divider().overlay(Palette.hairline) }
                    }
                }
            }
        }
    }

    // MARK: Movement

    private var movementPanel: some View {
        Panel(title: "Movement", subtitle: model.stepsWeek.isEmpty ? nil : "Steps, last 7 days") {
            ContentStateView(state: model.stepsWeek.isEmpty ? .empty : .loaded(model.stepsWeek),
                             emptyTitle: "No step data",
                             emptyMessage: "Connect Apple Health in your profile.") { days in
                Numeral(value: Format.number(days.last?.value ?? 0), unit: "steps today")
                CapsuleColumns(days: days, goal: 6000)
            }
        }
    }
}

struct MealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var meal: MealLog

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(meal.status == .planned ? tone.ink3 : tone.accent)
                .frame(width: 28)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name).textStyle(.headline).foregroundStyle(tone.ink)
                    .strikethrough(meal.status == .skipped, color: tone.ink3)
                HStack(spacing: Space.xs) {
                    Text("\(Format.number(meal.kcal)) kcal, \(Format.number(meal.proteinG)) g protein")
                        .textStyle(.footnote).foregroundStyle(tone.ink2)
                    if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                }
            }
            Spacer()
            Menu {
                Button("Ate it", systemImage: "checkmark") { set(.eaten) }
                Button("Skipped", systemImage: "forward") { set(.skipped) }
                Button("Back to planned", systemImage: "calendar") { set(.planned) }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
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
