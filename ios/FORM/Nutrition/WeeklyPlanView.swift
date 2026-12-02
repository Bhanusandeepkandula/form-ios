import SwiftUI
import SwiftData
import FormCore

/// The whole week at once: every day with its planned totals, notes and meals (a swap on each,
/// a tap opens the recipe), then the week's range check and swaps. Day chips jump to a day and
/// the sheet opens on today. Planned values are never counted as eaten.
struct WeeklyPlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var didScrollToToday = false
    @State private var swapping: NutritionPlannedMeal?
    @State private var open: NutritionSheet?
    @State private var confirmRebuild = false

    var body: some View {
        ScrollViewReader { proxy in
            ScreenScroll(funFact: .food) {
                summary(proxy)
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
                    if let plan = store.plan {
                        ForEach(plan.days) { day in
                            dayPanel(day).id(day.index)
                        }
                        weekPanel(plan)
                    }
                }
            }
            .onAppear { scrollToToday(proxy) }
            .onChange(of: store.planState) { scrollToToday(proxy) }
        }
        .navigationTitle("This week")
        .canvasNavigationBar()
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
            if case .recipe(let id) = sheet {
                RecipeDetailView(recipeID: id).environment(store).canvasSheet([.large])
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    confirmRebuild = true
                } label: { Image(systemName: "arrow.clockwise") }
                .canvasBarButton()
                .accessibilityLabel("Rebuild the plan")
                .accessibilityIdentifier("plan.rebuild")
            }
        }
        .alert("Rebuild this week's plan?", isPresented: $confirmRebuild) {
            Button("Rebuild") {
                Haptics.press()
                Task {
                    await store.regenerate(context: context, model: model)
                    if store.planState == .ready { Haptics.success() } else if store.planState == .failed { Haptics.error() }
                }
            }
            .accessibilityIdentifier("plan.rebuild.confirm")
            Button("Keep this plan", role: .cancel) { Haptics.tap() }
        } message: {
            Text("You get a fresh set of meals. Meals you swapped may change.")
        }
    }

    /// Opens on today, once, after the days are laid out.
    private func scrollToToday(_ proxy: ScrollViewProxy) {
        guard !didScrollToToday, let plan = store.plan,
              let today = plan.days.first(where: { Calendar.current.isDateInToday($0.date) }) else { return }
        didScrollToToday = true
        guard today.index != plan.days.first?.index else { return }
        Task { @MainActor in proxy.scrollTo(today.index, anchor: .top) }
    }

    @ViewBuilder
    private func summary(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            if let plan = store.plan {
                Text("Daily target \(rangeLine(plan))")
                    .textStyle(.subheadline).foregroundStyle(Palette.onCanvasSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ForEach(plan.days) { day in
                            ChoiceChip(title: NutritionText.weekday(day.date), isSelected: Calendar.current.isDateInToday(day.date)) {
                                withAnimation(Motion.step) { proxy.scrollTo(day.index, anchor: .top) }
                            }
                            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                            .accessibilityHint("Jumps to this day")
                        }
                    }
                    // Day chips scroll to the screen edges instead of clipping at the gutter.
                    .padding(.horizontal, Space.gutter)
                }
                .padding(.horizontal, -Space.gutter)
                .scrollIndicators(.hidden)
            }
        }
    }

    private func dayPanel(_ day: NutritionPlannedDay) -> some View {
        let isToday = Calendar.current.isDateInToday(day.date)
        return Panel(title: isToday ? "Today" : day.date.formatted(.dateTime.weekday(.wide)),
                     subtitle: "\(Format.number(day.totals.kcal)) kcal, \(Format.number(day.totals.proteinG)) g protein planned") {
            ForEach(day.notes, id: \.self) { Notice(text: $0, isAttention: true) }
            VStack(spacing: 0) {
                ForEach(day.meals) { meal in
                    PlannedMealRow(meal: meal, canSwap: true) { swapping = meal }
                        .contentShape(Rectangle())
                        .onTapGesture { openRecipe(meal) }
                        .accessibilityAction(named: "Open recipe") { openRecipe(meal) }
                    if meal.id != day.meals.last?.id { NutritionDivider() }
                }
            }
        }
        .accessibilityIdentifier("plan.day.\(day.index)")
    }

    private func openRecipe(_ meal: NutritionPlannedMeal) {
        guard let id = meal.components.first(where: { !$0.isAddition })?.recipeID else { return }
        Haptics.tap()
        open = .recipe(id)
    }

    private func weekPanel(_ plan: NutritionWeekPlan) -> some View {
        Panel(title: "The week", subtitle: "\(plan.feasibility.daysInRange) of \(plan.days.count) days in range") {
            NutritionWeekStrip(plan: plan)
            if let line = plan.feasibility.messages.first {
                Text(line).textStyle(.footnote).foregroundStyle(.secondary)
            }
            if !plan.request.foodSwaps.isEmpty {
                NutritionDivider()
                ForEach(plan.request.foodSwaps, id: \.self) { swap in
                    Label("\(name(swap.fromFoodID)) to \(name(swap.toFoodID).lowercased())", systemImage: "arrow.left.arrow.right")
                        .textStyle(.subheadline)
                }
                SecondaryButton(title: "Undo swaps") {
                    Task {
                        await store.clearSwaps(context: context, model: model)
                        if store.planState == .ready { Haptics.success() } else if store.planState == .failed { Haptics.error() }
                    }
                }
            }
        }
    }

    private func rangeLine(_ plan: NutritionWeekPlan) -> String {
        var s = "\(Format.range(plan.request.calories.lower, plan.request.calories.upper)) kcal"
        if let p = plan.request.protein { s += ", \(Format.range(p.lower, p.upper)) g protein" }
        return s
    }

    private func name(_ id: String) -> String { store.catalog.food(id)?.plainName ?? id }
}

