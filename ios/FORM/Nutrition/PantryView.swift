import SwiftUI
import SwiftData
import FormCore

/// What's at home, in grams. The grocery list subtracts it.
struct PantryView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \PantryItem.name) private var allItems: [PantryItem]
    @State private var showAdd = false
    @State private var editing: PantryItem?

    private var items: [PantryItem] { allItems.filter { $0.isDemo == model.isDemo } }

    private struct PantryGroup: Identifiable {
        let category: FoodCategory
        let items: [PantryItem]
        var id: String { category.rawValue }
    }

    private var grouped: [PantryGroup] {
        let byCategory = Dictionary(grouping: items) { store.catalog.food($0.foodID)?.category ?? .spice }
        return FoodCategory.allCases.compactMap { c in byCategory[c].map { PantryGroup(category: c, items: $0) } }
    }

    var body: some View {
        ScreenScroll(funFact: .food) {
            VStack(alignment: .leading, spacing: Space.s) {
                DemoBanner()
                Numeral(value: "\(items.count)", unit: items.count == 1 ? "item at home" : "items at home", style: .numeralLarge)
            }
        } content: {
            if items.isEmpty {
                Panel(title: "Pantry") {
                    ContentStateView<Int, EmptyView>(state: .empty, emptyTitle: "Your pantry is empty",
                                                     emptyMessage: "Tap + to add rice, dal, oil and spices.") { _ in EmptyView() }
                }
            } else {
                ForEach(grouped) { group in
                    let list = group.items
                    Panel(title: group.category.title) {
                        VStack(spacing: 0) {
                            ForEach(list) { item in
                                PantryRow(item: item, onEdit: { editing = item }, onDelete: {
                                    Haptics.warning()
                                    context.delete(item)
                                    try? context.save()
                                })
                                if item.id != list.last?.id { NutritionDivider() }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Pantry")
        .canvasNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    showAdd = true
                } label: { Image(systemName: "plus") }
                    .canvasBarButton()
                    .accessibilityLabel("Add to pantry")
                    .accessibilityIdentifier("pantry.add")
            }
        }
        .sheet(isPresented: $showAdd) {
            PantryAddSheet(existing: items).environment(store).canvasSheet([.large])
        }
        .sheet(item: $editing) { item in
            PantryEditSheet(item: item)
                .formSheet()
        }
    }
}

struct PantryRow: View {
    @Environment(\.surfaceTone) private var tone
    let item: PantryItem
    let onEdit: @MainActor () -> Void
    let onDelete: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Button {
                Haptics.tap()
                onEdit()
            } label: {
                HStack {
                    Text(item.name).textStyle(.body).foregroundStyle(tone.ink)
                    Spacer(minLength: Space.s)
                    Text(item.grams >= 1000 ? "\(Format.number(item.grams / 1000, decimals: 1)) kg" : "\(Format.number(item.grams)) g")
                        .textStyle(.headline)
                        .monospacedDigit()
                        .foregroundStyle(item.grams > 0 ? tone.ink : tone.attention)
                }
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit the amount")
            Menu {
                Button("Remove", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .foregroundStyle(tone.ink2)
            }
            .accessibilityLabel("Options for \(item.name)")
        }
    }
}

struct PantryEditSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var item: PantryItem
    @State private var grams: Double

    /// The start value is set here, not on appear, so the stepper haptic only plays for the person's taps.
    init(item: PantryItem) {
        _item = Bindable(item)
        _grams = State(initialValue: item.grams)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.l) {
                NutritionAmountField(title: "Amount at home", value: $grams, step: 50, range: 0...50_000)
                    .accessibilityIdentifier("pantry.grams")
                Label("A rough number is fine.", systemImage: "scalemass")
                    .textStyle(.footnote).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(Space.gutter)
            .tone(.panel)
            .background(Palette.surface)
            .keyboardDoneButton()
            .dismissesKeyboardOnTap()
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Haptics.press()
                        item.grams = grams
                        item.updatedAt = .now
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct PantryAddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let existing: [PantryItem]
    @State private var query = ""
    @State private var picked: Food?
    @State private var grams: Double = 500

    private var foods: [Food] {
        let have = Set(existing.map(\.foodID))
        return store.catalog.search(query).filter { !have.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScreenScroll(funFact: .food) {
                NutritionSearchField(prompt: "Rice, dal, oil", text: $query, accessibilityID: "pantryAdd.search")
                if let picked {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(picked.name).textStyle(.title)
                        NutritionAmountField(title: "Amount", value: $grams, step: 50, range: 1...50_000)
                            .accessibilityIdentifier("pantryAdd.grams")
                        if let price = store.prices(context: context, isDemo: model.isDemo).price(picked.id) {
                            Button("Use one \(price.packageLabel), \(Format.number(price.packageGrams)) g") {
                                Haptics.tap()
                                grams = price.packageGrams
                            }
                                .buttonStyle(.plain)
                                .foregroundStyle(Palette.onCanvas)
                                .textStyle(.headline)
                                .frame(minHeight: Size.minTouch)
                        }
                    }
                } else {
                    Label("Pick a food", systemImage: "hand.tap").textStyle(.body).foregroundStyle(Palette.onCanvasSecondary)
                }
            } content: {
                Panel(title: "Foods") {
                    ContentStateView(state: foods.isEmpty ? .empty : .loaded(foods),
                                     emptyTitle: "No food matches",
                                     emptyMessage: "Everything that matches is already in your pantry.") { list in
                        VStack(spacing: 0) {
                            ForEach(list) { food in
                                ChoiceRow(title: food.name, detail: food.category.title, isSelected: picked?.id == food.id) {
                                    picked = food
                                    grams = store.prices(context: context, isDemo: model.isDemo).price(food.id)?.packageGrams ?? 500
                                }
                                .padding(.vertical, Space.xxs)
                            }
                        }
                    }
                }
            }
            .keyboardDoneButton()
            .dismissesKeyboardOnTap()
            .navigationTitle("Add to pantry")
            .navigationBarTitleDisplayMode(.inline)
            .canvasNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                    .canvasBarButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let picked else { return }
                        Haptics.press()
                        context.insert(PantryItem(foodID: picked.id, name: picked.name, grams: grams, isDemo: model.isDemo))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(picked == nil)
                    .canvasBarButton()
                    .accessibilityIdentifier("pantryAdd.save")
                }
            }
        }
    }
}
