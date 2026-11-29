import SwiftUI
import SwiftData
import Charts
import FormCore

/// The Nutrition tab landing: today's rings, quick actions, the top insight (the rest on a sheet),
/// the week in a chart and three kitchen links (See all shows the rest). Today's log, carbs and fat
/// open from the hero; recipes from the kitchen list. Every inner screen opens as a bottom sheet.
struct NutritionHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \FoodLogEntry.createdAt, order: .reverse) private var entries: [FoodLogEntry]
    @Query private var pantryItems: [PantryItem]
    @State private var store = NutritionStore()
    @State private var sheet: NutritionSheet?
    @State private var report: GroceryReport?
    @State private var prepDays: [NutritionPrepDay] = []
    @State private var metric: WeekMetric = .energy
    @Environment(\.dynamicTypeSize) private var typeSize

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
                VStack(alignment: .leading, spacing: Space.xl) {
                    QuickActionRow(actions: quickActions)
                    insightList
                    weekPanel
                    kitchenList
                }
            }
            .logToastHost()
            .navigationTitle("Nutrition")
            .toolbarColorScheme(.dark, for: .navigationBar)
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
        case .today:
            SheetStack { NutritionTodayView() }.canvasSheet()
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
                // Ring beside the legend; stacked at accessibility text sizes.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.l))
                    : AnyLayout(HStackLayout(spacing: Space.l))
                layout {
                    ZStack {
                        RingStack(rings: rings(kcal: kcal, protein: protein), lineWidth: 18, gap: 4)
                        VStack(spacing: 0) {
                            Text(Format.number(ledger.eatenKcal)).textStyle(.numeralLarge)
                                .foregroundStyle(Palette.onCanvas)
                                .contentTransition(.numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text("of \(Format.compact(kcal.lower))–\(Format.compact(kcal.upper))")
                                .textStyle(.caption).foregroundStyle(Palette.onCanvas.opacity(0.8))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, 44)
                    }
                    .frame(width: 172, height: 172)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(heroLabel(kcal: kcal, protein: protein))
                    .accessibilityIdentifier("nutrition.energy")
                    // Energy lives in the ring's centre, so the legend carries protein only.
                    VStack(alignment: .leading, spacing: Space.m) {
                        if let protein {
                            RingLegendRow(color: Palette.seriesProtein, label: "Protein",
                                          value: "\(Format.number(ledger.eatenProteinG)) g",
                                          target: Format.range(protein.lower, protein.upper))
                        } else {
                            Label("On hold", systemImage: "stethoscope")
                                .textStyle(.footnote).foregroundStyle(Palette.onCanvas.opacity(0.8))
                                .accessibilityLabel("Protein target on hold")
                        }
                        todayLink
                    }
                }
                .animation(Motion.number, value: ledger.eatenKcal)
            } else {
                Notice(text: model.plan?.blockers.first?.message ?? "Finish your profile to see targets.")
                todayLink
            }
        }
    }

    private var todayTitle: String {
        todaysEntries.isEmpty ? "Today" : "\(todaysEntries.count) logged"
    }

    /// Today's log, carbs and fat, one tap from the hero.
    private var todayLink: some View {
        Button { sheet = .today } label: {
            Label(todayTitle, systemImage: "list.bullet")
                .labelStyle(.titleAndIcon)
                .textStyle(.callout).fontWeight(.semibold)
                .foregroundStyle(Palette.onCanvas)
                .padding(.horizontal, Space.s)
                .frame(minHeight: 36)
                .background(Capsule().fill(Palette.canvasTrack))
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(todaysEntries.isEmpty ? "Today's log" : "Today's log, \(todaysEntries.count) entries")
        .accessibilityIdentifier("nutrition.today")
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

    // MARK: Insights

    /// The top-ranked insight; the rest open on a sheet.
    private var insightList: some View {
        InsightStack(items: insights.map { insight in
            InsightItem(id: insight.id, kind: Self.kind(insight.kind), symbol: insight.symbol, headline: insight.headline,
                        evidence: insight.evidence, series: insight.series,
                        actionTitle: insight.action.map { Self.actionTitle($0) },
                        action: insightAction(insight.action), identifier: "nutrition.insight.\(insight.id)")
        })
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
        Panel(title: "7 days") {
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

    // MARK: Kitchen

    private struct KitchenLink: Identifiable {
        let id: String
        let target: NutritionSheet
        let symbol: String
        let title: String
        let value: String?
    }

    /// Recipes, prep and pantry first; Eating out, Plan and Groceries (also quick actions) under See all.
    private var kitchenLinks: [KitchenLink] {
        [KitchenLink(id: "nutrition.recipes", target: .recipes, symbol: "book.pages", title: "Recipes",
                     value: "\(store.library(model).count)"),
         KitchenLink(id: "nutrition.prep", target: .prep, symbol: "frying.pan", title: "Meal prep", value: prepValue),
         KitchenLink(id: "nutrition.pantry", target: .pantry, symbol: "archivebox", title: "Pantry",
                     value: pantry.isEmpty ? nil : "\(pantry.count)"),
         KitchenLink(id: "nutrition.restaurant", target: .restaurant, symbol: "takeoutbag.and.cup.and.straw",
                     title: "Eating out", value: nil),
         KitchenLink(id: "nutrition.week", target: .plan, symbol: "calendar", title: "Plan", value: planValue),
         KitchenLink(id: "nutrition.groceries", target: .groceries, symbol: "cart", title: "Groceries",
                     value: report.map { NutritionText.usd($0.checkoutUSD) })]
    }

    private var kitchenList: some View {
        ShortList(title: "Kitchen", items: kitchenLinks) { link in
            Button { sheet = link.target } label: {
                LandingLinkRow(symbol: link.symbol, title: link.title, value: link.value)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(link.id)
        }
    }

    private var planValue: String? {
        switch store.planState {
        case .ready:
            guard let plan = store.plan else { return nil }
            return "\(plan.feasibility.daysInRange)/\(plan.days.count)"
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
        .frame(minHeight: 180, maxHeight: 260)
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
            if entry.provenance == .estimated { ProvenanceTag(provenance: .estimated) }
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
