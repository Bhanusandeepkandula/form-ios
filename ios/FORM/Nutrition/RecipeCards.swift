import SwiftUI
import SwiftData
import FormCore

// Recipe cards for the library grid, and the actions every recipe offers
// (log, plan, swap, favourite, groceries, share) from a context menu or the recipe page.

/// Compact card in the two-column library grid: a white floating card with the dish art on its
/// pastel at the top, a glass chip for time and kcal, then the name and the protein line.
struct RecipeGridCard: View {
    @Environment(NutritionStore.self) private var store
    let recipe: Recipe
    var isFavourite = false

    var body: some View {
        let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
        RecipeTile(title: recipe.name,
                   minutes: recipe.totalMinutes,
                   kcal: n?.perServing.kcal,
                   detail: RecipeTileStyle.protein(n?.perServing.proteinG),
                   pastel: RecipeTileStyle.pastel(for: recipe.name),
                   badge: isFavourite ? .favourite : nil) {
            FoodArt(recipe: recipe, size: 112, backdrop: false)
        }
        .accessibilityLabel(RecipeCardText.label(recipe, n, isFavourite: isFavourite))
    }
}

/// The shared recipe tile: a white card with continuous corners. The art sits on the recipe's
/// pastel in the top well (a photo fills it), with a glass chip for time and kcal and an optional
/// glass badge. Below: the name (two lines reserved, so grid rows line up) and one secondary line.
/// Fixed sizes only at default text sizes; the text wraps and the card grows with Dynamic Type.
/// Wrap it in a `Button` with `RecipeTileButtonStyle` for the press scale.
struct RecipeTile<Art: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let minutes: Int
    let kcal: Double?
    var detail: String? = nil
    let pastel: Pastel
    var badge: RecipeTileBadge? = nil
    var fillsArt = false
    @ViewBuilder let art: Art

    /// The image well sits 8 pt inside the card, so its corners are concentric with the card's.
    private let wellInset = Space.xs
    private let artHeight: CGFloat = 132

    var body: some View {
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Space.s) {
            ZStack {
                pastel.color
                art
                    .frame(maxWidth: .infinity, maxHeight: fillsArt ? .infinity : nil)
            }
            .frame(height: artHeight)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card - wellInset, style: .continuous))
            .overlay(alignment: .bottomLeading) { chip.padding(Space.xs) }
            .overlay(alignment: .topTrailing) {
                if let badge { badgeView(badge).padding(Space.xs) }
            }

            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(large ? 4 : 2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let detail {
                    Text(detail)
                        .textStyle(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(large ? 3 : 1, reservesSpace: true)
                }
            }
            .padding(.horizontal, Space.xs)
            .padding(.bottom, Space.xs)
        }
        .padding(wellInset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // The shadow on the card shape only, not the whole tile: SwiftUI then shadows one rounded
        // rectangle instead of rendering every image and label offscreen to find their outline.
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface)
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4))
        .tone(.panel)
        .environment(\.colorScheme, .light)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
    }

    /// "40 min · 628 kcal" on light glass over the art.
    private var chip: some View {
        HStack(spacing: Space.xxs) {
            Image(systemName: "clock").font(.caption).accessibilityHidden(true)
            Text(RecipeTileStyle.chip(minutes: minutes, kcal: kcal))
                .textStyle(.caption)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, Space.xs)
        .padding(.vertical, Space.xxs)
        .glassBackground(Capsule())
    }

    private func badgeView(_ badge: RecipeTileBadge) -> some View {
        Image(systemName: badge.symbol)
            .font(.footnote)
            .foregroundStyle(badge == .warning ? Palette.attention : Palette.ink)
            .frame(width: 32, height: 32)
            .glassBackground(Circle())
            .accessibilityHidden(true)
    }
}

/// The small glass badge on a recipe tile's art.
enum RecipeTileBadge: Equatable {
    case favourite, own, warning

    var symbol: String {
        switch self {
        case .favourite: "heart.fill"
        case .own: "sparkles"
        case .warning: "exclamationmark.triangle.fill"
        }
    }
}

/// A subtle spring press-down for recipe tiles; no scale with Reduce Motion. The caller's action
/// plays `Haptics.tap()`.
struct RecipeTileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(Motion.tap, value: configuration.isPressed)
    }
}

/// Text and colour for a recipe tile.
enum RecipeTileStyle {
    /// "40 min · 628 kcal" for the glass chip.
    static func chip(minutes: Int, kcal: Double?) -> String {
        var parts = ["\(minutes) min"]
        if let kcal { parts.append("\(Format.number(kcal)) kcal") }
        return parts.joined(separator: " · ")
    }

    /// "45g protein", the tile's secondary line.
    static func protein(_ grams: Double?) -> String? {
        grams.map { "\(Format.number($0))g protein" }
    }

