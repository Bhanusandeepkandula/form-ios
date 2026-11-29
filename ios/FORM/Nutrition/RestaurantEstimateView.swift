import SwiftUI
import SwiftData
import FormCore

/// Restaurant meals as a range that narrows with two questions. Always logged as an estimate.
struct RestaurantEstimateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var dishes: [RestaurantDish] { FoodRestaurant.search(query) }

    var body: some View {
        NavigationStack {
            ScreenScroll(funFact: .food) {
                NutritionSearchField(prompt: "Biryani, dosa, chicken 65", text: $query, accessibilityID: "restaurant.search")
            } content: {
                Panel(title: "Dishes") {
                    ContentStateView(state: dishes.isEmpty ? .empty : .loaded(dishes),
                                     emptyTitle: "No dish matches",
                                     emptyMessage: "Pick the closest one, or log the parts as foods.") { list in
                        VStack(spacing: 0) {
                            ForEach(list) { dish in
                                NavigationLink(value: dish.id) {
                                    DishRow(name: dish.name, detail: rangeText(FoodRestaurant.estimate(dish)))
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                                .accessibilityIdentifier("restaurant.dish.\(dish.id)")
                                if dish.id != list.last?.id { NutritionDivider() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Eating out")
            .navigationBarTitleDisplayMode(.inline)
            .canvasNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Same close as the other kitchen sheets.
                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: { Image(systemName: "xmark") }
                    .canvasBarButton()
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("sheet.close")
                }
            }
            .navigationDestination(for: String.self) { id in
                if let dish = FoodRestaurant.dish(id) {
                    RestaurantQuestionsView(dish: dish) { dismiss() }
                } else {
                    ContentStateView<Int, EmptyView>(state: .failed) { _ in EmptyView() }
                        .tone(.canvas)
                }
            }
        }
        // The pushed page's back button takes the tint: the ambient panelAccent matches the Cobalt canvas.
        .tint(Palette.onCanvas)
    }

    private func rangeText(_ e: RestaurantEstimate) -> String {
        "\(Format.range(e.kcal.lower, e.kcal.upper)) kcal"
    }
}

struct RestaurantQuestionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    let dish: RestaurantDish
    let onSaved: @MainActor () -> Void

    @State private var portion: RestaurantPortion = .unsure
    @State private var oil: RestaurantOil = .unsure
    @State private var eaten: Double = 1
    @State private var slot: MealSlot = .lunch
    @State private var saved = false
    @State private var didSetUp = false

    private var estimate: RestaurantEstimate {
        FoodRestaurant.estimate(dish, portion: portion, oil: oil, fractionEaten: eaten)
    }

    private var todaysEaten: Double {
        DayLedger(entries: allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry)).eatenKcal
    }

    var body: some View {
        ScreenScroll(funFact: .food) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline) {
                    Numeral(value: Format.range(estimate.kcal.lower, estimate.kcal.upper), unit: "kcal", style: .numeralHero)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .animation(Motion.number, value: estimate.kcal.lower)
                    Spacer()
                    ProvenanceTag(provenance: .estimated)
                }
                Text("\(Format.range(estimate.proteinG.lower, estimate.proteinG.upper)) g protein, \(Format.range(estimate.addedFatG.lower, estimate.addedFatG.upper)) g added fat")
                    .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("restaurant.range")
        } content: {
            // Once logged, the answers are fixed; Done closes.
            Group {
                Panel(title: "Plate size") {
                    ForEach(RestaurantPortion.allCases, id: \.self) { p in
                        ChoiceRow(title: p.title, detail: gramsText(p), isSelected: portion == p) {
                            withAnimation(Motion.tap) { portion = p }
                        }
                    }
                }
                if dish.askAboutOil {
                    Panel(title: "Oil") {
                        ForEach(RestaurantOil.allCases, id: \.self) { o in
                            ChoiceRow(title: o.title, isSelected: oil == o) { withAnimation(Motion.tap) { oil = o } }
                        }
                    }
                }
                Panel(title: "Eaten") {
                    Picker("Eaten", selection: $eaten) {
                        Text("All").tag(1.0)
                        Text("Three quarters").tag(0.75)
                        Text("Half").tag(0.5)
                        Text("A quarter").tag(0.25)
                    }
                    .pickerStyle(.menu)
                    .tint(Palette.panelAccent)
                    .frame(minHeight: Size.minTouch)
                    .onChange(of: eaten) { _, _ in Haptics.selection() }
                    // The haptic plays for the person's pick only, not when the sheet picks the current meal.
                    Picker("Meal", selection: Binding(get: { slot }, set: { new in
                        Haptics.selection()
                        slot = new
                    })) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .disabled(saved)
            Panel(title: "Assumptions") {
                ForEach(estimate.assumptions, id: \.self) { line in
                    Text(line).textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
            if saved, let suggestion {
                Panel(title: "For later today") {
                    Text(suggestion).textStyle(.body)
                    Text("No need to skip anything.")
                        .textStyle(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(dish.name)
        .navigationBarTitleDisplayMode(.inline)
        .bottomBar {
            if saved {
                PrimaryButton(title: "Done") { onSaved() }
                    .accessibilityIdentifier("restaurant.done")
            } else {
                PrimaryButton(title: "Log about \(Format.number(estimate.loggedKcal)) kcal") { log() }
                    .accessibilityIdentifier("restaurant.log")
            }
        }
        .tone(.canvas)
        .onAppear {
            guard !didSetUp else { return }
            didSetUp = true
            slot = NutritionText.slot()
        }
    }

    private func gramsText(_ p: RestaurantPortion) -> String {
        let g = dish.grams(p)
        return "\(Format.range(g.lower, g.upper)) g"
    }

    /// A balanced next meal from this week's plan that fits what is left of the range.
    private var suggestion: String? {
        guard let target = model.plan?.calories, let plan = store.plan else { return nil }
        let remaining = ValueRange(max(0, target.lower - todaysEaten), max(0, target.upper - todaysEaten))
        let later = MealSlot.allCases.filter { $0 > slot }
        let options = plan.days.flatMap { $0.meals }.filter { later.contains($0.slot) }
        let proteinLeft = model.plan?.protein.map { max(0, $0.lower - DayLedger(entries: allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry)).eatenProteinG) }
        guard let meal = NutritionLogRules.nextMeal(remainingKcal: remaining, remainingProteinG: proteinLeft, options: options) else { return nil }
        return "\(meal.title), about \(Format.number(meal.nutrition.kcal)) kcal and \(Format.number(meal.nutrition.proteinG)) g protein."
    }

    private func log() {
        let e = estimate
        let nutrients = Nutrients(kcal: e.loggedKcal, proteinG: e.loggedProteinG, carbsG: e.carbsG.midpoint.rounded(),
                                  fatG: max(0, (e.loggedKcal - 4 * e.loggedProteinG - 4 * e.carbsG.midpoint) / 9).rounded())
        let draft = FoodLogDraft(name: dish.name, slot: slot, nutrients: nutrients, kcalRange: e.kcal,
                                 restaurantDishID: dish.id, servings: e.fractionEaten, unit: .serving,
                                 source: .restaurant, provenance: .estimated)
        store.log(draft, context: context, isDemo: model.isDemo)
        Haptics.success()
        withAnimation(Motion.fill) { saved = true }
    }
}

/// A dish with its illustration and range.
struct DishRow: View {
    @Environment(\.surfaceTone) private var tone
    let name: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.s) {
            FoodArt(category: FoodArtCategory.category(name: name), size: 44)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(name).textStyle(.headline).foregroundStyle(tone.ink)
                Label(detail, systemImage: "flame.fill").labelStyle(CompactLabelStyle())
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer(minLength: Space.s)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