struct PlannedMealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(NutritionStore.self) private var store
    let meal: NutritionPlannedMeal
    let canSwap: Bool
    let onSwap: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            FoodArt(category: art, size: 52)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(meal.slot.title).textStyle(.footnote).foregroundStyle(tone.ink2)
                Text(meal.title).textStyle(.headline).foregroundStyle(tone.ink)
                HStack(spacing: Space.s) {
                    Label(Format.number(meal.nutrition.kcal), systemImage: "flame.fill")
                    Label("\(Format.number(meal.nutrition.proteinG))g", systemImage: "bolt.fill")
                    if meal.components.contains(where: \.isAddition) {
                        Label("Topped up", systemImage: "plus.circle")
                    }
                }
                .labelStyle(CompactLabelStyle())
                .textStyle(.caption)
                .foregroundStyle(tone.ink2)
                .contentTransition(.numericText())
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(components)
            Spacer(minLength: Space.s)
            if canSwap {
                Button {
                    Haptics.tap()
                    onSwap()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .foregroundStyle(tone.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Swap \(meal.slot.title.lowercased())")
                .accessibilityIdentifier("plan.swap.\(meal.slot.rawValue)")
            }
        }
        .padding(.vertical, Space.s)
    }

    private var art: FoodArtCategory? {
        let main = meal.components.first { !$0.isAddition }.flatMap { c in store.recipes.first { $0.id == c.recipeID } }
        return main.flatMap { FoodArtCategory.category(for: $0) } ?? FoodArtCategory.category(name: meal.title)
    }

    private var components: String {
        meal.components.map { c in
            let name = store.recipes.first { $0.id == c.recipeID }?.name ?? c.recipeID
            return "\(name), \(NutritionText.servings(c.servings))\(c.isAddition ? ", added for your targets" : "")"
        }
        .joined(separator: ". ")
    }
}

/// Plates that can replace a planned meal.
struct MealSwapSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(NutritionStore.self) private var store
    let meal: NutritionPlannedMeal
    let alternatives: [NutritionPlate]
    let onPick: @MainActor (String) -> Void

    var body: some View {
        SheetStack {
            ScreenScroll(funFact: .food) {
                EmptyView()
            } content: {
                Panel(title: meal.title) {
                    ContentStateView(state: alternatives.isEmpty ? .empty : .loaded(alternatives),
                                     emptyTitle: "No other plate fits") { list in
                        VStack(spacing: 0) {
                            ForEach(list) { plate in
                                Button {
                                    Haptics.selection()
                                    onPick(plate.id)
                                    dismiss()
                                } label: { row(plate) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("plan.pick.\(plate.id)")
                                if plate.id != list.last?.id { NutritionDivider() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Swap \(meal.slot.title.lowercased())")
        }
    }

    private func row(_ plate: NutritionPlate) -> some View {
        let first = plate.components.first.flatMap { c in store.recipes.first { $0.id == c.recipeID } }
        return HStack(spacing: Space.s) {
            FoodArt(category: first.flatMap { FoodArtCategory.category(for: $0) } ?? FoodArtCategory.category(name: plate.title), size: 44)
            Text(plate.title).textStyle(.headline).foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Image(systemName: "arrow.left.arrow.right").foregroundStyle(Palette.panelAccent).accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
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
                        .fill(isToday ? tone.accent : (day.fitsTargets ? tone.muted : tone.attention))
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
        .accessibilityElement(children: .contain)
    }

    private func barHeight(_ day: NutritionPlannedDay) -> CGFloat {
        let upper = max(plan.request.calories.upper * 1.15, 1)
        return max(8, CGFloat(min(day.totals.kcal, upper) / upper) * 56)
    }
}