    /// A stable pastel per recipe name, so a recipe keeps its colour between launches.
    static func pastel(for name: String) -> Pastel {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Pastel.allCases[sum % Pastel.allCases.count]
    }
}

// MARK: - Recipe page

/// The page a recipe tile opens, shared by built-in and own recipes: the tile's pastel as a header
/// holding the art, a white sheet rising over it, and a round glass close button. The caller adds
/// the "Log it" bottom bar, which the scroll content clears.
struct RecipePageFrame<Hero: View, Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let pastel: Pastel
    let closeID: String
    let onClose: @MainActor () -> Void
    @ViewBuilder let hero: Hero
    @ViewBuilder let content: Content
    /// Light glass with ink while the close button sits on the pastel, the page's own scheme below it.
    @State private var closeOnPastel = true

    private let heroHeight: CGFloat = 320

    var body: some View {
        let pastelEnd = heroHeight - Radius.sheet - Size.glassControl - Space.m
        ScrollView {
            VStack(spacing: 0) {
                ZStack {
                    pastel.color
                    hero
                }
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .clipped()
                .visualEffect { content, proxy in
                    // Stretches when pulled down.
                    let pull = max(0, proxy.frame(in: .scrollView).minY)
                    return content.scaleEffect(1 + pull / 500, anchor: .bottom)
                }
                .tone(.panel)
                .environment(\.colorScheme, .light)
                VStack(alignment: .leading, spacing: Space.xl) { content }
                    .padding(.horizontal, Space.gutter)
                    .padding(.top, Space.l)
                    .padding(.bottom, Space.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .readableWidth()
                    .background(UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet,
                                                       style: .continuous).fill(Palette.surface))
                    .padding(.top, -Radius.sheet)
            }
        }
        .scrollIndicators(.hidden)
        // Pastel above the header when pulled down, white below the last row.
        .background {
            VStack(spacing: 0) {
                pastel.color
                Palette.surface
            }
            .ignoresSafeArea()
        }
        .solidBottomScrollEdge()
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top < pastelEnd
        } action: { _, onPastel in
            closeOnPastel = onPastel
        }
        .overlay(alignment: .topTrailing) {
            GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close", action: onClose)
                .tone(.panel)
                .environment(\.colorScheme, closeOnPastel ? .light : scheme)
                .padding(Space.m)
                .accessibilityIdentifier(closeID)
        }
        .tone(.panel)
    }
}

private extension View {
    /// iOS 26: a solid scroll edge under the bottom bar, so rows never show through "Log it".
    @ViewBuilder
    func solidBottomScrollEdge() -> some View {
        if #available(iOS 26.0, *) { scrollEdgeEffectStyle(.hard, for: .bottom) } else { self }
    }
}

/// A round neutral glass button over a small label, for the recipe page's action row. Each caller
/// plays its own haptic (tap, selection for Save, success for Shop), so a tap never plays two.
struct ActionTile: View {
    let symbol: String
    let title: String
    var isOn = false
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            ActionTileLabel(symbol: symbol, title: title, isOn: isOn)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

struct ActionTileLabel: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let title: String
    var isOn = false

    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tone.ink)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isOn)
                .frame(width: Size.glassControl, height: Size.glassControl)
                .glassBackground(Circle())
                .accessibilityHidden(true)
            Text(title)
                .textStyle(.caption)
                .foregroundStyle(tone.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minWidth: Size.minTouch, minHeight: Size.minTouch)
        .contentShape(Rectangle())
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xxs) {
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
            VStack(alignment: .leading, spacing: Space.xxs) {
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
            VStack(alignment: .leading, spacing: Space.xxs) {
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
/// Inline servings counter: a capsule with minus, the count and plus, 1 to 20. Each change
/// plays the stepper haptic and the ingredient amounts update in place.
struct ServingsCounter: View {
    @Binding var servings: Double

    var body: some View {
        HStack(spacing: 0) {
            Button {
                servings = max(1, servings - 1)
            } label: {
                Image(systemName: "minus").font(.body.weight(.semibold))
                    .frame(width: Size.minTouch, height: Size.minTouch)
            }
            .disabled(servings <= 1)
            .accessibilityLabel("Fewer servings")
            Text(Format.number(servings))
                .textStyle(.headline)
                .monospacedDigit()
                .contentTransition(.numericText())
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            Button {
                servings = min(20, servings + 1)
            } label: {
                Image(systemName: "plus").font(.body.weight(.semibold))
                    .frame(width: Size.minTouch, height: Size.minTouch)
            }
            .disabled(servings >= 20)
            .accessibilityLabel("More servings")
            .accessibilityIdentifier("servings.more")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink)
        .background(Capsule().fill(Palette.elevated))
        .animation(Motion.number, value: servings)
        .stepperFeedback(servings)
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(Format.number(servings)) servings")
    }
}
