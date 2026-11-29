import SwiftUI
import SwiftData
import FormCore

/// Today's food log, opened from the Nutrition hero: carbs and fat, every entry logged in
/// Nutrition (swipe-free delete from the menu) and the button that puts today's plan on Today.
/// Shown inside `SheetStack` on the blue canvas; needs `NutritionStore` in the environment.
struct NutritionTodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @Query(sort: \FoodLogEntry.createdAt, order: .reverse) private var entries: [FoodLogEntry]
    @State private var showLog = false

    private var todaysMeals: [MealLog] { allMeals.filter { Calendar.current.isDateInToday($0.day) } }
    private var todaysEntries: [FoodLogEntry] {
        entries.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }
    }

    var body: some View {
        let logged = todaysEntries
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                macroBars(logged)
                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader(title: "Logged")
                    VStack(spacing: 0) {
                        if logged.isEmpty {
                            HStack(spacing: Space.s) {
                                SymbolTile(symbol: "fork.knife", size: 34)
                                Text("Nothing yet").textStyle(.headline).foregroundStyle(Palette.ink)
                                Spacer()
                                Button("Log food") { showLog = true }
                                    .textStyle(.headline)
                                    .frame(minHeight: Size.minTouch)
                                    .accessibilityIdentifier("nutrition.logFood")
                            }
                        } else {
                            ForEach(logged) { entry in
                                LoggedEntryRow(entry: entry) { store.delete(entry, context: context) }
                                if entry.id != logged.last?.id { NutritionDivider() }
                            }
                        }
                    }
                    .landingPanel()
                }
                if let today = store.plan?.days.first(where: { Calendar.current.isDateInToday($0.date) }), !planAdded(today) {
                    Button {
                        _ = store.addPlannedMealsToToday(context: context, isDemo: model.isDemo)
                    } label: {
                        Label("Add plan to Today", systemImage: "calendar.badge.plus")
                            .textStyle(.headline)
                            .foregroundStyle(Palette.onVolt)
                            .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                            .background(Capsule().fill(Palette.volt))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nutrition.planToToday")
                }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.m)
        }
        .scrollIndicators(.hidden)
        .tone(.canvas)
        .background(Palette.canvas)
        .navigationTitle("Today")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log food")
            }
        }
        .sheet(isPresented: $showLog) {
            FoodLogSheet().environment(store).canvasSheet([.large])
        }
    }

    /// Carbs and fat from foods logged in Nutrition. Scans and quick logs carry no macros.
    private func macroBars(_ logged: [FoodLogEntry]) -> some View {
        let carbs = logged.map(\.carbsG).reduce(0, +)
        let fat = logged.map(\.fatG).reduce(0, +)
        return HStack(spacing: Space.m) {
            HeroBar(label: "Carbs", value: carbs, target: model.plan?.carbs, color: Palette.seriesMove,
                    isLogged: !logged.isEmpty)
            HeroBar(label: "Fat", value: fat, target: model.plan?.fat, color: Palette.seriesSleep,
                    isLogged: !logged.isEmpty)
        }
    }

    private func planAdded(_ day: NutritionPlannedDay) -> Bool {
        let names = Set(todaysMeals.map(\.name))
        return day.meals.allSatisfy { names.contains($0.title) }
    }
}
