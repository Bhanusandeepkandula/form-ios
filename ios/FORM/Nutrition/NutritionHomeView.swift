import SwiftUI
import SwiftData
import Charts
import FormCore

/// The Nutrition tab landing: today's numbers, quick actions, data-driven insights, the week in
/// a chart, a stack of recipes and the kitchen tools. Every inner screen opens as a bottom sheet.
struct NutritionHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \FoodLogEntry.createdAt, order: .reverse) private var entries: [FoodLogEntry]
    @Query private var pantryItems: [PantryItem]
    @Query private var saved: [SavedMeal]
    @State private var store = NutritionStore()
    @State private var sheet: NutritionSheet?
    @State private var report: GroceryReport?
    @State private var prepDays: [NutritionPrepDay] = []
    @State private var metric: WeekMetric = .energy

    enum WeekMetric: String, CaseIterable, Identifiable {
        case energy = "Energy", protein = "Protein"
        var id: String { rawValue }
    }

    private var todaysMeals: [MealLog] { allMeals.filter { Calendar.current.isDateInToday($0.day) } }
    private var ledger: DayLedger { DayLedger(entries: todaysMeals.map(\.entry)) }
    private var todaysEntries: [FoodLogEntry] {
        entries.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }
    }
    private var pantry: [PantryItem] { pantryItems.filter { $0.isDemo == model.isDemo } }

    private var records: [NutritionMealRecord] {
        allMeals.map { NutritionMealRecord(day: $0.day, name: $0.name, status: $0.status, kcal: $0.kcal, proteinG: $0.proteinG) }
    }

    private var week: [NutritionDayTotal] { NutritionInsights.dailyTotals(records, endingOn: .now) }

    private var insights: [NutritionInsight] {
        NutritionInsights.insights(NutritionInsightInput(
            meals: records, now: .now, kcalTarget: model.plan?.calories, proteinTarget: model.plan?.protein,
            budgetUSD: store.budget(model), weekSpendUSD: report?.checkoutUSD, prepDays: prepDays))
    }

    var body: some View {
        NavigationStack {
            ScreenScroll {
                hero
            } content: {
                QuickActionRow(actions: quickActions)
                insightList
                weekPanel
                recipeStack
                todayPanel
                kitchenPanel
            }
            .logToastHost()
            .navigationTitle("Nutrition")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .formNavigationSubtitle(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .log } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log food")
                        .accessibilityIdentifier("nutrition.addFood")
                }
            }
            .sheet(item: $sheet, onDismiss: { Task { await refreshWeek() } }) { which in
                sheetContent(which).environment(store)
            }
        }
        .environment(store)
        .task(id: planKey) {
            if model.isDemo { NutritionDemoData.seedIfNeeded(in: context) }
            await store.loadPlan(context: context, model: model)
            await refreshWeek()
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

    /// Grocery spend and prep days for the insights, computed off the main thread where heavy.
    private func refreshWeek() async {
        report = store.groceryReport(pantryItems: pantry, context: context, model: model)
        guard let plan = store.plan else {
            prepDays = []
            return
        }
        let recipes = store.recipes
        let calendar = Calendar.current
        let sessions = await Task.detached(priority: .utility) {
            MealPrepPlanner.sessions(for: plan, recipes: recipes, calendar: calendar)
        }.value
        prepDays = sessions.map { NutritionPrepDay(date: $0.date, minutes: $0.totalMinutes) }
    }

    // MARK: Sheets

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
        case .log:
            FoodLogSheet().canvasSheet([.large])
        case .scan:
            ScanFlowView(host: .live(model: model, context: context)).canvasSheet([.large])
        }
    }

    private var quickActions: [QuickAction] {
        [QuickAction("Log", symbol: "plus") { sheet = .log },
         QuickAction("Scan", symbol: "camera.viewfinder") { sheet = .scan },
         QuickAction("Plan", symbol: "calendar") { sheet = .plan },
         QuickAction("Groceries", symbol: "cart") { sheet = .groceries }]
    }

    // MARK: Hero

    @ViewBuilder
    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            if let kcal = model.plan?.calories {
                let protein = model.plan?.protein
                HStack(spacing: Space.l) {
                    ZStack {
                        RingStack(rings: rings(kcal: kcal, protein: protein), lineWidth: 16, gap: 4)
                        VStack(spacing: 0) {
                            Text(Format.number(ledger.eatenKcal)).textStyle(.numeralMedium)
                                .foregroundStyle(Palette.onCanvas)
                                .contentTransition(.numericText())
                            Text("kcal").textStyle(.caption).foregroundStyle(Palette.onCanvas.opacity(0.8))
                        }
                    }
                    .frame(width: 148, height: 148)
                    VStack(alignment: .leading, spacing: Space.s) {
                        RingLegendRow(color: Palette.seriesEnergy, label: "Energy", value: Format.number(ledger.eatenKcal),
                                      target: Format.range(kcal.lower, kcal.upper))
                        if let protein {
                            RingLegendRow(color: Palette.seriesProtein, label: "Protein",
                                          value: "\(Format.number(ledger.eatenProteinG)) g",
                                          target: Format.range(protein.lower, protein.upper))
                        } else {
                            Label("Protein on hold", systemImage: "stethoscope")
                                .textStyle(.footnote).foregroundStyle(Palette.onCanvas.opacity(0.8))
                        }
                    }
                }
                .animation(Motion.number, value: ledger.eatenKcal)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(heroLabel(kcal: kcal, protein: protein))
                .accessibilityIdentifier("nutrition.energy")
                macroBars
            } else {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
            }
        }
    }

    private func rings(kcal: ValueRange, protein: ValueRange?) -> [RingStack.Ring] {
        var out = [RingStack.Ring(id: "energy", progress: ledger.eatenKcal / max(kcal.midpoint, 1), color: Palette.seriesEnergy)]
        if let protein {
            out.append(RingStack.Ring(id: "protein", progress: ledger.eatenProteinG / max(protein.midpoint, 1),
                                      color: Palette.seriesProtein))
        }
        return out
    }

    private func heroLabel(kcal: ValueRange, protein: ValueRange?) -> String {
        var s = "Eaten today \(Format.number(ledger.eatenKcal)) kilocalories of \(Format.range(kcal.lower, kcal.upper))"
        if let protein { s += ", protein \(Format.number(ledger.eatenProteinG)) of \(Format.range(protein.lower, protein.upper)) grams" }
        if ledger.plannedRemainingKcal > 0 { s += ", \(Format.number(ledger.plannedRemainingKcal)) planned" }
        return s
    }

    /// Carbs and fat from foods logged in Nutrition. Scans and quick logs carry no macros.
    @ViewBuilder
    private var macroBars: some View {
        let carbs = todaysEntries.map(\.carbsG).reduce(0, +)
        let fat = todaysEntries.map(\.fatG).reduce(0, +)
        HStack(spacing: Space.m) {
            HeroBar(label: "Carbs", value: carbs, target: model.plan?.carbs, color: Palette.seriesMove,
                    isLogged: !todaysEntries.isEmpty)
            HeroBar(label: "Fat", value: fat, target: model.plan?.fat, color: Palette.seriesSleep,
                    isLogged: !todaysEntries.isEmpty)
        }
    }

    // MARK: Insights

    @ViewBuilder
    private var insightList: some View {
        if !insights.isEmpty {
            VStack(spacing: Space.s) {
                ForEach(insights) { insight in
                    InsightCard(kind: Self.kind(insight.kind), symbol: insight.symbol, headline: insight.headline,
                                evidence: insight.evidence, series: insight.series,
                                actionTitle: insight.action.map { Self.actionTitle($0) },
                                action: insightAction(insight.action))
                        .accessibilityIdentifier("nutrition.insight.\(insight.id)")
                }
            }
        }
    }

    private func insightAction(_ a: NutritionInsight.Action?) -> (@MainActor () -> Void)? {
        guard let a else { return nil }
        return { perform(a) }
    }

    private nonisolated static func kind(_ k: NutritionInsight.Kind) -> InsightCard.Kind {
        switch k {
        case .good: .good
        case .watch: .watch
        case .info: .info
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
        case .log: sheet = .log
        case .plan: sheet = .plan
        case .groceries: sheet = .groceries
        case .prep: sheet = .prep
        }
    }

    // MARK: Week chart

    private var weekPanel: some View {
        Panel(title: "Last 7 days") {
            Picker("Show", selection: $metric) {
                ForEach(WeekMetric.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("nutrition.weekMetric")
            if week.filter(\.isLogged).isEmpty {
                ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "Log a meal to start") { _ in EmptyView() }
            } else {
                WeekIntakeChart(days: week, metric: metric,
                                target: metric == .energy ? model.plan?.calories : model.plan?.protein)
            }
        }
    }

    // MARK: Recipe stack

    /// Favourites first, then recipes for the coming meal.
    private var stackRecipes: [Recipe] {
        let slot = NutritionText.slot()
        let library = store.library(model)
        let favs = library.filter { store.isFavourite($0.id, saved: saved, isDemo: model.isDemo) }
        let forSlot = library.filter { $0.slots.contains(slot) && $0.role != .carb && !favs.contains($0) }
        return Array((favs + forSlot).prefix(8))
    }

    private var recipeStack: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: "Recipes", action: "All \(store.library(model).count)") { sheet = .recipes }
                .accessibilityIdentifier("nutrition.recipes")
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.s) {
                    ForEach(stackRecipes) { recipe in
                        Button { sheet = .recipe(recipe.id) } label: {
                            RecipeStackCard(recipe: recipe,
                                            isFavourite: store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo))
                        }
                        .buttonStyle(.plain)
                        .recipeActions(recipe) { sheet = .recipe($0) }
                        .containerRelativeFrame(.horizontal, count: 5, span: 3, spacing: Space.s)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(reduceMotion ? 1 : (phase.isIdentity ? 1 : 0.92))
                                .opacity(phase.isIdentity ? 1 : 0.7)
                        }
                        .accessibilityIdentifier("nutrition.stack.\(recipe.id)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Space.gutter, for: .scrollContent)
            .padding(.horizontal, -Space.gutter)
        }
    }

    // MARK: Today

    private var todayPanel: some View {
        Panel(title: "Logged today") {
            if todaysEntries.isEmpty {
                HStack(spacing: Space.s) {
                    SymbolTile(symbol: "fork.knife", size: 34)
                    Text("Nothing yet").textStyle(.headline)
                    Spacer()
                    Button("Log food") { sheet = .log }
                        .textStyle(.headline)
                        .frame(minHeight: Size.minTouch)
                        .accessibilityIdentifier("nutrition.logFood")
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(todaysEntries) { entry in
                        LoggedEntryRow(entry: entry) { store.delete(entry, context: context) }
                        if entry.id != todaysEntries.last?.id { NutritionDivider() }
                    }
                }
            }
            if let today = store.plan?.days.first(where: { Calendar.current.isDateInToday($0.date) }), !todayPlanAdded(today) {
                Button {
                    _ = store.addPlannedMealsToToday(context: context, isDemo: model.isDemo)
                } label: {
                    Label("Put today's plan on Today", systemImage: "calendar.badge.plus")
                        .textStyle(.headline)
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Palette.panelAccent)
                .accessibilityIdentifier("nutrition.planToToday")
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
                kitchenRow(.plan, "calendar", "Plan", planValue, id: "nutrition.week")
                NutritionDivider()
                kitchenRow(.groceries, "cart", "Groceries", report.map { NutritionText.usd($0.checkoutUSD) }, id: "nutrition.groceries")
                NutritionDivider()
                kitchenRow(.pantry, "archivebox", "Pantry", pantry.isEmpty ? nil : "\(pantry.count)", id: "nutrition.pantry")
                NutritionDivider()
                kitchenRow(.prep, "frying.pan", "Meal prep", prepValue, id: "nutrition.prep")
                NutritionDivider()
                kitchenRow(.restaurant, "takeoutbag.and.cup.and.straw", "Eating out", nil, id: "nutrition.restaurant")
            }
        }
    }

    private func kitchenRow(_ target: NutritionSheet, _ symbol: String, _ title: String, _ value: String?, id: String) -> some View {
        Button { sheet = target } label: {
            NutritionLinkRow(symbol: symbol, title: title, value: value)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var planValue: String? {
        switch store.planState {
        case .ready:
            guard let plan = store.plan else { return nil }
            return "\(plan.feasibility.daysInRange)/\(plan.days.count) in range"
        case .loading: return "…"
        case .blocked: return "On hold"
        case .failed: return "Retry"
        case .idle: return nil
        }
    }

    private var prepValue: String? {
        let today = Calendar.current.startOfDay(for: .now)
        guard let next = prepDays.first(where: { $0.date >= today }) else { return nil }
        return next.date.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// Thin progress bar for a macro in the hero. A dash when nothing with macros was logged.
struct HeroBar: View {
    let label: String
    let value: Double
    let target: ValueRange?
    let color: Color
    let isLogged: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvas.opacity(0.8))
                Spacer(minLength: 0)
                Text(isLogged ? "\(Format.number(value)) g" : "—").textStyle(.headline).foregroundStyle(Palette.onCanvas)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let target {
                    Text("/ \(Format.range(target.lower, target.upper))").textStyle(.caption)
                        .foregroundStyle(Palette.onCanvas.opacity(0.72))
                }
            }
            GeometryReader { geo in
                Capsule().fill(Palette.canvasTrack)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color)
                            .frame(width: geo.size.width * min(1, value / max(target?.midpoint ?? max(value, 1), 1)))
                    }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.fill, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLogged ? "\(label) \(Format.number(value)) grams" : "\(label) not logged")
    }
}

