import SwiftUI
import SwiftData
import FormCore

/// This week's shopping list from the plan, rounded to packages, minus the pantry.
struct GroceryListView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \GroceryItem.sortIndex) private var allItems: [GroceryItem]
    @Query private var pantryItems: [PantryItem]
    @State private var editing: GroceryItem?
    @State private var confirmPantry = false
    @State private var report: GroceryReport?

    private var pantry: [PantryItem] { pantryItems.filter { $0.isDemo == model.isDemo } }
    private var week: Date { store.plan?.request.startDate ?? NutritionStore.weekStart() }
    private var items: [GroceryItem] { allItems.filter { $0.weekStart == week && $0.isDemo == model.isDemo } }
    private var checkout: Double { items.map(\.checkoutUSD).reduce(0, +) }
    private var checkedToStore: [GroceryItem] { items.filter { $0.isChecked && !$0.addedToPantry } }

    var body: some View {
        ScreenScroll(funFact: .food) {
            summary
        } content: {
            listPanel
            if let report, !report.swaps.isEmpty { swapsPanel(report) }
            if let report { pantryPanel(report) }
        }
        .navigationTitle("Groceries")
        .canvasNavigationBar()
        .bottomBar {
            if !checkedToStore.isEmpty {
                PrimaryButton(title: "Add \(checkedToStore.count) to pantry") { confirmPantry = true }
                    .accessibilityIdentifier("groceries.addToPantry")
            }
        }
        .tone(.canvas)
        .confirmationDialog("Add the checked items to your pantry?", isPresented: $confirmPantry, titleVisibility: .visible) {
            Button("Add to pantry") {
                store.addCheckedToPantry(items, pantryItems: pantry, context: context, isDemo: model.isDemo)
                Haptics.success()
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        }
        .sheet(item: $editing) { item in
            PriceEditSheet(item: item)
                .environment(store)
                .formSheet()
        }
        .task(id: refreshKey) { refresh() }
    }

    private var refreshKey: String {
        let planKey = store.plan.map { "\($0.days.map { $0.totals.kcal }.reduce(0, +))-\($0.request.foodSwaps.count)" } ?? "none"
        let pantryKey = pantry.map { "\($0.foodID)\(Int($0.grams))" }.sorted().joined()
        return planKey + pantryKey + (model.isDemo ? "d" : "r")
    }

    private func refresh() {
        guard let fresh = store.groceryReport(pantryItems: pantry, context: context, model: model) else {
            report = nil
            return
        }
        report = fresh
        store.syncGroceries(fresh, existing: allItems, context: context, isDemo: model.isDemo)
    }

    // MARK: Summary

    @ViewBuilder
    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            DemoBanner()
            switch store.planState {
            case .ready:
                // One number first: the checkout, against the budget when there is one.
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Numeral(value: NutritionText.usd(checkout), unit: store.budget(model).map { "of \(NutritionText.usd($0))" },
                            style: .numeralLarge)
                        .contentTransition(.numericText())
                    ProvenanceTag(provenance: .estimated)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("groceries.budget")
                if let report, report.isOverBudget, let line = report.messages.first {
                    Notice(text: line, isAttention: true)
                }
            case .blocked(let message):
                Notice(text: message)
            case .idle, .loading, .failed:
                EmptyView()
            }
        }
    }

    // MARK: Swaps

    private func swapsPanel(_ report: GroceryReport) -> some View {
        Panel(title: "Cheaper swaps", subtitle: "Each keeps your protein") {
            ForEach(report.swaps.prefix(4)) { swap in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(swap.message).textStyle(.subheadline)
                    Button("Use this swap") {
                        Haptics.tap()
                        Task {
                            await store.accept(swap, context: context, model: model)
                            Haptics.success()
                        }
                    }
                    .textStyle(.headline)
                    .frame(minHeight: Size.minTouch)
                    .accessibilityIdentifier("groceries.swap.\(swap.fromFoodID)")
                }
                if swap.id != report.swaps.prefix(4).last?.id { NutritionDivider() }
            }
        }
    }

    // MARK: List

    private var listPanel: some View {
        Panel(title: "To buy", subtitle: items.isEmpty ? nil : "\(items.filter(\.isChecked).count) of \(items.count) in the cart. Prices are estimates, tap one to edit.") {
            switch store.planState {
            case .idle, .loading:
                ContentStateView<Int, EmptyView>(state: .loading) { _ in EmptyView() }
            case .failed:
                ContentStateView<Int, EmptyView>(state: .failed, retry: { refresh() }) { _ in EmptyView() }
            case .blocked, .ready:
                ContentStateView(state: items.isEmpty ? .empty : .loaded(items),
                                 emptyTitle: store.plan == nil ? "No plan yet" : "Nothing to buy",
                                 emptyMessage: store.plan == nil ? "Your weekly plan builds this list." : "Your pantry covers the week.") { list in
                    VStack(spacing: 0) {
                        ForEach(list) { item in
                            GroceryRow(item: item) { editing = item }
                            if item.id != list.last?.id { NutritionDivider() }
                        }
                    }
                }
            }
        }
    }

    private func pantryPanel(_ report: GroceryReport) -> some View {
        let covered = report.lines.filter { $0.packages == 0 && $0.fromPantryG > 0 }
        return Panel(title: "Already at home", subtitle: covered.isEmpty ? nil : "Covered by your pantry") {
            ContentStateView(state: covered.isEmpty ? .empty : .loaded(covered),
                             emptyTitle: "Nothing covered yet",
                             emptyMessage: "Food in your pantry comes off this list.") { lines in
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        NutritionValueRow(label: line.name, value: "\(Format.number(line.neededG)) g")
                        if line.id != lines.last?.id { NutritionDivider() }
                    }
                }
            }
        }
    }
}

