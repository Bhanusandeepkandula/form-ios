import SwiftUI
import SwiftData
import FormCore

/// The Nutrition tab: today's ranges, this week's plan and the kitchen tools.
struct NutritionHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \FoodLogEntry.createdAt, order: .reverse) private var entries: [FoodLogEntry]
    @Query private var pantryItems: [PantryItem]
    @State private var store = NutritionStore()
    @State private var showLog = false
    @State private var showRestaurant = false

    private var todaysMeals: [MealLog] { allMeals.filter { Calendar.current.isDateInToday($0.day) } }
    private var ledger: DayLedger { DayLedger(entries: todaysMeals.map(\.entry)) }
    private var todaysEntries: [FoodLogEntry] {
        entries.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }
    }
    private var pantry: [PantryItem] { pantryItems.filter { $0.isDemo == model.isDemo } }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                summary
            } content: {
                logPanel
                weekPanel
                kitchenPanel
                rangesPanel
            }
            .navigationTitle("Nutrition")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLog = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log food")
                        .accessibilityIdentifier("nutrition.addFood")
                }
            }
            .navigationDestination(for: NutritionRoute.self) { route in
                switch route {
                case .recipes: RecipeLibraryView()
                case .recipe(let id): RecipeDetailView(recipeID: id)
                case .plan: WeeklyPlanView()
                case .groceries: GroceryListView()
                case .pantry: PantryView()
                case .prep: MealPrepView()
                }
            }
            .sheet(isPresented: $showLog) { FoodLogSheet() }
            .sheet(isPresented: $showRestaurant) { RestaurantEstimateView() }
        }
        .environment(store)
        .task(id: planKey) {
            if model.isDemo { NutritionDemoData.seedIfNeeded(in: context) }
            await store.loadPlan(context: context, model: model)
        }
    }

    /// Reloads when targets, diet or allergies change, so blocked recipes leave the plan at once.
    private var planKey: String {
        let p = model.profile
        return [model.plan?.calories.map { "\($0.lower)-\($0.upper)" } ?? "none",
                model.plan?.protein.map { "\($0.lower)-\($0.upper)" } ?? "none",
                p?.diet.rawValue ?? "", (p?.allergies ?? []).sorted().joined(separator: ","),
                model.isDemo ? "demo" : "real"].joined(separator: "|")
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DemoBanner()
            if let target = model.plan?.calories {
                RulerGauge(title: "Energy", value: ledger.eatenKcal, estimatedPortion: ledger.estimatedKcal,
                           planned: ledger.plannedRemainingKcal, target: target, unit: "kcal")
                    .accessibilityIdentifier("nutrition.energy")
            }
            if let protein = model.plan?.protein {
                RulerGauge(title: "Protein", value: ledger.eatenProteinG, planned: ledger.plannedRemainingProteinG,
                           target: protein, unit: "g")
            } else if model.plan?.calories != nil {
                Notice(text: "Protein target is on hold until a clinician sets it.")
            }
            if model.plan?.calories == nil {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
            }
        }
    }

    // MARK: Logging

    private var logPanel: some View {
        Panel(title: "Log", subtitle: todaysEntries.isEmpty ? nil : "\(todaysEntries.count) logged here today") {
            HStack(spacing: Space.s) {
                PrimaryButton(title: "Log food") { showLog = true }
                    .accessibilityIdentifier("nutrition.logFood")
                SecondaryButton(title: "Eating out") { showRestaurant = true }
                    .accessibilityIdentifier("nutrition.restaurant")
            }
            ContentStateView(state: todaysEntries.isEmpty ? .empty : .loaded(todaysEntries),
                             emptyTitle: "Nothing logged here today",
                             emptyMessage: "Search a food or pick a recipe. Weights in grams work best.") { items in
                VStack(spacing: 0) {
                    ForEach(items) { entry in
                        LoggedEntryRow(entry: entry) { store.delete(entry, context: context) }
                        if entry.id != items.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }

    // MARK: Week

    private var weekPanel: some View {
        Panel(title: "This week", subtitle: store.plan?.feasibility.messages.first) {
            switch store.planState {
            case .idle, .loading:
                ContentStateView<Int, EmptyView>(state: .loading) { _ in EmptyView() }
            case .blocked(let message):
                ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "No plan yet", emptyMessage: message) { _ in EmptyView() }
            case .failed:
                ContentStateView<Int, EmptyView>(state: .failed, retry: {
                    Task { await store.regenerate(context: context, model: model) }
                }) { _ in EmptyView() }
            case .ready:
                if let plan = store.plan {
                    NavigationLink(value: NutritionRoute.plan) {
                        NutritionWeekStrip(plan: plan)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nutrition.week")
                    if let today = plan.days.first(where: { Calendar.current.isDateInToday($0.date) }) {
                        NutritionDivider()
                        ForEach(today.meals) { meal in
                            NutritionValueRow(label: meal.slot.title, value: meal.title)
                        }
                        if !todayPlanAdded(today) {
                            SecondaryButton(title: "Show today's plan on Today") {
                                _ = store.addPlannedMealsToToday(context: context, isDemo: model.isDemo)
                            }
                            .accessibilityIdentifier("nutrition.planToToday")
                        }
                    }
                }
            }
        }
    }

    private func todayPlanAdded(_ day: NutritionPlannedDay) -> Bool {
        let names = Set(todaysMeals.map(\.name))
        return day.meals.allSatisfy { names.contains($0.title) }
    }

    // MARK: Kitchen

    private var kitchenPanel: some View {
        Panel(title: "Kitchen") {
            VStack(spacing: 0) {
                NavigationLink(value: NutritionRoute.recipes) {
                    NutritionNavRow(title: "Recipes", detail: "\(store.library(model).count) fit your diet")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.recipes")
                NutritionDivider()
                NavigationLink(value: NutritionRoute.groceries) {
                    NutritionNavRow(title: "Groceries", detail: groceryDetail)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.groceries")
                NutritionDivider()
                NavigationLink(value: NutritionRoute.pantry) {
                    NutritionNavRow(title: "Pantry", detail: pantry.isEmpty ? "Add what you have at home" : "\(pantry.count) items")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.pantry")
                NutritionDivider()
                NavigationLink(value: NutritionRoute.prep) {
                    NutritionNavRow(title: "Meal prep", detail: "Sunday and Wednesday batches")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.prep")
            }
        }
    }

    private var groceryDetail: String {
        guard let report = store.groceryReport(pantryItems: pantry, context: context, model: model) else { return "Builds from this week's plan" }
        var text = "About \(NutritionText.usd(report.checkoutUSD)) at checkout, estimate"
        if let budget = report.budgetUSD { text += ", budget \(NutritionText.usd(budget))" }
        return text
    }

    // MARK: Ranges

    private var rangesPanel: some View {
        Panel(title: "Daily ranges", subtitle: "Estimates from your profile") {
            if let p = model.plan, p.calories != nil {
                VStack(spacing: 0) {
                    rangeRow("Energy", p.calories, "kcal")
                    NutritionDivider()
                    rangeRow("Protein", p.protein, "g")
                    NutritionDivider()
                    rangeRow("Carbs", p.carbs, "g")
                    NutritionDivider()
                    rangeRow("Fat", p.fat, "g")
                }
            } else {
                ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "No ranges yet",
                                                 emptyMessage: "Add age, height, weight and activity in your profile.") { _ in EmptyView() }
            }
        }
    }

    private func rangeRow(_ label: String, _ range: ValueRange?, _ unit: String) -> some View {
        NutritionValueRow(label: label, value: range.map { "\(Format.range($0.lower, $0.upper)) \(unit)" } ?? "—")
    }
}

/// Seven compact columns: each day's planned energy and whether it fits.
struct NutritionWeekStrip: View {
    @Environment(\.surfaceTone) private var tone
    let plan: NutritionWeekPlan

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(plan.days) { day in
                let isToday = Calendar.current.isDateInToday(day.date)
                VStack(spacing: Space.xxs) {
                    Text(Format.compact(day.totals.kcal))
                        .textStyle(.caption)
                        .foregroundStyle(day.fitsTargets ? tone.ink2 : tone.attention)
                    Capsule()
                        .fill(isToday ? tone.accent : (day.fitsTargets ? tone.muted.opacity(0.5) : tone.attention))
                        .frame(width: 10, height: barHeight(day))
                    Text(NutritionText.weekday(day.date))
                        .textStyle(.caption)
                        .foregroundStyle(isToday ? tone.ink : tone.ink2)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))), \(Format.number(day.totals.kcal)) kcal, \(Format.number(day.totals.proteinG)) g protein planned\(day.fitsTargets ? "" : ", outside your range")")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityHint("Opens the weekly plan")
    }

    private func barHeight(_ day: NutritionPlannedDay) -> CGFloat {
        let upper = max(plan.request.calories.upper * 1.15, 1)
        return max(8, CGFloat(min(day.totals.kcal, upper) / upper) * 56)
    }
}

/// One logged entry with its portion and kind.
struct LoggedEntryRow: View {
    @Environment(\.surfaceTone) private var tone
    let entry: FoodLogEntry
    let onDelete: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).textStyle(.headline).foregroundStyle(tone.ink)
                Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer(minLength: Space.s)
            ProvenanceTag(provenance: entry.provenance)
            Menu {
                Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Options for \(entry.name)")
        }
        .padding(.vertical, Space.xxs)
    }

    private var detail: String {
        let kcal = entry.kcalRange.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "\(Format.number(entry.kcal)) kcal"
        return [entry.slot.title, entry.portionText, kcal, "\(Format.number(entry.proteinG)) g protein"]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
