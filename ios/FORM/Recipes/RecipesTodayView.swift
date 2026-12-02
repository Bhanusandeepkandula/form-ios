import SwiftUI
import SwiftData
import FormCore

/// The Recipes tab's first page: today's meals from the week's meal plan with the day's planned
/// totals (planned, never counted as eaten), a swap on every meal, then today's recipes as
/// cards. The calendar button opens the whole week; swipe left, or the book button, for the
/// library.
struct RecipesTodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedMeal]
    let onLibrary: @MainActor () -> Void

    @State private var swapping: NutritionPlannedMeal?
    @State private var open: NutritionSheet?

    var body: some View {
        let day = today
        ScreenScroll(funFact: .food) {
            header(day)
        } content: {
            switch store.planState {
            case .idle, .loading:
                Panel(title: "Meals") { ContentStateView<Int, EmptyView>(state: .loading) { _ in EmptyView() } }
            case .blocked(let message):
                Panel(title: "Meals") {
                    ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "No plan yet", emptyMessage: message) { _ in EmptyView() }
                }
            case .failed:
                Panel(title: "Meals") {
                    ContentStateView<Int, EmptyView>(state: .failed, retry: {
                        Task { await store.regenerate(context: context, model: model) }
                    }) { _ in EmptyView() }
                }
            case .ready:
                if let day {
                    Panel(title: "Meals", subtitle: "Tap a meal for its recipe") {
                        VStack(spacing: 0) {
                            ForEach(day.meals) { meal in
                                mealRow(meal)
                                if meal.id != day.meals.last?.id { NutritionDivider() }
                            }
                        }
                    }
                    recipesGrid(day)
                } else {
                    Panel(title: "Meals") {
                        ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "Today isn't planned",
                                                         emptyMessage: "Open the week to rebuild the plan.") { _ in EmptyView() }
                    }
                }
            }
        }
        .task { await store.loadPlan(context: context, model: model) }
        .sheet(item: $swapping) { meal in
            MealSwapSheet(meal: meal, alternatives: store.plan.map {
                NutritionWeekPlanner.alternatives(in: $0, day: meal.dayIndex, slot: meal.slot, recipes: store.recipes)
            } ?? []) { plateID in
                withAnimation(Motion.fill) {
                    store.swap(day: meal.dayIndex, slot: meal.slot, to: plateID, context: context, model: model)
                }
            }
            .environment(store)
            .canvasSheet()
        }
        .sheet(item: $open) { sheet in
            switch sheet {
            case .recipe(let id):
                RecipeDetailView(recipeID: id).environment(store).canvasSheet([.large])
            case .plan:
                SheetStack { WeeklyPlanView() }.environment(store).canvasSheet()
            default:
                EmptyView()
            }
        }
        .accessibilityIdentifier("recipes.today")
    }

    /// Today's day of this week's plan.
    private var today: NutritionPlannedDay? {
        store.plan?.days.first { Calendar.current.isDateInToday($0.date) }
    }

    private func header(_ day: NutritionPlannedDay?) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Today").textStyle(.display).foregroundStyle(Palette.onCanvas)
                        .accessibilityAddTraits(.isHeader)
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                }
                Spacer(minLength: Space.s)
                GlassIconButton(systemImage: "calendar", accessibilityLabel: "This week") { open = .plan }
                    .accessibilityIdentifier("recipes.today.week")
                GlassIconButton(systemImage: "book.fill", accessibilityLabel: "Recipe library") { onLibrary() }
                    .accessibilityIdentifier("recipes.today.library")
            }
            if let day {
                HStack(spacing: Space.m) {
                    PlanStatTile(symbol: "flame.fill", value: day.totals.kcal, unit: "kcal", label: "Energy")
                    PlanStatTile(symbol: "bolt.fill", value: day.totals.proteinG, unit: "g", label: "Protein")
                }
                ForEach(day.notes, id: \.self) { Notice(text: $0, isAttention: true) }
            }
        }
    }

    /// Every recipe in today's meals (toppings included), in meal order, as library cards.
    @ViewBuilder
    private func recipesGrid(_ day: NutritionPlannedDay) -> some View {
        let ids = day.meals.flatMap { $0.components.map(\.recipeID) }
        let recipes = ids.enumerated().filter { ids.firstIndex(of: $0.element) == $0.offset }
            .compactMap { store.recipe($0.element, model: model) }
        if !recipes.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Today's recipes").textStyle(.sectionTitle).foregroundStyle(Palette.onCanvas)
                    .accessibilityAddTraits(.isHeader)
                TileGrid {
                    ForEach(recipes, id: \.id) { recipe in
                        Button {
                            Haptics.tap()
                            open = .recipe(recipe.id)
                        } label: {
                            RecipeGridCard(recipe: recipe, isFavourite: store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo))
                        }
                        .buttonStyle(RecipeTileButtonStyle())
                        .accessibilityIdentifier("recipes.today.recipe.\(recipe.id)")
                    }
                }
            }
        }
    }

    /// The planned meal; a tap opens its main recipe, the swap button swaps it.
    @ViewBuilder
    private func mealRow(_ meal: NutritionPlannedMeal) -> some View {
        let recipeID = meal.components.first { !$0.isAddition }?.recipeID
        PlannedMealRow(meal: meal, canSwap: true) { swapping = meal }
            .contentShape(Rectangle())
            .onTapGesture {
                guard let recipeID else { return }
                Haptics.tap()
                open = .recipe(recipeID)
            }
            .accessibilityAction(named: "Open recipe") {
                if let recipeID { open = .recipe(recipeID) }
            }
            .accessibilityIdentifier("recipes.today.meal.\(meal.slot.rawValue)")
    }
}

/// A planned total on the canvas: its symbol on a solid circle in the theme's accent (both tiles
/// alike, and nothing see-through to muddy into the canvas), the Planned tag, then the number
/// and what it is.
private struct PlanStatTile: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let value: Double
    let unit: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .center, spacing: Space.xs) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.onVolt)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Palette.volt))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                ProvenanceTag(provenance: .planned)
            }
            Numeral(value: Format.number(value), unit: unit, style: .numeralMedium)
                .contentTransition(.numericText())
            Text(label).textStyle(.subheadline).foregroundStyle(tone.ink2)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(tone.unselected))
        .accessibilityElement(children: .combine)
    }
}