struct GroceryRow: View {
    @Environment(\.surfaceTone) private var tone
    @Bindable var item: GroceryItem
    let onEditPrice: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Button {
                Haptics.selection()
                withAnimation(Motion.tap) { item.isChecked.toggle() }
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isChecked ? tone.accent : tone.ink3)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(item.name).textStyle(.headline).foregroundStyle(tone.ink)
                            .strikethrough(item.isChecked, color: tone.ink3)
                        HStack(spacing: Space.xs) {
                            Text("\(item.packages) × \(item.packageLabel)")
                            if let recipe = item.addedFromRecipe {
                                Label(recipe, systemImage: "fork.knife").labelStyle(CompactLabelStyle()).lineLimit(1)
                            }
                        }
                        .textStyle(.footnote).foregroundStyle(tone.ink2)
                    }
                    Spacer(minLength: Space.xs)
                }
                .frame(minHeight: Size.choiceRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.name)
            .accessibilityValue(item.isChecked ? "In the cart" : "Not in the cart")
            .accessibilityAddTraits(item.isChecked ? .isSelected : [])

            Button {
                Haptics.tap()
                onEditPrice()
            } label: {
                VStack(alignment: .trailing, spacing: Space.xxs) {
                    Text(NutritionText.usd(item.checkoutUSD))
                        .textStyle(.headline)
                        .monospacedDigit()
                        .foregroundStyle(tone.ink)
                    Text(item.isEstimate ? "Estimate" : "Yours").textStyle(.caption).foregroundStyle(tone.ink2)
                }
                .frame(minWidth: Size.minTouch, minHeight: Size.minTouch, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit price for \(item.name), \(NutritionText.usd(item.checkoutUSD))")
        }
    }
}

/// Type the shelf price; it is kept for future weeks too.
struct PriceEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var item: GroceryItem
    @State private var price: Double
    @State private var packageG: Double

    /// Start values are set here, not on appear, so the stepper haptic only plays for the person's taps.
    init(item: GroceryItem) {
        _item = Bindable(item)
        _price = State(initialValue: item.priceUSD)
        _packageG = State(initialValue: item.packageG)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    FieldLabel(text: "Price for one \(item.packageLabel)")
                    TextField("Price", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad)
                        .textStyle(.numeralLarge)
                        .accessibilityIdentifier("price.field")
                }
                NutritionAmountField(title: "Package size", value: $packageG, step: 50, range: 10...20_000)
                Label("Kept for future weeks. No live store prices.", systemImage: "info.circle")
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
                        save()
                    }
                        .disabled(price < 0 || packageG <= 0)
                        .accessibilityIdentifier("price.save")
                }
            }
        }
    }

    private func save() {
        item.priceUSD = max(0, price)
        if packageG > 0, packageG != item.packageG {
            item.packageG = packageG
            item.packages = max(1, Int(((item.neededG - item.fromPantryG) / packageG).rounded(.up)))
        }
        item.isEstimate = false
        store.savePrice(foodID: item.foodID, priceUSD: item.priceUSD, packageG: item.packageG, label: item.packageLabel,
                        context: context, isDemo: model.isDemo)
        dismiss()
    }
}
