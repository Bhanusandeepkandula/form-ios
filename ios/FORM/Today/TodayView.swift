import SwiftUI
import SwiftData
import FormCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \WeightLog.date) private var weights: [WeightLog]
    @State private var showAccount = false
    @State private var showScan = false
    @State private var showLog = false
    @State private var showWeighIn = false
    @State private var actionMeal: MealLog?
    @State private var nutrition = NutritionStore()

    private var calendar: Calendar { .current }

    private var todaysMeals: [MealLog] {
        allMeals.filter { calendar.isDateInToday($0.day) }
    }

    private var ledger: DayLedger { DayLedger(entries: todaysMeals.map(\.entry)) }

    private var stepsToday: Double? {
        model.stepsWeek.last.flatMap { calendar.isDateInToday($0.date) ? $0.value : nil }
    }

    private var nextMeal: MealLog? {
        todaysMeals.filter { $0.status == .planned }.min { $0.slot < $1.slot }
    }

    /// The previous 7 days of food logs. Days without a consumed meal stay nil, never zero.
    private var history: [IntakeDay] {
        let today = calendar.startOfDay(for: .now)
        return (1...7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let consumed = allMeals.filter {
                calendar.isDate($0.day, inSameDayAs: day) && [.eaten, .partial, .replaced].contains($0.status)
            }
            guard !consumed.isEmpty else { return IntakeDay(date: day, kcal: nil, proteinG: nil) }
            let l = DayLedger(entries: consumed.map(\.entry))
            return IntakeDay(date: day, kcal: l.eatenKcal, proteinG: l.eatenProteinG)
        }
    }

    private var insights: [DailyInsight] {
        let l = ledger
        return DailyInsights.today(TodayInsightInput(
            eatenKcal: l.eatenKcal, plannedRemainingKcal: l.plannedRemainingKcal, calorieTarget: model.plan?.calories,
            eatenProteinG: l.eatenProteinG, plannedRemainingProteinG: l.plannedRemainingProteinG,
            proteinTarget: model.plan?.protein, hour: calendar.component(.hour, from: .now),
            history: history, steps: stepsToday == nil ? [] : model.stepsWeek))
    }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                summary
            } content: {
                nextUp
                insightList
                mealsPanel
                movementPanel
            }
            .navigationTitle("Today")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showAccount = true } label: { Image(systemName: "person") }
                        .accessibilityLabel("Account and settings")
                        .accessibilityIdentifier("today.account")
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
            .navigationDestination(isPresented: $showAccount) { AccountView() }
            .sheet(isPresented: $showLog) { FoodLogSheet().environment(nutrition).formSheet() }
            .sheet(isPresented: $showScan) { ScanFlowView(host: .live(model: model, context: context)).formSheet(detents: [.large]) }
            .sheet(isPresented: $showWeighIn) {
                AddWeightSheet(lastKg: weights.last(where: { $0.supersededBy == nil })?.kg ?? model.profile?.weightKg, isDemo: model.isDemo)
                    .formSheet()
            }
            .sheet(item: $actionMeal) { meal in MealActionSheet(meal: meal).formSheet() }
            .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
                if request == .notificationSettings {
                    _ = PlatformRouter.shared.consumeRequest()
                    showAccount = true
                }
            }
        }
    }

    // MARK: Hero

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DemoBanner()
            TodayRingHero(ledger: ledger, calorieTarget: model.plan?.calories, proteinTarget: model.plan?.protein,
                          stepsToday: stepsToday)
                .accessibilityIdentifier("today.energy")
            if model.plan?.calories == nil {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
            }
            QuickActionRow(actions: [
                QuickAction("Log", symbol: "plus.circle") { showLog = true },
                QuickAction("Scan", symbol: "camera.viewfinder") { showScan = true },
                QuickAction("Weigh", symbol: "scalemass") { showWeighIn = true },
                QuickAction("Workout", symbol: "figure.strengthtraining.traditional") { PlatformRouter.shared.open(.training) },
            ])
        }
    }

    // MARK: Next up

    @ViewBuilder
    private var nextUp: some View {
        if let meal = nextMeal {
            Button { actionMeal = meal } label: {
                HeroCard(symbol: MealSymbols.symbol(slot: meal.slot), title: meal.name,
                         subtitle: MealSymbols.slot(meal.slot)?.title ?? "Next meal") {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(Format.number(meal.kcal)).textStyle(.numeralMedium)
                        Text("kcal").textStyle(.footnote)
                    }
                    .fixedSize()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Mark it eaten or skipped")
            .accessibilityIdentifier("today.nextMeal")
        } else if todaysMeals.isEmpty {
            Button { showLog = true } label: {
                HeroCard(symbol: "fork.knife", title: "Log your first meal", subtitle: "Estimates are fine")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("today.nextMeal")
        } else {
            HeroCard(symbol: "checkmark.circle.fill", title: "All meals done",
                     subtitle: "\(Format.number(ledger.eatenKcal)) kcal today")
                .accessibilityIdentifier("today.nextMeal")
        }
    }

    // MARK: Insights

    @ViewBuilder
    private var insightList: some View {
        let list = insights
        VStack(spacing: Space.s) {
            if list.isEmpty {
                InsightCard(kind: .info, symbol: "chart.bar.xaxis", headline: "Log 3 days to see trends")
            } else {
                ForEach(list) { insight in
                    InsightCard(insight)
                }
            }
        }
        .accessibilityIdentifier("today.insights")
    }

    // MARK: Meals

    private var mealsPanel: some View {
        Panel(title: "Meals") {
            ContentStateView(state: todaysMeals.isEmpty ? .empty : .loaded(todaysMeals),
                             emptyTitle: "No meals yet") { meals in
                VStack(spacing: 0) {
                    ForEach(meals) { meal in
                        MealRow(meal: meal) { actionMeal = meal }
                        if meal.id != meals.last?.id { Divider().overlay(Palette.hairline) }
                    }
                }
            }
        }
    }

    // MARK: Movement

    private var movementPanel: some View {
        Panel(title: "Movement") {
            ContentStateView(state: model.stepsWeek.isEmpty ? .empty : .loaded(model.stepsWeek),
                             emptyTitle: "No step data",
                             emptyMessage: "Connect Apple Health in your account.") { days in
                Numeral(value: stepsToday.map { Format.number($0) } ?? "—", unit: "steps today")
                CapsuleColumns(days: days, goal: DailyInsights.defaultStepGoal)
            }
        }
    }
}

/// A logged or planned meal. Tap for the action sheet; long-press or the ellipsis for quick status.
struct MealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var meal: MealLog
    /// Opens the meal's action sheet. When nil the row is not tappable.
    var open: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            Button { open?() } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(meal.status == .planned ? tone.ink3 : tone.accent)
                        .frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).textStyle(.headline).foregroundStyle(tone.ink)
                            .strikethrough(meal.status == .skipped, color: tone.ink3)
                            .lineLimit(2)
                        HStack(spacing: Space.xs) {
                            Text("\(Format.number(meal.kcal)) kcal, \(Format.number(meal.proteinG)) g")
                                .textStyle(.footnote).foregroundStyle(tone.ink2)
                            if meal.isEstimate { ProvenanceTag(provenance: .estimated) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(open == nil)
            .accessibilityHint(open == nil ? "" : "Shows actions")
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Change \(meal.name)")
        }
        .padding(.vertical, Space.xxs)
        .opacity(meal.status == .skipped ? 0.55 : 1)
        .contextMenu { actions }
        .sensoryFeedback(.success, trigger: meal.status == .eaten)
    }

    @ViewBuilder
    private var actions: some View {
        Button("Ate it", systemImage: "checkmark") { set(.eaten) }
        Button("Skipped", systemImage: "forward") { set(.skipped) }
        Button("Back to planned", systemImage: "calendar") { set(.planned) }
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