/// Seven days of energy or protein as bars, with the target band and today highlighted.
struct WeekIntakeChart: View {
    @Environment(\.surfaceTone) private var tone
    let days: [NutritionDayTotal]
    let metric: NutritionHomeView.WeekMetric
    let target: ValueRange?

    private var unit: String { metric == .energy ? "kcal" : "g" }
    private func value(_ d: NutritionDayTotal) -> Double { metric == .energy ? d.kcal : d.proteinG }

    var body: some View {
        let logged = days.filter(\.isLogged)
        Chart {
            if let target, let first = days.first?.date, let end = Calendar.current.date(byAdding: .day, value: 1, to: days.last?.date ?? first) {
                RectangleMark(xStart: .value("Start", first), xEnd: .value("End", end),
                              yStart: .value("Target low", target.lower), yEnd: .value("Target high", target.upper))
                    .foregroundStyle(tone.accent.opacity(0.12))
                    .accessibilityHidden(true)
                RuleMark(y: .value("Target", target.lower))
                    .foregroundStyle(tone.accent.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target").textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                    .accessibilityHidden(true)
            }
            ForEach(logged) { day in
                let isToday = Calendar.current.isDateInToday(day.date)
                BarMark(x: .value("Day", day.date, unit: .day), y: .value(unit, value(day)), width: .ratio(0.55))
                    .foregroundStyle(isToday ? tone.accent : tone.accent.opacity(0.45))
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        if isToday {
                            Text(Format.compact(value(day))).textStyle(.caption).foregroundStyle(tone.ink)
                        }
                    }
                    .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue("\(Format.number(value(day))) \(unit)\(isToday ? ", today so far" : "")")
            }
        }
        .chartXScale(domain: (days.first?.date ?? .now)...(Calendar.current.date(byAdding: .day, value: 1, to: days.last?.date ?? .now) ?? .now))
        .chartXAxis {
            AxisMarks(values: days.map(\.date)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel { Text(Format.compact(v.as(Double.self) ?? 0)).textStyle(.caption) }
            }
        }
        .frame(height: 180)
        .animation(Motion.fill, value: metric)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(summary(logged))
    }

    private func summary(_ logged: [NutritionDayTotal]) -> String {
        guard !logged.isEmpty else { return "No days logged" }
        let avg = logged.map(value).reduce(0, +) / Double(logged.count)
        var s = "\(metric.rawValue), \(logged.count) of 7 days logged, average \(Format.number(avg)) \(unit)"
        if let target {
            let hits = logged.filter { target.contains(value($0)) }.count
            s += ", \(hits) in the target range"
        }
        return s
    }
}

/// One logged entry with its portion and kind.
struct LoggedEntryRow: View {
    @Environment(\.surfaceTone) private var tone
    let entry: FoodLogEntry
    let onDelete: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).textStyle(.headline).foregroundStyle(tone.ink).lineLimit(1)
                Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2).monospacedDigit()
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

    private var symbol: String {
        switch entry.slot {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .snack: "carrot"
        case .dinner: "moon.stars"
        }
    }

    private var detail: String {
        let kcal = entry.kcalRange.map { "\(Format.range($0.lower, $0.upper)) kcal" } ?? "\(Format.number(entry.kcal)) kcal"
        return [kcal, "\(Format.number(entry.proteinG)) g protein"].joined(separator: " · ")
    }
}
