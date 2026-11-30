import SwiftUI
import SwiftData
import FormCore

/// The Food page on Today, in the Water page's anatomy: energy per day, week or month as capsule
/// bars against the daily target with two facts (daily target, meals logged), then the sheet with
/// today's energy, Log meal and protein, carbs and fat with what is left. Below the fold: up to
/// three insights, today's meals and the kitchen (recipes, plan, groceries, pantry, prep, eating
/// out). Every deeper screen opens as a sheet, so the page works with or without a NavigationStack.
struct FoodTrackerPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    /// Only the entries this page uses (today's, and the one behind each of today's meals), not
    /// every entry ever logged. From yesterday's start, so a page left open past midnight still
    /// holds the new day.
    @Query private var entries: [FoodLogEntry]
    @Query private var pantryItems: [PantryItem]
    @State private var store = NutritionStore()
    @State private var period: TrackerPeriod = .day
    @State private var sheet: NutritionSheet?
    /// The meal being edited from its ••• menu.
    @State private var editing: MealLog?
    @State private var showsTrends = false
    @State private var prepDays: [NutritionPrepDay] = []
    @State private var weekSpendUSD: Double?

    init() {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now)) ?? .distantPast
        _entries = Query(filter: #Predicate<FoodLogEntry> { $0.day >= from },
                         sort: \FoodLogEntry.createdAt, order: .reverse)
    }

    private var calendar: Calendar { .current }
    private var meals: [MealLog] { allMeals.filter { $0.isDemo == model.isDemo } }
    private var pantry: [PantryItem] { pantryItems.filter { $0.isDemo == model.isDemo } }

    private var records: [NutritionMealRecord] {
        meals.map { NutritionMealRecord(day: $0.day, name: $0.name, status: $0.status, kcal: $0.kcal, proteinG: $0.proteinG) }
    }

    var body: some View {
        let now = Date.now
        let today = meals.filter { calendar.isDate($0.day, inSameDayAs: now) }
        let ledger = DayLedger(entries: today.map(\.entry))
        let todaysEntries = entries.filter { calendar.isDate($0.day, inSameDayAs: now) && $0.isDemo == model.isDemo }
        TrackerPage(tracker: .food, period: $period, onTrends: { showsTrends = true }) {
            hero(today: today, now: now)
        } sheet: {
            TrackerHeadline(value: Format.number(ledger.eatenKcal), unit: "kcal", label: "Eaten today",
                            provenance: ledger.eatenKcal > 0 ? (ledger.estimatedKcal > 0 ? .estimated : .measured) : nil,
                            action: TrackerAction(title: "Log meal", systemImage: "plus", accessibilityID: "nutrition.addFood") {
                                sheet = .log(plannedID: nil)
                            })
            TrackerStats(stats(ledger: ledger, entries: todaysEntries))
        } extras: {
            if model.plan?.calories == nil {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
            }
            insightCards(now: now)
            mealsList(today)
            links(today)
        }
        .sheet(item: $editing, onDismiss: { Task { await refreshWeek() } }) { meal in
            MealEditSheet(meal: meal, entry: entry(for: meal)).formSheetStyle()
        }
        .sheet(item: $sheet, onDismiss: { Task { await refreshWeek() } }) { which in
            sheetContent(which).environment(store)
        }
        .task(id: planKey) {
            if model.isDemo { NutritionDemoData.seedIfNeeded(in: context) }
            await store.loadPlan(context: context, model: model)
            await refreshWeek()
        }
        .onChange(of: PlatformRouter.shared.request, initial: true) { _, request in
            if request == .mealPrep {
                _ = PlatformRouter.shared.consumeRequest()
                sheet = .prep
            }
        }
        .sheet(isPresented: $showsTrends) { TrendsSheet(tracker: .food, period: TrendPeriod(rawValue: period.rawValue) ?? .week) }
        .accessibilityIdentifier("nutrition.page")
    }

    /// Reloads when targets, diet or allergies change, so blocked recipes leave the plan at once.
    private var planKey: String {
        let p = model.profile
        return [model.plan?.calories.map { "\($0.lower)-\($0.upper)" } ?? "none",
                model.plan?.protein.map { "\($0.lower)-\($0.upper)" } ?? "none",
                p?.diet.rawValue ?? "", (p?.allergies ?? []).sorted().joined(separator: ","),
                // Meats never and the other recipe rules reload the plan at once too.
                String(describing: p?.recipePreferences),
                model.isDemo ? "demo" : "real"].joined(separator: "|")
    }

    /// Grocery spend and prep days for the insights, the prep plan computed off the main thread.
    private func refreshWeek() async {
        weekSpendUSD = store.groceryReport(pantryItems: pantry, context: context, model: model)?.checkoutUSD
        guard let plan = store.plan else {
            prepDays = []
            return
        }
        let recipes = store.recipes
        let cal = calendar
        let sessions = await Task.detached(priority: .utility) {
            MealPrepPlanner.sessions(for: plan, recipes: recipes, calendar: cal)
        }.value
        prepDays = sessions.map { NutritionPrepDay(date: $0.date, minutes: $0.totalMinutes) }
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(today: [MealLog], now: Date) -> some View {
        let (component, count): (Calendar.Component, Int) = switch period {
        case .day: (.day, 7)
        case .week: (.weekOfYear, 8)
        case .month: (.month, 6)
        }
        let bars = FoodTracker.buckets(records, by: component, count: count, now: now, calendar: calendar)
        let kcal = model.plan?.calories
        CapsuleBarChart(values: bars.map(\.kcalPerDay), labels: bars.map { label($0.start) },
                        highlightIndex: bars.indices.last, goal: kcal?.midpoint,
                        unit: period == .day ? "kcal" : "kcal a day", format: { Format.compact($0) })
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("nutrition.energy")
        HeroChips(chips(today: today, kcal: kcal))
    }

    private func label(_ start: Date) -> String {
        switch period {
        case .day: start.formatted(.dateTime.weekday(.abbreviated))
        case .week: start.formatted(.dateTime.day())
        case .month: start.formatted(.dateTime.month(.abbreviated))
        }
    }

    /// Two facts: the daily target and the meals logged today. Protein, carbs and fat sit in the sheet.
    private func chips(today: [MealLog], kcal: ValueRange?) -> [HeroChip] {
        let logged = today.filter { $0.status == .eaten || $0.status == .partial }.count
        return [HeroChip(symbol: "target", value: kcal.map { Format.range($0.lower, $0.upper) } ?? "On hold",
                         label: "Daily kcal"),
                HeroChip(symbol: "fork.knife", value: "\(logged)", label: logged == 1 ? "Meal logged" : "Meals logged")]
    }

    // MARK: Sheet

    /// Protein from every meal; carbs and fat only from foods with full nutrients (scans and
    /// quick adds carry energy and protein only), so they show a dash until one is logged.
    private func stats(ledger: DayLedger, entries: [FoodLogEntry]) -> [TrackerStatItem] {
        let withMacros = entries.filter { $0.source != .manual }
        let carbs = withMacros.map(\.carbsG).reduce(0, +)
        let fat = withMacros.map(\.fatG).reduce(0, +)
        return [
            TrackerStatItem(value: Format.number(ledger.eatenProteinG), unit: "g",
                            label: left("Protein", eaten: ledger.eatenProteinG, target: model.plan?.protein)),
            TrackerStatItem(value: withMacros.isEmpty ? "–" : Format.number(carbs), unit: "g",
                            label: withMacros.isEmpty ? "Carbs" : left("Carbs", eaten: carbs, target: model.plan?.carbs)),
            TrackerStatItem(value: withMacros.isEmpty ? "–" : Format.number(fat), unit: "g",
                            label: withMacros.isEmpty ? "Fat" : left("Fat", eaten: fat, target: model.plan?.fat)),
        ]
    }

    private func left(_ name: String, eaten: Double, target: ValueRange?) -> String {
        guard let target else { return name }
        if eaten < target.lower { return "\(name) · \(Format.number(target.lower - eaten)) g left" }
        return eaten > target.upper ? "\(name) · above range" : "\(name) · in range"
    }

    @ViewBuilder
    private func insightCards(now: Date) -> some View {
        let insights = NutritionInsights.insights(NutritionInsightInput(
            meals: records, now: now, kcalTarget: model.plan?.calories, proteinTarget: model.plan?.protein,
            budgetUSD: store.budget(model), weekSpendUSD: weekSpendUSD, prepDays: prepDays))
        ForEach(insights.prefix(3)) { insight in
            PastelCard(Self.pastel(insight.kind)) {
                Text(insight.headline).textStyle(.headline)
                Text(insight.evidence).textStyle(.footnote).foregroundStyle(.secondary)
                if let action = insight.action {
                    Button {
                        Haptics.tap()
                        perform(action)
                    } label: {
                        Label(Self.actionTitle(action), systemImage: "arrow.right")
                            .labelStyle(.titleAndIcon)
                            .textStyle(.headline)
                            .frame(minHeight: Size.minTouch, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("nutrition.insight.\(insight.id)")
        }
    }

    private nonisolated static func pastel(_ kind: NutritionInsight.Kind) -> Pastel {
        switch kind {
        case .good: .pistachio
        case .watch: .peach
        case .info: .sky
        }
    }

    private nonisolated static func actionTitle(_ a: NutritionInsight.Action) -> String {
        switch a {
        case .log: "Log food"
        case .plan: "Open plan"
        case .groceries: "Groceries"
        case .prep: "Start prep"
        }
    }

    private func perform(_ a: NutritionInsight.Action) {
        switch a {
        case .log: sheet = .log(plannedID: nil)
        case .plan: sheet = .plan
        case .groceries: sheet = .groceries
        case .prep: sheet = .prep
        }
    }

    @ViewBuilder
    private func mealsList(_ today: [MealLog]) -> some View {
        if today.isEmpty {
            VStack(spacing: Space.s) {
                LoggingArt(name: "empty-plate", symbol: "fork.knife", size: 160)
                Text("Nothing on the plate yet. Log your first meal of the day.")
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("nutrition.empty")
        } else {
            GroupedPanel("Today's meals") {
                ForEach(today) { meal in
                    FoodMealRow(meal: meal, open: { sheet = .log(plannedID: meal.id) }, edit: { editing = meal },
                                delete: { delete(meal) })
                }
            }
            .accessibilityIdentifier("nutrition.today")
        }
    }

    private func entry(for meal: MealLog) -> FoodLogEntry? {
        let id = meal.id
        return entries.first { $0.mealLogID == id }
    }

    private func delete(_ meal: MealLog) {
        let id = meal.id
        if let entry = entries.first(where: { $0.mealLogID == id }) {
            store.delete(entry, context: context)
        } else {
            context.delete(meal)
            try? context.save()
        }
    }

    private func links(_ today: [MealLog]) -> some View {
        GroupedPanel("Kitchen") {
            if let day = store.plan?.days.first(where: { calendar.isDateInToday($0.date) }),
               !day.meals.allSatisfy({ m in today.contains { $0.name == m.title } }) {
                Button {
                    _ = store.addPlannedMealsToToday(context: context, isDemo: model.isDemo)
                    Haptics.success()
                } label: {
                    SettingsRow(symbol: "calendar.badge.plus", title: "Add today's plan") { FoodChevron() }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("nutrition.planToToday")
            }
            link(.scan, symbol: "camera.viewfinder", title: "Scan a meal", id: "nutrition.scan")
            link(.recipes, symbol: "book.pages", title: "Recipes", id: "nutrition.recipes")
            link(.plan, symbol: "calendar", title: "Weekly plan", id: "nutrition.week")
            link(.groceries, symbol: "cart", title: "Groceries", id: "nutrition.groceries")
            link(.pantry, symbol: "archivebox", title: "Pantry", id: "nutrition.pantry")
            link(.prep, symbol: "frying.pan", title: "Meal prep", id: "nutrition.prep")
            link(.restaurant, symbol: "takeoutbag.and.cup.and.straw", title: "Restaurant estimate", id: "nutrition.restaurant")
        }
    }

    private func link(_ target: NutritionSheet, symbol: String, title: String, id: String) -> some View {
        Button {
            Haptics.tap()
            sheet = target
        } label: {
            SettingsRow(symbol: symbol, title: title) { FoodChevron() }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func sheetContent(_ which: NutritionSheet) -> some View {
        switch which {
        case .recipes:
            SheetStack { RecipeLibraryView() }.canvasSheet([.large])
        case .recipe(let id):
            RecipeDetailView(recipeID: id).canvasSheet([.large])
        case .plan:
            SheetStack { WeeklyPlanView() }.canvasSheet()
        case .groceries:
            SheetStack { GroceryListView() }.canvasSheet()
        case .pantry:
            SheetStack { PantryView() }.canvasSheet()
        case .prep:
            SheetStack { MealPrepView() }.canvasSheet([.large])
        case .restaurant:
            RestaurantEstimateView().canvasSheet()
        case .log(let plannedID):
            FoodLogSheet(plannedMealID: plannedID).formSheetStyle()
        case .scan:
            ScanFlowView(host: .mealLog(model: model, context: context)).formSheetStyle()
        }
    }
}

/// A meal on today's list: the dish illustration, name, slot and energy. Planned meals open the
/// log sheet on that meal; eaten ones can be deleted from the context menu.
struct FoodMealRow: View {
    @Environment(\.surfaceTone) private var tone
    let meal: MealLog
    let open: @MainActor () -> Void
    let edit: @MainActor () -> Void
    let delete: @MainActor () -> Void
    @State private var confirmDelete = false

    private var slotTitle: String { MealLogging.slot(order: meal.slot)?.title ?? "Meal" }
    private var isPlanned: Bool { meal.status == .planned }

    var body: some View {
        // The ••• menu sits beside the row, not inside it, so it stays tappable on planned meals
        // (whose row is itself a button).
        HStack(spacing: 0) {
            content
            // Delete in plain sight, for eaten and planned meals alike (long-press still works).
            Menu {
                if !isPlanned {
                    Button("Edit", systemImage: "pencil") {
                        Haptics.tap()
                        edit()
                    }
                }
                Button(isPlanned ? "Remove from today" : "Delete", systemImage: "trash", role: .destructive) {
                    Haptics.tap()
                    confirmDelete = true
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tone.ink2)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(meal.name)")
            .accessibilityIdentifier("nutrition.meal.more")
        }
        .accessibilityIdentifier("nutrition.meal.\(meal.id.uuidString)")
        .alert(isPlanned ? "Remove \(meal.name)?" : "Delete \(meal.name)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Haptics.warning()
                delete()
            }
            Button("Keep it", role: .cancel) { Haptics.tap() }
        } message: {
            Text(isPlanned ? "It comes off today's plan." : "It comes off today's total.")
        }
    }

    private var content: some View {
        Group {
            if isPlanned {
                Button {
                    Haptics.tap()
                    open()
                } label: { row }
                    .buttonStyle(.plain)
                    .accessibilityHint("Log this planned meal")
            } else {
                row
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            Haptics.tap()
                            confirmDelete = true
                        }
                    }
                    .accessibilityAction(named: "Delete") { confirmDelete = true }
            }
        }
    }

    private var row: some View {
        HStack(spacing: Space.s) {
            FoodArt(category: FoodArtCategory.category(name: meal.name), size: 48)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(meal.name).textStyle(.headline).foregroundStyle(tone.ink).lineLimit(2)
                Text("\(slotTitle) · \(Format.number(meal.kcal)) kcal").textStyle(.footnote)
                    .foregroundStyle(tone.ink2).monospacedDigit()
            }
            Spacer(minLength: Space.xs)
            if isPlanned {
                ProvenanceTag(provenance: .planned)
            } else if meal.isEstimate {
                ProvenanceTag(provenance: .estimated)
            }
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Trailing chevron for kitchen rows.
struct FoodChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.inkTertiary)
            .accessibilityHidden(true)
    }
}
