import SwiftUI
import SwiftData
import FormCore

// Recipe cards for the landing stack and the library grid, and the actions every recipe offers
// (log, plan, swap, favourite, groceries, share) from a context menu or the recipe page.

/// Big card in the landing page's horizontal stack.
struct RecipeStackCard: View {
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe
    var isFavourite = false

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        VStack(alignment: .leading, spacing: Space.s) {
            ZStack(alignment: .topTrailing) {
                FoodArt(recipe: recipe, size: 172)
                    .frame(maxWidth: .infinity)
                if isFavourite {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Palette.attention)
                        .padding(Space.xs)
                        .accessibilityLabel("Favourite")
                }
            }
            Text(recipe.name).textStyle(.headline).foregroundStyle(Palette.ink)
                .lineLimit(2, reservesSpace: true)
            HStack(spacing: Space.xs) {
                if let n {
                    MetaChip(symbol: "flame.fill", text: "\(Format.number(n.perServing.kcal))")
                    MetaChip(symbol: "bolt.fill", text: "\(Format.number(n.perServing.proteinG)) g")
                }
                MetaChip(symbol: "clock", text: "\(recipe.totalMinutes)m")
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .contentShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecipeCardText.label(recipe, n, isFavourite: isFavourite))
        .accessibilityAddTraits(.isButton)
    }
}

/// Compact card in the two-column library grid.
struct RecipeGridCard: View {
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe
    var isFavourite = false

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        VStack(alignment: .leading, spacing: Space.xs) {
            ZStack(alignment: .topTrailing) {
                FoodArt(recipe: recipe, size: 112).frame(maxWidth: .infinity)
                if isFavourite {
                    Image(systemName: "heart.fill").font(.footnote).foregroundStyle(Palette.attention)
                        .accessibilityHidden(true)
                }
            }
            Text(recipe.name).textStyle(.headline).foregroundStyle(Palette.ink)
                .lineLimit(2, reservesSpace: true)
            HStack(spacing: Space.xs) {
                if let n {
                    Label(Format.number(n.perServing.kcal), systemImage: "flame.fill")
                    Label("\(Format.number(n.perServing.proteinG))g", systemImage: "bolt.fill")
                }
            }
            .labelStyle(CompactLabelStyle())
            .textStyle(.caption)
            .foregroundStyle(Palette.inkSecondary)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .contentShape(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecipeCardText.label(recipe, n, isFavourite: isFavourite))
        .accessibilityAddTraits(.isButton)
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.symbolRenderingMode(.hierarchical).foregroundStyle(Palette.panelAccent)
            configuration.title.monospacedDigit()
        }
    }
}

