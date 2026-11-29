import SwiftUI
import SwiftData
import FormCore

// Recipe cards for the library grid, and the actions every recipe offers
// (log, plan, swap, favourite, groceries, share) from a context menu or the recipe page.

/// Compact card in the two-column library grid: a pastel tile like the Overview cards, title
/// and one quiet meta line on top, the dish art large at the bottom edge.
struct RecipeGridCard: View {
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe
    var isFavourite = false

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        RecipeTile(title: recipe.name,
                   meta: RecipeTileStyle.meta(kcal: n?.perServing.kcal, proteinG: n?.perServing.proteinG, minutes: recipe.totalMinutes),
                   pastel: RecipeTileStyle.pastel(for: recipe.name),
                   badge: isFavourite ? "heart.fill" : nil) {
            FoodArt(recipe: recipe, size: 128, backdrop: false)
        }
        .accessibilityLabel(RecipeCardText.label(recipe, n, isFavourite: isFavourite))
    }
}

/// The shared recipe tile. `art` sits at the bottom, centred, and may run off the bottom edge.
struct RecipeTile<Art: View>: View {
    let title: String
    let meta: String
    let pastel: Pastel
    var badge: String? = nil
    var fillsArt = false
    @ViewBuilder let art: Art

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .top, spacing: Space.xxs) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let badge {
                    Image(systemName: badge)
                        .font(.footnote)
                        .foregroundStyle(Palette.ink)
                        .accessibilityHidden(true)
                }
            }
            Text(meta)
                .textStyle(.footnote)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(2, reservesSpace: true)
            Spacer(minLength: Space.xs)
            art
                .frame(maxWidth: .infinity, maxHeight: fillsArt ? 120 : nil, alignment: .bottom)
                .padding(.horizontal, fillsArt ? -Space.m : 0)
                .padding(.bottom, fillsArt ? -Space.m : -Space.l)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, minHeight: 252, maxHeight: 252, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(pastel.color))
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .tone(.panel)
        .environment(\.colorScheme, .light)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
    }
}

/// Text and colour for a recipe tile.
enum RecipeTileStyle {
    /// "628 kcal · 45 g protein · 40 min", shortened to fit a tile.
    static func meta(kcal: Double?, proteinG: Double?, minutes: Int) -> String {
        var parts: [String] = []
        if let kcal { parts.append("\(Format.number(kcal)) kcal") }
        if let proteinG { parts.append("\(Format.number(proteinG))g protein") }
        parts.append("\(minutes) min")
        return parts.joined(separator: " · ")
    }

    /// A stable pastel per recipe name, so a recipe keeps its colour between launches.
    static func pastel(for name: String) -> Pastel {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Pastel.allCases[sum % Pastel.allCases.count]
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

    func body(content: Content) -> some View {
        let favourite = store.isFavourite(recipe.id, saved: saved, isDemo: model.isDemo)
        content
            .contextMenu {
                Button("Log it", systemImage: "plus") {
                    Haptics.tap()
                    sheet = .log
                }
                if store.plan != nil {
                    Button("Add to plan", systemImage: "calendar.badge.plus") {
                        Haptics.tap()
                        sheet = .plan
                    }
                }
                Button("Swap", systemImage: "arrow.triangle.2.circlepath") {
                    Haptics.tap()
                    sheet = .swap
                }
                Button(favourite ? "Remove favourite" : "Favourite", systemImage: favourite ? "heart.slash" : "heart") {
                    Haptics.selection()
                    store.toggleFavourite(recipe, saved: saved, context: context, isDemo: model.isDemo)
                }
                Button("Add to groceries", systemImage: "cart.badge.plus") {
                    store.addToGroceries(recipe, servings: recipe.servings, pantryItems: pantryItems,
                                         context: context, isDemo: model.isDemo)
                    Haptics.success()
                }
                ShareLink(item: RecipeActions.shareText(recipe, servings: recipe.servings, catalog: store.catalog)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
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
    let which: RecipeActionSheet
    let recipe: Recipe
    let open: @MainActor (String) -> Void

    var body: some View {
        switch which {
        case .log:
            FoodLogSheet(item: .recipe(recipe.id)).formSheetStyle()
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

    var body: some View {
        SheetStack {
            ScreenScroll(funFact: .food) {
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
        Haptics.success()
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
            ScreenScroll(funFact: .food) {
                EmptyView()
            } content: {
                Panel(title: "Swap for") {
                    ContentStateView(state: options.isEmpty ? .empty : .loaded(options),
                                     emptyTitle: "No close match") { list in
                        VStack(spacing: 0) {
                            ForEach(list) { r in
                                Button {
                                    Haptics.tap()
                                    onPick(r.id)
                                } label: { RecipeListRow(recipe: r) }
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var servings: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Servings").textStyle(.sectionTitle)
            HStack(spacing: Space.m) {
                Button {
                    Haptics.selection()
                    servings = max(1, servings - 1)
                } label: {
                    Image(systemName: "minus").font(.title2.weight(.semibold))
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .disabled(servings <= 1)
                .accessibilityLabel("Fewer servings")
                Text(Format.number(servings)).textStyle(.numeralLarge)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(Format.number(servings)) servings")
                Button {
                    Haptics.selection()
                    servings = min(20, servings + 1)
                } label: {
                    Image(systemName: "plus").font(.title2.weight(.semibold))
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .disabled(servings >= 20)
                .accessibilityLabel("More servings")
                .accessibilityIdentifier("servings.more")
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .tint(Palette.panelAccent)
        }
        .animation(Motion.number, value: servings)
        .padding(Space.gutter)
        .tone(.panel)
        // Large text needs more room than the fixed height.
        .presentationDetents(typeSize.isAccessibilitySize ? [.medium, .large] : [.height(220)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.panel)
        .presentationBackground(Palette.surface)
    }
}
