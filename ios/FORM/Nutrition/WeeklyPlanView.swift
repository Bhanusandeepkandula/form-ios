import SwiftUI
import SwiftData
import FormCore

/// Day by day plan with a swap on every meal. Planned values are never counted as eaten.
struct WeeklyPlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var selectedDay = 0
    @State private var didPickToday = false

    var body: some View {
        ScreenScroll {
            summary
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
                if let plan = store.plan, let day = plan.days.first(where: { $0.index == selectedDay }) ?? plan.days.first {
                    dayPanel(day, plan: plan)
                    weekPanel(plan)
                }
            }
        }
        .navigationTitle("This week")
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await store.regenerate(context: context, model: model) }
                } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Rebuild the plan")
                .accessibilityIdentifier("plan.rebuild")
            }
        }
        .onAppear {
            guard !didPickToday, let plan = store.plan else { return }
            didPickToday = true
            selectedDay = plan.days.first { Calendar.current.isDateInToday($0.date) }?.index ?? 0
        }
    }

    @ViewBuilder
    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            DemoBanner()
            if let plan = store.plan {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.xs) {
                        ForEach(plan.days) { day in
                            ChoiceChip(title: NutritionText.weekday(day.date), isSelected: selectedDay == day.index) {
                                withAnimation(Motion.step) { selectedDay = day.index }
                            }
                            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                        }
                    }
                }
                .scrollIndicators(.hidden)
                if let day = plan.days.first(where: { $0.index == selectedDay }) {
                    HStack(alignment: .top) {
                        BigStat(label: "Planned energy", value: day.totals.kcal, unit: "kcal", provenance: .planned)
                        BigStat(label: "Planned protein", value: day.totals.proteinG, unit: "g", provenance: .planned)
                    }
                    ForEach(day.notes, id: \.self) { Notice(text: $0, isAttention: true) }
                }
            }
        }
    }

    private func dayPanel(_ day: NutritionPlannedDay, plan: NutritionWeekPlan) -> some View {
        Panel(title: day.date.formatted(.dateTime.weekday(.wide)), subtitle: rangeLine(plan)) {
            VStack(spacing: 0) {
                ForEach(day.meals) { meal in
                    PlannedMealRow(meal: meal, alternatives: NutritionWeekPlanner.alternatives(in: plan, day: day.index, slot: meal.slot)) { plateID in
                        withAnimation(Motion.fill) {
                            store.swap(day: day.index, slot: meal.slot, to: plateID, context: context, model: model)
                        }
                    }
                    if meal.id != day.meals.last?.id { NutritionDivider() }
                }
            }
        }
    }

    private func weekPanel(_ plan: NutritionWeekPlan) -> some View {
        Panel(title: "The week", subtitle: "\(plan.feasibility.daysInRange) of \(plan.days.count) days in range") {
            NutritionWeekStrip(plan: plan)
            ForEach(plan.feasibility.messages, id: \.self) { line in
                Text(line).textStyle(.footnote).foregroundStyle(.secondary)
            }
            if !plan.request.foodSwaps.isEmpty {
                NutritionDivider()
                ForEach(plan.request.foodSwaps, id: \.self) { swap in
                    Text("\(name(swap.fromFoodID)) swapped for \(name(swap.toFoodID).lowercased())").textStyle(.callout)
                }
                SecondaryButton(title: "Undo swaps") {
                    Task { await store.clearSwaps(context: context, model: model) }
                }
            }
        }
    }

    private func rangeLine(_ plan: NutritionWeekPlan) -> String {
        var s = "Range \(Format.range(plan.request.calories.lower, plan.request.calories.upper)) kcal"
        if let p = plan.request.protein { s += ", \(Format.range(p.lower, p.upper)) g protein" }
        return s
    }

    private func name(_ id: String) -> String { store.catalog.food(id)?.plainName ?? id }
}

struct PlannedMealRow: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(NutritionStore.self) private var store
    let meal: NutritionPlannedMeal
    let alternatives: [NutritionPlate]
    let onSwap: @MainActor (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.slot.title).textStyle(.footnote).foregroundStyle(tone.ink2)
                Text(meal.title).textStyle(.headline).foregroundStyle(tone.ink)
                Text(components).textStyle(.footnote).foregroundStyle(tone.ink2)
                Text("\(Format.number(meal.nutrition.kcal)) kcal, \(Format.number(meal.nutrition.proteinG)) g protein")
                    .textStyle(.footnote).foregroundStyle(tone.ink2)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: Space.s)
            if !alternatives.isEmpty {
                Menu {
                    ForEach(alternatives) { plate in
                        Button(plate.title) { onSwap(plate.id) }
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .foregroundStyle(tone.accent)
                }
                .accessibilityLabel("Swap \(meal.slot.title.lowercased())")
                .accessibilityIdentifier("plan.swap.\(meal.slot.rawValue)")
            }
        }
        .padding(.vertical, Space.xs)
    }

    private var components: String {
        meal.components.map { c in
            let name = store.recipes.first { $0.id == c.recipeID }?.name ?? c.recipeID
            let portion = NutritionText.servings(c.servings)
            return c.isAddition ? "\(name), \(portion), added for your targets" : "\(name), \(portion)"
        }
        .joined(separator: ". ")
    }
}