enum RecipeCardText {
    static func label(_ recipe: Recipe, _ n: RecipeNutrition?, isFavourite: Bool) -> String {
        var parts = [recipe.name]
        if let n { parts.append("\(Format.number(n.perServing.kcal)) kcal, \(Format.number(n.perServing.proteinG)) grams protein") }
        parts.append("\(recipe.totalMinutes) minutes")
        if isFavourite { parts.append("favourite") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Actions

/// Sheets a recipe action opens.
enum RecipeActionSheet: String, Identifiable {
    case log, plan, swap
    var id: String { rawValue }
}

extension View {
    /// Long-press menu with every recipe action. `open` shows another recipe's page.
    func recipeActions(_ recipe: Recipe, open: @escaping @MainActor (String) -> Void) -> some View {
        modifier(RecipeActionsModifier(recipe: recipe, open: open))
    }
}

struct RecipeActionsModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query private var saved: [SavedMeal]
    @Query private var pantryItems: [PantryItem]
    let recipe: Recipe
    let open: @MainActor (String) -> Void
    @State private var sheet: RecipeActionSheet?
    @State private var pendingOpen: String?
    @State private var added = 0

    func body(content: Content) -> some View {
        let favourite = store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo)
        content
            .contextMenu {
                Button("Log it", systemImage: "plus") { sheet = .log }
                if store.plan != nil {
                    Button("Add to plan", systemImage: "calendar.badge.plus") { sheet = .plan }
                }
                Button("Swap", systemImage: "arrow.triangle.2.circlepath") { sheet = .swap }
                Button(favourite ? "Remove favourite" : "Favourite", systemImage: favourite ? "heart.slash" : "heart") {
                    store.toggleFavourite(recipe, saved: saved, context: context, isDemo: model.isDemo)
                }
                Button("Add to groceries", systemImage: "cart.badge.plus") {
                    store.addToGroceries(recipe, servings: recipe.servings, pantryItems: pantryItems,
                                         context: context, isDemo: model.isDemo)
                    added += 1
                }
                ShareLink(item: RecipeActions.shareText(recipe, servings: recipe.servings, catalog: store.catalog)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            .sensoryFeedback(.success, trigger: added)
            .sheet(item: $sheet, onDismiss: {
                // Open the swapped recipe only after this sheet is gone.
                if let id = pendingOpen {
                    pendingOpen = nil
                    open(id)
                }
            }) { which in
                RecipeActionSheetContent(which: which, recipe: recipe) { id in
                    pendingOpen = id
                    sheet = nil
                }
                .environment(store)
            }
    }
}

/// Body of the log, plan and swap sheets, shared by cards and the recipe page. `open` receives
/// the recipe picked in Swap; the presenter closes this sheet and shows it.
struct RecipeActionSheetContent: View {
    @Environment(\.dismiss) private var dismiss
    let which: RecipeActionSheet
    let recipe: Recipe
    let open: @MainActor (String) -> Void

    var body: some View {
        switch which {
        case .log:
            NavigationStack {
                PortionEditorView(item: .recipe(recipe.id)) { dismiss() }
                    .toolbarColorScheme(.dark, for: .navigationBar)
            }
            .canvasSheet([.large])
        case .plan:
            PlanPickerSheet(recipe: recipe).canvasSheet()
        case .swap:
            SimilarRecipesSheet(recipe: recipe, onPick: open).canvasSheet()
        }
    }
}

/// Upcoming meals the recipe can take over. Picking one swaps the plan.
struct PlanPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let recipe: Recipe
    @State private var slots: [RecipePlanSlot]?
    @State private var done = false

    var body: some View {
        SheetStack {
            ScreenScroll {
                HStack(spacing: Space.s) {
                    FoodArt(recipe: recipe, size: 56)
                    Text(recipe.name).textStyle(.headline)
                }
            } content: {
                Panel(title: "Pick a meal") {
                    if let slots {
                        ContentStateView(state: slots.isEmpty ? .empty : .loaded(slots),
                                         emptyTitle: "No open meal this week",
                                         emptyMessage: "It doesn't fit a plate in your plan yet.") { list in
                            VStack(spacing: 0) {
                                ForEach(list) { slot in
                                    Button { add(slot) } label: { row(slot) }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("planPick.\(slot.id)")
                                    if slot.id != list.last?.id { NutritionDivider() }
                                }
                            }
                        }
                    } else {
                        ContentStateView<Int, EmptyView>(state: .loading) { _ in EmptyView() }
                    }
                }
            }
            .navigationTitle("Add to plan")
        }
        .sensoryFeedback(.success, trigger: done)
        .task { slots = store.planSlots(for: recipe.id) }
    }

    private func row(_ slot: RecipePlanSlot) -> some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: "calendar", size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(slot.date.formatted(.dateTime.weekday(.wide))) \(slot.slot.title.lowercased())")
                    .textStyle(.headline).foregroundStyle(Palette.ink)
                if let current = slot.currentTitle {
                    Label(current, systemImage: "arrow.left.arrow.right")
                        .textStyle(.footnote).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "plus").foregroundStyle(Palette.panelAccent).accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
    }

    private func add(_ slot: RecipePlanSlot) {
        store.swap(day: slot.dayIndex, slot: slot.slot, to: slot.plateID, context: context, model: model)
        done = true
        dismiss()
    }
}

/// Recipes that can stand in for this one.
struct SimilarRecipesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe
    let onPick: @MainActor (String) -> Void

    var body: some View {
        let options = RecipeActions.similar(to: recipe, in: store.library(model), catalog: store.catalog)
        SheetStack {
            ScreenScroll {
                EmptyView()
            } content: {
                Panel(title: "Swap for") {
                    ContentStateView(state: options.isEmpty ? .empty : .loaded(options),
                                     emptyTitle: "No close match") { list in
                        VStack(spacing: 0) {
                            ForEach(list) { r in
                                Button { onPick(r.id) } label: { RecipeListRow(recipe: r) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("swapPick.\(r.id)")
                                if r.id != list.last?.id { NutritionDivider() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Swap")
        }
    }
}

/// Art, name and the two numbers that matter.
struct RecipeListRow: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        HStack(spacing: Space.s) {
            FoodArt(recipe: recipe, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.name).textStyle(.headline).foregroundStyle(tone.ink).lineLimit(1)
                HStack(spacing: Space.s) {
                    if let n {
                        Label(Format.number(n.perServing.kcal), systemImage: "flame.fill")
                        Label("\(Format.number(n.perServing.proteinG))g", systemImage: "bolt.fill")
                    }
                    Label("\(recipe.totalMinutes)m", systemImage: "clock")
                }
                .labelStyle(CompactLabelStyle())
                .textStyle(.caption)
                .foregroundStyle(tone.ink2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecipeCardText.label(recipe, n, isFavourite: false))
        .accessibilityAddTraits(.isButton)
    }
}

/// Servings picker as a small sheet.
struct ServingsSheet: View {
    @Binding var servings: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Servings").textStyle(.sectionTitle)
            HStack(spacing: Space.m) {
                Button { servings = max(1, servings - 1) } label: {
                    Image(systemName: "minus").frame(width: Size.minTouch, height: Size.minTouch)
                }
                .accessibilityLabel("Fewer servings")
                Text(Format.number(servings)).textStyle(.numeralHero)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(Format.number(servings)) servings")
                Button { servings = min(20, servings + 1) } label: {
                    Image(systemName: "plus").frame(width: Size.minTouch, height: Size.minTouch)
                }
                .accessibilityLabel("More servings")
                .accessibilityIdentifier("servings.more")
            }
            .font(.title2.weight(.semibold))
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .tint(Palette.panelAccent)
        }
        .animation(Motion.number, value: servings)
        .sensoryFeedback(.selection, trigger: servings)
        .padding(Space.gutter)
        .tone(.panel)
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.panel)
        .presentationBackground(Palette.surface)
    }
}
