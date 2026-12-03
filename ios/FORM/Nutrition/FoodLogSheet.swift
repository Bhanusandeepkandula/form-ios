import SwiftUI
import SwiftData
import FormCore

/// What the portion step is sizing.
enum LoggableItem: Hashable, Identifiable {
    case food(String)
    case recipe(String)
    case saved(UUID)

    var id: String {
        switch self {
        case .food(let id): "food-\(id)"
        case .recipe(let id): "recipe-\(id)"
        case .saved(let id): "saved-\(id.uuidString)"
        }
    }
}

/// Steps inside the log sheet. Everything is pushed on one NavigationStack, never a sheet on a sheet.
enum LogRoute: Hashable {
    case item(LoggableItem)
    /// A planned `MealLog`, eaten in another amount.
    case planned(UUID)
    case quickAdd
    /// A photographed nutrition label, read on this iPhone, to log by the amount eaten.
    case label(NutritionLabelReading)
    /// Describe the meal in words: AI estimate next to the food database.
    case describe
}

/// "Log meal" in three steps: what did you eat (type, scan, recent, favourite or the plan), how
/// much (big portion choices), look right (review), then a success screen with Undo.
/// Present with `.formSheetStyle()`. Uses the presenter's `NutritionStore` when there is one.
struct FoodLogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var injectedStore: NutritionStore?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SavedMeal.lastUsedAt, order: .reverse) private var saved: [SavedMeal]
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    @State private var ownStore = NutritionStore()
    @State private var query = ""
    @State private var path: [LogRoute]
    @State private var slot: MealSlot
    @State private var library: [Recipe] = []
    @State private var perServing: [String: Nutrients] = [:]
    @State private var didSetUp = false
    @State private var receipt: LogReceipt?
    @State private var scanning = false
    @State private var scanningLabel = false
    /// A barcode FORM didn't know, waiting for its label to be scanned and remembered.
    @State private var unknownBarcode: String?
    @State private var scanningBarcode = false
    /// A barcode that isn't in the food database.
    @State private var barcodeNote: String?
    @FocusState private var searchFocused: Bool

    let initialSlot: MealSlot?
    /// The planned meal that opened the sheet (Today's next meal or a planned row).
    let plannedMealID: UUID?

    /// `item` opens straight on its portion step (a recipe's "Log it").
    init(initialSlot: MealSlot? = nil, plannedMealID: UUID? = nil, item: LoggableItem? = nil) {
        self.initialSlot = initialSlot
        self.plannedMealID = plannedMealID
        _slot = State(initialValue: initialSlot ?? MealLogging.defaultSlot(for: .now))
        _path = State(initialValue: item.map { [.item($0)] } ?? [])
    }

    private var store: NutritionStore { injectedStore ?? ownStore }

    /// "2 roti" searches for roti and starts the portion at 2.
    private var parsed: (quantity: Double?, text: String) {
        let text = query.trimmingCharacters(in: .whitespaces)
        let parts = text.split(separator: " ", maxSplits: 1)
        if parts.count == 2, let q = Double(parts[0].replacingOccurrences(of: ",", with: ".")), q > 0, q <= 20 {
            return (q, String(parts[1]))
        }
        return (nil, text)
    }

    private var trimmed: String { parsed.text }
    private var mine: [SavedMeal] { saved.filter { $0.isDemo == model.isDemo } }

    private var todays: [MealLog] {
        allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }
    }

    /// The slot's still-planned meal, preferring the one that opened the sheet.
    private var planned: MealLog? {
        if let id = plannedMealID, let meal = todays.first(where: { $0.id == id }),
           meal.status == .planned, meal.slot == slot.order || MealLogging.slot(order: meal.slot) == nil { return meal }
        return todays.first { $0.slot == slot.order && $0.status == .planned }
    }

    private func matches(_ name: String) -> Bool { name.localizedStandardContains(trimmed) || FoodSearch.matches(trimmed, name) }

    private var favourites: [SavedMeal] { mine.filter(\.isFavourite).prefix(6).map { $0 } }
    private var recents: [SavedMeal] { mine.filter { !$0.isFavourite }.prefix(6).map { $0 } }

    /// Your own foods first in search, the closest name first.
    private var savedMatches: [SavedMeal] {
        // Equal scores keep the most recently used first.
        Array(mine.filter { matches($0.name) }.enumerated()
            .sorted { a, b in
                let sa = FoodSearch.score(trimmed, a.element.name), sb = FoodSearch.score(trimmed, b.element.name)
                return sa != sb ? sa > sb : a.offset < b.offset
            }
            .map(\.element).prefix(5))
    }

    private var recipeMatches: [Recipe] {
        Array(library.filter { matches($0.name) || $0.summary.localizedStandardContains(trimmed) }.prefix(12))
    }

    /// FORM's catalog first, then the offline food database (USDA FoodData Central and Open Food
    /// Facts India), without repeats.
    private var foodMatches: [Food] {
        let diet = store.diet(model), allergies = store.allergies(model)
        let own = store.catalog.search(trimmed, diet: diet, allergies: allergies).filter { !$0.isSeasoning }
        let names = Set(own.map { $0.plainName.lowercased() })
        let more = (FoodDatabase.shared?.search(trimmed, limit: 25) ?? [])
            .compactMap { FoodDatabase.shared?.food($0) }
            .filter { $0.allows(diet: diet, allergies: allergies) && !names.contains($0.plainName.lowercased()) }
        return Array((own + more).prefix(25))
    }

    /// Recipe ideas for the slot when nothing has been logged yet.
    private var ideas: [Recipe] { Array(library.filter { $0.slots.contains(slot) }.prefix(5)) }

    var body: some View {
        Group {
            if let logged = receipt {
                FoodLoggedView(receipt: logged, todayKcal: DayLedger(entries: todays.map(\.entry)).eatenKcal,
                               target: model.plan?.calories, onUndo: { undo(logged) }, onDone: { dismiss() },
                               onAnother: {
                                   // Same meal, a fresh search, so a whole plate logs in a row.
                                   receipt = nil
                                   path = []
                                   query = ""
                               })
                    .transition(.opacity)
            } else if scanning {
                ScanFlowView(host: ScanHost(save: { meal in
                    finish(MealLogWriter.logScan(meal, slot: slot, context: context, isDemo: model.isDemo))
                    scanning = false
                }, dismissesOnSave: false), onClose: { scanning = false })
                .transition(.opacity)
            } else {
                NavigationStack(path: $path) {
                    findStep
                        .navigationDestination(for: LogRoute.self) { route in destination(route) }
                }
            }
        }
        .environment(store)
        .fullScreenCover(isPresented: $scanningBarcode) {
            BarcodeScannerView(onCode: found, onCancel: { scanningBarcode = false })
        }
        .fullScreenCover(isPresented: $scanningLabel) {
            CameraPicker(onCapture: { data in
                scanningLabel = false
                Task {
                    let text = await LabelTextReader.read(jpeg: data)
                    let reading = NutritionLabelParser.parse(text)
                    if let code = unknownBarcode, reading.basis != nil, !reading.values.isEmpty {
                        BarcodeLabelMemory.save(text, for: code)
                    }
                    unknownBarcode = nil
                    path.append(.label(reading))
                }
            }, onCancel: { scanningLabel = false })
            .ignoresSafeArea()
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: receipt)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: scanning)
        .task { setUp() }
    }

    @ViewBuilder
    private func destination(_ route: LogRoute) -> some View {
        switch route {
        case .item(let item):
            PortionEditorView(item: item, slot: $slot, initialQuantity: parsed.quantity, onLogged: finish)
        case .planned(let id):
            PlannedPortionView(mealID: id, onLogged: finish)
        case .quickAdd:
            FoodQuickAddView(slot: $slot, initialName: trimmed, onLogged: finish)
        case .label(let reading):
            FoodQuickAddView(slot: $slot, initialName: "", label: reading, onLogged: finish)
        case .describe:
            MealDescribeView(slot: $slot, initialText: query.trimmingCharacters(in: .whitespacesAndNewlines), onLogged: finish)
        }
    }

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        if let id = plannedMealID, let meal = todays.first(where: { $0.id == id }),
           let s = MealLogging.slot(order: meal.slot) {
            slot = s
        }
        library = store.library(model).sorted { $0.name < $1.name }
        var map: [String: Nutrients] = [:]
        for recipe in library {
            if let n = RecipeEngine.nutrition(recipe, catalog: store.catalog) { map[recipe.id] = n.perServing }
        }
        perServing = map
    }

    /// The meal is logged: success, then the done screen.
    private func finish(_ r: LogReceipt) {
        Haptics.success()
        searchFocused = false
        receipt = r
    }

    private func undo(_ r: LogReceipt) {
        MealLogWriter.undo(r, context: context)
        receipt = nil
        path = []
    }

    // MARK: Step 1

    private var findStep: some View {
        FoodStepScroll {
            FoodStepHeader(step: 0, title: "What did you eat?")
            MealSlotPicker(selection: $slot, compact: true)
            searchField
            if trimmed.isEmpty { home } else { results }
        }
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: trimmed.isEmpty)
        .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: slot)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("logMeal.cancel")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)
            TextField("Type it, like 2 roti or dal", text: $query)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { searchFocused = false }
                .accessibilityLabel("Search foods and recipes")
                .accessibilityIdentifier("foodLog.search")
            if !query.isEmpty {
                Button {
                    Haptics.tap()
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                VoiceInputButton(text: $query)
                    .accessibilityIdentifier("foodLog.mic")
            }
        }
        .padding(.leading, Space.m)
        .frame(minHeight: 56)
        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
    }

    private var entryTiles: some View {
        VStack(spacing: Space.s) {
            FoodEntryTile(art: "meal-logged", symbol: "text.bubble", title: "Describe it",
                          detail: "AI estimate, checked against the food database") {
                searchFocused = false
                path.append(.describe)
            }
            .accessibilityIdentifier("foodLog.describe")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) { tiles }
                VStack(spacing: Space.s) { tiles }
            }
        }
    }

    @ViewBuilder
    private var tiles: some View {
        FoodEntryTile(art: "scan-plate", symbol: "camera.viewfinder", title: "Scan a photo",
                      detail: "FORM estimates, you check") { scanning = true }
            .accessibilityIdentifier("foodLog.scan")
        FoodEntryTile(art: "scan-plate", symbol: "barcode.viewfinder", title: "Scan a barcode",
                      detail: "Packaged food") { barcodeNote = nil; unknownBarcode = nil; scanningBarcode = true }
            .accessibilityIdentifier("foodLog.barcode")
        if CameraPicker.isAvailable {
            FoodEntryTile(art: "scan-plate", symbol: "doc.text.viewfinder", title: "Scan a label",
                          detail: "Read on this iPhone") { searchFocused = false; unknownBarcode = nil; scanningLabel = true }
                .accessibilityIdentifier("foodLog.label")
        }
        FoodEntryTile(art: "search-bowl", symbol: "square.and.pencil", title: "Add by hand",
                      detail: "Your own numbers") { path.append(.quickAdd) }
            .accessibilityIdentifier("foodLog.quickAdd")
    }

    /// A barcode read: its food's portion step, or a note when the database doesn't have it.
    private func found(_ code: String) {
        scanningBarcode = false
        guard Barcode.isValid(code) else {
            barcodeNote = "That barcode didn't read cleanly. Scan it again with the lines straight and in good light."
            return
        }
        if let item = FoodDatabase.shared?.item(barcode: code) {
            path.append(.item(.food(item.foodID)))
        } else if let text = BarcodeLabelMemory.text(for: code) {
            // A label scanned for this barcode before (fud-ai's label memory).
            path.append(.label(NutritionLabelParser.parse(text)))
        } else {
            unknownBarcode = code
            barcodeNote = "That barcode isn't in FORM's food database yet. Scan its nutrition label and FORM will remember it for this barcode."
        }
    }

    @ViewBuilder
    private var home: some View {
        if let planned { plannedCard(planned) }
        entryTiles
        if let note = barcodeNote {
            Notice(text: note, isAttention: true).accessibilityIdentifier("foodLog.barcodeMiss")
            if unknownBarcode != nil, CameraPicker.isAvailable {
                SecondaryButton(title: "Scan its label instead", systemImage: "doc.text.viewfinder") {
                    barcodeNote = nil
                    scanningLabel = true
                }
                .accessibilityIdentifier("foodLog.barcodeLabel")
            }
        }
        if !favourites.isEmpty { savedPanel("Favourites", favourites) }
        if !recents.isEmpty { savedPanel("Recent", recents) }
        if mine.isEmpty, !ideas.isEmpty {
            GroupedPanel("Ideas for \(slot.title.lowercased())") {
                ForEach(ideas) { recipeRow($0) }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let yours = savedMatches, recipes = recipeMatches, foods = foodMatches
        if yours.isEmpty && recipes.isEmpty && foods.isEmpty {
            VStack(spacing: Space.s) {
                LoggingArt(name: "search-bowl", symbol: "magnifyingglass", size: 120)
                Text("No match for \(trimmed)").textStyle(.headline).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                Text("Try the Telugu or Hindi name, scan it, or add it by hand.")
                    .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("foodLog.noMatch")
            entryTiles
        } else {
            if !yours.isEmpty { savedPanel("Yours", yours) }
            if !recipes.isEmpty {
                GroupedPanel("Recipes") { ForEach(recipes) { recipeRow($0) } }
            }
            if !foods.isEmpty {
                GroupedPanel("Foods") { ForEach(foods) { foodRow($0) } }
            }
        }
    }

    // MARK: Rows

    private func savedPanel(_ title: String, _ meals: [SavedMeal]) -> some View {
        GroupedPanel(title) {
            ForEach(meals) { meal in
                HStack(spacing: Space.xs) {
                    NavigationLink(value: LogRoute.item(.saved(meal.id))) {
                        LogItemRow(title: meal.name, art: art(for: meal), symbol: meal.recipeID == nil && meal.foodID != nil ? "fork.knife" : nil,
                                   kcal: meal.kcal, proteinG: meal.proteinG, isFavourite: meal.isFavourite, showsChevron: false,
                                   timesLogged: meal.useCount)
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                    .accessibilityIdentifier("foodLog.saved.\(meal.id.uuidString)")
                    Button { logAgain(meal) } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.bold))
                            .foregroundStyle(Palette.onPanelAccent)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Palette.panelAccent))
                            .frame(width: Size.minTouch, height: Size.minTouch)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log \(meal.name) again for \(slot.title.lowercased())")
                    .accessibilityIdentifier("foodLog.again.\(meal.id.uuidString)")
                }
            }
        }
    }

    private func recipeRow(_ recipe: Recipe) -> some View {
        let n = perServing[recipe.id]
        return NavigationLink(value: LogRoute.item(.recipe(recipe.id))) {
            LogItemRow(title: recipe.name, art: FoodArtCategory.category(for: recipe), kcal: n?.kcal, proteinG: n?.proteinG,
                       portion: "1 serving")
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        .accessibilityIdentifier("foodLog.recipe.\(recipe.id)")
    }

    private func foodRow(_ food: Food) -> some View {
        let measure = MealLogging.measures(for: food).first
        let n = measure.flatMap { MealLogging.nutrients(food, $0, quantity: $0.defaultQuantity) }
        return NavigationLink(value: LogRoute.item(.food(food.id))) {
            LogItemRow(title: food.plainName, art: FoodArtCategory.picture(name: food.plainName, foodID: food.id), symbol: food.category.symbol,
                       kcal: n?.kcal, proteinG: n?.proteinG,
                       portion: measure.map { "\(MealLogging.quantityText($0.defaultQuantity)) \($0.unitText($0.defaultQuantity))" })
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        .accessibilityIdentifier("foodLog.food.\(food.id)")
    }

    private func art(for meal: SavedMeal) -> FoodArtCategory? {
        if let id = meal.recipeID, let recipe = library.first(where: { $0.id == id }) {
            return FoodArtCategory.category(for: recipe)
        }
        return FoodArtCategory.category(name: meal.name)
    }

    /// One tap: the same amount as last time, into the chosen slot. `finish` plays the success haptic.
    private func logAgain(_ meal: SavedMeal) {
        let source: FoodLogSource = meal.recipeID != nil ? .recipe : (meal.foodID != nil ? .catalog : .manual)
        let draft = FoodLogDraft(name: meal.name, slot: slot,
                                 nutrients: Nutrients(kcal: meal.kcal, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG),
                                 foodID: meal.foodID, recipeID: meal.recipeID, grams: meal.grams, servings: meal.servings,
                                 unit: meal.unit, source: source, isFavourite: meal.isFavourite)
        finish(MealLogWriter.log(draft, context: context, isDemo: model.isDemo).receipt)
    }

    // MARK: Planned

    private func plannedCard(_ meal: MealLog) -> some View {
        PastelCard(.lemon) {
            HStack(spacing: Space.s) {
                FoodArt(category: FoodArtCategory.category(name: meal.name), size: 64, backdrop: false)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Planned for \(slot.title.lowercased())").textStyle(.footnote).foregroundStyle(.secondary)
                    Text(meal.name).textStyle(.headline).lineLimit(2)
                    Text("\(Format.number(meal.kcal)) kcal").textStyle(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xs) { plannedActions(meal) }
                VStack(spacing: Space.xs) { plannedActions(meal) }
            }
            .padding(.top, Space.xs)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func plannedActions(_ meal: MealLog) -> some View {
        Button { finish(MealLogWriter.markPlanned(meal, context: context)) } label: {
            Label("Ate it", systemImage: "checkmark")
                .textStyle(.headline)
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: Size.pill)
                .background(Capsule().fill(Color(hex: 0x0B0A1F)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Logs \(meal.name) for \(slot.title.lowercased())")
        .accessibilityIdentifier("meal.status.eaten")
        Button {
            Haptics.tap()
            path.append(.planned(meal.id))
        } label: {
            Text("Other amount")
                .textStyle(.headline)
                .frame(maxWidth: .infinity, minHeight: Size.pill)
                .background(Capsule().stroke(Color(hex: 0x0B0A1F).opacity(0.3), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("logMeal.adjust")
    }
}

/// A big illustrated way in: scan a photo, add by hand.
struct FoodEntryTile: View {
    @Environment(\.surfaceTone) private var tone
    let art: String
    let symbol: String
    let title: String
    let detail: String
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                LoggingArt(name: art, symbol: symbol, size: 72)
                Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(tone.unselected))
            .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Portion

/// The thing being sized, resolved once so steps and chips stay fast.
struct PortionSubject {
    var name: String
    var art: FoodArtCategory?
    var symbol: String
    var food: Food?
    var recipe: Recipe?
    var recipeNutrition: RecipeNutrition?
    /// A saved meal with no catalog food or recipe: its values per serving.
    var fixedPerServing: Nutrients?
    var measures: [PortionMeasure]
    var sourceLine: String
    /// The person's own value for this food (`FoodValueMemory`) and the database value it replaces.
    var memoryKey: String?
    /// The food's or recipe's key in `FoodValueMemory`, for the Edit button.
    var key: String?
    var yours: FoodValueMemory.Value?
    var reference: FoodValueMemory.Value?

    func nutrients(_ measure: PortionMeasure, quantity: Double) -> Nutrients? {
        guard let base = databaseNutrients(measure, quantity: quantity) else { return nil }
        guard let yours, let reference else { return base }
        return yours.applied(to: base, reference: reference)
    }

    /// The database's own numbers for an amount, before the person's value is applied.
    func databaseNutrients(_ measure: PortionMeasure, quantity: Double) -> Nutrients? {
        if let recipeNutrition { return MealLogging.nutrients(recipeNutrition, measure, quantity: quantity) }
        if let food { return MealLogging.nutrients(food, measure, quantity: quantity) }
        return fixedPerServing?.scaled(by: quantity)
    }

    /// With the person's own value, when they have one for this food.
    @MainActor
    static func resolve(_ item: LoggableItem, store: NutritionStore, model: AppModel, saved: [SavedMeal]) -> PortionSubject? {
        guard var subject = resolveFromDatabase(item, store: store, model: model, saved: saved) else { return nil }
        let key = subject.recipe.map { FoodValueMemory.key(.recipe($0.id)) } ?? subject.food.map { FoodValueMemory.key(.food($0.id)) }
        if !model.isDemo { subject.key = key }
        if !model.isDemo, let key, let entry = AIMemory.shared.foodValues.entry(key), let yours = entry.yours {
            subject.memoryKey = key
            subject.yours = yours
            subject.reference = entry.database
            subject.sourceLine = "Your value. Database: \(subject.sourceLine)"
        }
        return subject
    }

    @MainActor
    private static func resolveFromDatabase(_ item: LoggableItem, store: NutritionStore, model: AppModel,
                                            saved: [SavedMeal]) -> PortionSubject? {
        var food: Food?
        var recipe: Recipe?
        var meal: SavedMeal?
        switch item {
        case .food(let id): food = store.catalog.food(id) ?? FoodDatabase.shared?.food(id)
        case .recipe(let id): recipe = store.recipe(id, model: model)
        case .saved(let id):
            meal = saved.first { $0.id == id }
            if let rid = meal?.recipeID { recipe = store.recipe(rid, model: model) }
            if recipe == nil, let fid = meal?.foodID { food = store.catalog.food(fid) ?? FoodDatabase.shared?.food(fid) }
        }
        if let recipe {
            let n = RecipeEngine.nutrition(recipe, catalog: store.catalog)
            let ids = (n?.fdcIds ?? []).prefix(3).map(String.init).joined(separator: ", ")
            return PortionSubject(name: recipe.name, art: FoodArtCategory.category(for: recipe), symbol: "fork.knife",
                                  recipe: recipe, recipeNutrition: n, measures: MealLogging.measures(for: recipe),
                                  sourceLine: ids.isEmpty ? "Computed from catalog values" : "USDA FoodData Central \(ids), not yet verified")
        }
        if let food {
            // A database food brings its own household portions and source.
            let db = FoodDatabase.shared, row = db?.item(food.id)
            return PortionSubject(name: food.plainName, art: FoodArtCategory.picture(name: food.plainName, foodID: food.id),
                                  symbol: food.category.symbol, food: food,
                                  measures: row.flatMap { r in db?.measures(r) } ?? MealLogging.measures(for: food),
                                  sourceLine: row?.sourceLine ?? NutritionText.source(food))
        }
        guard let meal else { return nil }
        // Saved values describe the whole earlier portion; divide back to one serving so a
        // repeat log is not scaled twice.
        let servings = max(meal.servings ?? 1, 0.25)
        let total = Nutrients(kcal: meal.kcal, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG)
        let serving = PortionMeasure(kind: .serving, title: "Serving", detail: "As logged before", gramsPerUnit: 0,
                                     weighed: .asSold, step: 0.5, range: 0.5...10, defaultQuantity: servings)
        return PortionSubject(name: meal.name, art: FoodArtCategory.category(name: meal.name), symbol: "fork.knife",
                              fixedPerServing: total.scaled(by: 1 / servings), measures: [serving],
                              sourceLine: "Saved values from an earlier log")
    }
}

/// Step 2: four big illustrated helpings, household units and an exact stepper.
struct PortionEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(NutritionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SavedMeal.lastUsedAt, order: .reverse) private var saved: [SavedMeal]
    let item: LoggableItem
    @Binding var slot: MealSlot
    var initialQuantity: Double? = nil
    let onLogged: @MainActor (LogReceipt) -> Void

    @State private var subject: PortionSubject?
    @State private var kind: PortionMeasure.Kind = .serving
    @State private var quantity: Double = 1
    @State private var favourite = false
    @State private var didSetUp = false
    @State private var showReview = false
    @State private var editingNumbers = false

    private var measure: PortionMeasure? {
        subject?.measures.first { $0.kind == kind } ?? subject?.measures.first
    }

    private var nutrients: Nutrients? {
        guard let subject, let measure else { return nil }
        return subject.nutrients(measure, quantity: quantity)
    }

    var body: some View {
        FoodStepScroll {
            FoodStepHeader(step: 1, title: "How much?")
            if let subject {
                HStack(spacing: Space.s) {
                    FoodArt(category: subject.art, size: 56)
                    Text(subject.name).textStyle(.headline).foregroundStyle(Palette.ink).lineLimit(2)
                }
            }
            if let subject, let measure {
                if subject.measures.count > 1 {
                    UnitChips(measures: subject.measures, selection: kindBinding)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s)], spacing: Space.s) {
                    ForEach(FoodPortionPreset.presets(for: measure)) { preset in
                        PortionPresetTile(preset: preset, art: subject.art,
                                          amount: "\(MealLogging.quantityText(preset.quantity)) \(measure.unitText(preset.quantity))",
                                          kcal: subject.nutrients(measure, quantity: preset.quantity)?.kcal,
                                          isSelected: quantity == preset.quantity) {
                            withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { quantity = preset.quantity }
                        }
                    }
                }
                VStack(spacing: Space.xs) {
                    QuantityStepper(value: $quantity, step: measure.step, range: measure.range,
                                    unit: measure.unitText(quantity))
                    if let detail = portionDetail(measure) {
                        Text(detail).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                            .contentTransition(.numericText())
                    }
                }
                .frame(maxWidth: .infinity)
                if nutrients == nil {
                    Notice(text: "No cooked weight for this food. Pick raw grams or a serving.")
                }
            } else if didSetUp {
                Notice(text: "This item is no longer available.")
            }
            if subject?.key != nil, measure != nil, nutrients != nil {
                Button {
                    Haptics.tap()
                    editingNumbers = true
                } label: {
                    Label("Edit calories", systemImage: "pencil").textStyle(.subheadline)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("portion.edit")
            }
            if let key = subject?.memoryKey {
                Text("Showing your value.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                Button("Use database value") {
                    Haptics.warning()
                    AIMemory.shared.resetFoodValue(key)
                    subject = PortionSubject.resolve(item, store: store, model: model, saved: saved)
                }
                .textStyle(.footnote)
                .frame(minHeight: Size.minTouch)
                .accessibilityIdentifier("portion.resetValue")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .bottomBar {
            PrimaryButton(title: "Next, \(Format.number(nutrients?.kcal ?? 0)) kcal", isEnabled: nutrients != nil) {
                showReview = true
            }
            .tone(.panel)
            .contentTransition(.numericText())
            .accessibilityIdentifier("portion.next")
        }
        .sheet(isPresented: $editingNumbers) {
            if let subject, let measure, let n = nutrients {
                NutrientEditSheet(foodName: subject.name,
                                  amountText: "\(MealLogging.quantityText(quantity)) \(measure.unitText(quantity))",
                                  initial: n, canRemember: true, asksToRemember: false) { typed, _ in saveTyped(typed) }
            }
        }
        .navigationDestination(isPresented: $showReview) {
            if let draft, let subject, let measure {
                FoodReviewView(draft: draft, art: subject.art,
                               portion: "\(MealLogging.quantityText(quantity)) \(measure.unitText(quantity))",
                               sourceLine: subject.sourceLine, slot: $slot, favourite: $favourite, onLogged: onLogged)
            }
        }
        .animation(Motion.resolve(Motion.number, reduceMotion: reduceMotion), value: quantity)
        .onAppear(perform: setUp)
    }

    /// Changing the measure keeps roughly the same amount of food.
    private var kindBinding: Binding<PortionMeasure.Kind> {
        Binding {
            kind
        } set: { newKind in
            guard let subject, let old = measure, let new = subject.measures.first(where: { $0.kind == newKind }) else {
                kind = newKind
                return
            }
            kind = newKind
            quantity = convert(quantity, from: old, to: new)
        }
    }

    private func convert(_ q: Double, from old: PortionMeasure, to new: PortionMeasure) -> Double {
        guard old.weighed == new.weighed, old.gramsPerUnit > 0, new.gramsPerUnit > 0 else { return new.defaultQuantity }
        let raw = old.grams(q) / new.gramsPerUnit
        let snapped = (raw / new.step).rounded() * new.step
        return min(new.range.upperBound, max(new.range.lowerBound, snapped))
    }

    private func portionDetail(_ m: PortionMeasure) -> String? {
        switch m.kind {
        case .grams, .cookedGrams: return nil
        case .serving: return m.detail
        default:
            let g = m.grams(quantity)
            guard g > 0 else { return m.detail }
            let state = m.weighed == .cooked ? " cooked" : (m.weighed == .raw ? " raw" : "")
            return "About \(Format.number(g)) g\(state)"
        }
    }

    private func setUp() {
        guard !didSetUp else { return }
        subject = PortionSubject.resolve(item, store: store, model: model, saved: saved)
        didSetUp = true
        guard let subject, let first = subject.measures.first else { return }
        kind = first.kind
        quantity = first.defaultQuantity
        let mineSaved = saved.filter { $0.isDemo == model.isDemo }
        var match: SavedMeal?
        if case .saved(let id) = item { match = mineSaved.first { $0.id == id } }
        if match == nil, let r = subject.recipe { match = mineSaved.first { $0.recipeID == r.id } }
        if match == nil, let f = subject.food { match = mineSaved.first { $0.foodID == f.id && $0.recipeID == nil } }
        favourite = match?.isFavourite ?? false
        // "2 roti" typed in search: start at 2 when the first measure counts pieces or servings.
        if let initialQuantity, !first.isWeight {
            quantity = min(first.range.upperBound, max(first.range.lowerBound, initialQuantity))
            return
        }
        // Start from the last logged amount.
        guard let match, case .saved = item else { return }
        restore(match, in: subject)
    }

    private func restore(_ meal: SavedMeal, in subject: PortionSubject) {
        if let servings = meal.servings, meal.unit == .serving {
            if let m = subject.measures.first(where: { !$0.isWeight }) {
                kind = m.kind
                quantity = servings
            }
        } else if let grams = meal.grams {
            let wantCooked = meal.unit == .cooked
            if let m = subject.measures.first(where: { $0.isWeight && ($0.weighed == .cooked) == wantCooked }) {
                kind = m.kind
                quantity = grams.rounded()
            }
        }
    }

    /// The typed numbers for this amount become the food's value, used everywhere from now on.
    private func saveTyped(_ typed: Nutrients) {
        guard let subject, let measure, let key = subject.key else { return }
        let grams = measure.grams(quantity)
        guard grams > 0, let base = subject.databaseNutrients(measure, quantity: quantity) else { return }
        AIMemory.shared.setFoodValue(key, yours: .init(typed.scaled(by: 100 / grams)), database: .init(base.scaled(by: 100 / grams)))
        self.subject = PortionSubject.resolve(item, store: store, model: model, saved: saved)
    }

    /// What will be logged. Slot and favourite are applied on the review step.
    private var draft: FoodLogDraft? {
        guard let nutrients, let measure, let subject else { return nil }
        if let recipe = subject.recipe {
            if measure.kind == .serving {
                return FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, recipeID: recipe.id,
                                    servings: quantity, unit: .serving, source: .recipe)
            }
            return FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, recipeID: recipe.id,
                                grams: measure.grams(quantity), unit: .cooked, source: .recipe)
        }
        if let food = subject.food {
            let isServing = measure.gramsPerUnit == food.servingGrams && !measure.isWeight
            let unit: PortionUnit = isServing ? .serving : (measure.weighed == .cooked ? .cooked : (measure.weighed == .raw ? .raw : .asSold))
            return FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, foodID: food.id,
                                grams: isServing ? nil : measure.grams(quantity), servings: isServing ? quantity : nil,
                                unit: unit, source: .catalog)
        }
        return FoodLogDraft(name: subject.name, slot: slot, nutrients: nutrients, servings: quantity, unit: .serving,
                            source: .manual)
    }
}

// MARK: - Review

/// Step 3: the portion against the day, the meal and favourite, where the numbers came from.
struct FoodReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    let draft: FoodLogDraft
    let art: FoodArtCategory?
    let portion: String
    let sourceLine: String
    @Binding var slot: MealSlot
    @Binding var favourite: Bool
    let onLogged: @MainActor (LogReceipt) -> Void

    /// Eaten today before this portion. A planned meal in this slot is replaced, so it never counts.
    private var eatenBefore: Double {
        DayLedger(entries: allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry))
            .eatenKcal
    }

    var body: some View {
        let n = draft.nutrients
        FoodStepScroll {
            FoodStepHeader(step: 2, title: "Look right?")
            HStack(spacing: Space.m) {
                FoodArt(category: art, size: 88)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(draft.name).textStyle(.headline).foregroundStyle(Palette.ink).lineLimit(3)
                    Text(portion).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .firstTextBaseline) {
                Numeral(value: Format.number(n.kcal), unit: "kcal", style: .numeralLarge)
                Spacer(minLength: Space.xs)
                ProvenanceTag(provenance: draft.provenance)
            }
            TrackerStats([
                TrackerStatItem(value: Format.number(n.proteinG), unit: "g", label: "Protein"),
                TrackerStatItem(value: Format.number(n.carbsG), unit: "g", label: "Carbs"),
                TrackerStatItem(value: Format.number(n.fatG), unit: "g", label: "Fat"),
            ])
            FoodDayImpact(before: eatenBefore, adding: n.kcal, target: model.plan?.calories)
            GroupedPanel(nil) {
                SettingsRow(symbol: slot.symbol, title: "Meal") {
                    Picker("Meal", selection: $slot) {
                        ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityIdentifier("review.slot")
                }
                SettingsRow(symbol: favourite ? "heart.fill" : "heart", title: "Favourite") {
                    Toggle("Favourite", isOn: $favourite).labelsHidden()
                        .accessibilityIdentifier("portion.favourite")
                }
            }
            Text(sourceLine).textStyle(.footnote).foregroundStyle(Palette.inkTertiary)
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: favourite) { _, _ in Haptics.selection() }
        .onChange(of: slot) { _, _ in Haptics.selection() }
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())") { save() }
                .tone(.panel)
                .accessibilityIdentifier("portion.save")
        }
    }

    private func save() {
        var d = draft
        d.slot = slot
        d.isFavourite = favourite
        onLogged(MealLogWriter.log(d, context: context, isDemo: model.isDemo).receipt)
    }
}

/// Today so far and this portion on one bar, against the target range when there is one.
struct FoodDayImpact: View {
    @Environment(\.surfaceTone) private var tone
    let before: Double
    let adding: Double
    let target: ValueRange?

    private var total: Double { before + adding }
    private var isAbove: Bool { target.map { total > $0.upper } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(line).textStyle(.subheadline).foregroundStyle(isAbove ? tone.attention : tone.ink2).monospacedDigit()
            if let target, target.upper > 0 {
                GeometryReader { geo in
                    let scale = max(target.upper, total, 1)
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(tone.track)
                        Capsule().fill(isAbove ? tone.attention : tone.accent).frame(width: max(8, w * total / scale))
                        Capsule().fill(tone.accent.opacity(0.4)).frame(width: w * before / scale)
                        Rectangle().fill(tone.ink).frame(width: 2).offset(x: w * target.lower / scale)
                    }
                }
                .frame(height: 12)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        guard let target else { return "Today \(Format.number(total)) kcal with this" }
        let base = "Today \(Format.number(total)) of \(Format.range(target.lower, target.upper)) kcal with this"
        return isAbove ? base + ", above your range" : base
    }
}

// MARK: - Planned portion

/// A planned meal eaten in another amount: half a plate, one and a half.
struct PlannedPortionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MealLog.slot) private var allMeals: [MealLog]
    let mealID: UUID
    let onLogged: @MainActor (LogReceipt) -> Void
    @State private var portion: Double = 1

    private static let plate = PortionMeasure(kind: .serving, title: "Plate", gramsPerUnit: 0, weighed: .asSold,
                                              step: 0.25, range: 0.25...3, defaultQuantity: 1)

    private var meal: MealLog? { allMeals.first { $0.id == mealID } }
    private var slot: MealSlot { meal.flatMap { MealLogging.slot(order: $0.slot) } ?? MealLogging.defaultSlot(for: .now) }

    private var eatenBefore: Double {
        DayLedger(entries: allMeals.filter { Calendar.current.isDateInToday($0.day) && $0.isDemo == model.isDemo }.map(\.entry))
            .eatenKcal
    }

    var body: some View {
        FoodStepScroll {
            FoodStepHeader(step: 1, title: "How much?")
            if let meal {
                let art = FoodArtCategory.category(name: meal.name)
                let adjusted = MealLogging.adjusted(meal.entry, portion: portion)
                HStack(spacing: Space.s) {
                    FoodArt(category: art, size: 56)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(meal.name).textStyle(.headline).foregroundStyle(Palette.ink).lineLimit(2)
                        Text("Plan is \(Format.number(meal.kcal)) kcal").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s)], spacing: Space.s) {
                    ForEach(FoodPortionPreset.presets(for: Self.plate)) { preset in
                        PortionPresetTile(preset: preset, art: art, amount: plates(preset.quantity),
                                          kcal: MealLogging.adjusted(meal.entry, portion: preset.quantity).kcal,
                                          isSelected: portion == preset.quantity) {
                            withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { portion = preset.quantity }
                        }
                    }
                }
                QuantityStepper(value: $portion, step: 0.25, range: 0.25...3, unit: portion == 1 ? "plate" : "plates")
                FoodDayImpact(before: eatenBefore, adding: adjusted.kcal, target: model.plan?.calories)
            } else {
                Notice(text: "This meal is no longer planned.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: meal?.status == .planned) { save() }
                .tone(.panel)
                .accessibilityIdentifier("portion.save")
        }
    }

    private func plates(_ q: Double) -> String { "\(MealLogging.quantityText(q)) \(q == 1 ? "plate" : "plates")" }

    private func save() {
        guard let meal else { return }
        onLogged(MealLogWriter.markPlanned(meal, portion: portion, context: context))
    }
}

// MARK: - Add by hand

/// A dish the catalog doesn't know: name, energy and, if known, protein. Saved as an estimate.
struct FoodQuickAddView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Binding var slot: MealSlot
    let initialName: String
    /// From a photographed label: values per 100 g or ml, logged by the amount eaten.
    var label: NutritionLabelReading? = nil
    let onLogged: @MainActor (LogReceipt) -> Void

    @State private var name = ""
    @State private var kcal: Double?
    @State private var protein: Double?
    /// Grams or ml eaten, label mode only.
    @State private var amount: Double? = 100
    @State private var didSetUp = false
    @FocusState private var focus: Field?

    enum Field: Hashable, CaseIterable { case name, kcal, protein }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var isValid: Bool {
        guard let kcal, (1...5000).contains(kcal), !trimmedName.isEmpty else { return false }
        return protein.map { (0...300).contains($0) } ?? true
    }

    /// Why Log is off when a typed number is out of range, so the button never looks broken.
    private var problem: String? {
        if let kcal, !(1...5000).contains(kcal) { return "Energy needs to be between 1 and 5,000 kcal." }
        if let protein, !(0...300).contains(protein) { return "Protein needs to be 300 g or less." }
        return nil
    }

    var body: some View {
        FoodStepScroll {
            FoodStepHeader(step: 1, title: label == nil ? "Add by hand" : "From the label")
            MealSlotPicker(selection: $slot, compact: true)
            if let label { labelSummary(label) }
            field("Name") {
                HStack(spacing: Space.xs) {
                    TextField("What was it", text: $name)
                        .textInputAutocapitalization(.sentences)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .kcal }
                        .accessibilityIdentifier("quickAdd.name")
                    VoiceInputButton(text: $name)
                        .accessibilityIdentifier("quickAdd.mic")
                }
            }
            field("Energy, kcal") {
                TextField("450", value: $kcal, format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .kcal)
                    .accessibilityIdentifier("quickAdd.kcal")
            }
            field("Protein, g (if you know it)") {
                TextField("Optional", value: $protein, format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: .protein)
                    .accessibilityIdentifier("quickAdd.protein")
            }
            if let problem {
                Text(problem).textStyle(.footnote).foregroundStyle(Palette.attention)
                    .accessibilityIdentifier("quickAdd.problem")
            }
            Text(label == nil ? "Your numbers are saved as an estimate."
                 : "Read from your label on this iPhone. Check the numbers, then log.")
                .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton(previous: focus == Field.allCases.first ? nil : { move(-1) },
                            next: focus == Field.allCases.last ? nil : { move(1) })
        .bottomBar {
            PrimaryButton(title: "Log \(slot.title.lowercased())", isEnabled: isValid) { save() }
                .tone(.panel)
                .accessibilityIdentifier("quickAdd.save")
        }
        .onAppear {
            guard !didSetUp else { return }
            didSetUp = true
            name = label == nil ? initialName : "Food from label"
            focus = label == nil ? (initialName.isEmpty ? .name : .kcal) : nil
            applyLabel()
        }
        .onChange(of: amount) { applyLabel() }
    }

    /// The label's values per 100, the amount eaten and what to check.
    @ViewBuilder
    private func labelSummary(_ label: NutritionLabelReading) -> some View {
        let unit = label.basis == .per100ml ? "ml" : "g"
        field("Amount eaten, \(unit)") {
            TextField("100", value: $amount, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .accessibilityIdentifier("label.amount")
        }
        let per100 = [("kcal", label.values[.energy]), ("g protein", label.values[.protein]),
                      ("g carbs", label.values[.carbs]), ("g fat", label.values[.fat])]
            .compactMap { name, value in value.map { "\(Format.number($0, decimals: name == "kcal" ? 0 : 1)) \(name)" } }
        if label.basis != nil, !per100.isEmpty {
            Text("Per 100 \(unit): " + per100.joined(separator: ", ")).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
        }
        ForEach(label.issues, id: \.self) { Notice(text: $0, isAttention: true) }
    }

    /// Calories and protein for the amount eaten, from the label. The person can still change them.
    private func applyLabel() {
        guard let label, label.basis != nil, let amount, amount > 0 else { return }
        if let energy = label.values[.energy] { kcal = (energy * amount / 100).rounded() }
        if let p = label.values[.protein] { protein = (p * amount / 10).rounded() / 10 }
    }

    private func field<Input: View>(_ label: String, @ViewBuilder _ input: () -> Input) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            FieldLabel(text: label)
            input()
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.m)
                .frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))
        }
    }

    private func move(_ delta: Int) {
        guard let focus, let i = Field.allCases.firstIndex(of: focus) else { return }
        let j = i + delta
        if Field.allCases.indices.contains(j) { self.focus = Field.allCases[j] }
    }

    /// Carbs or fat for the amount eaten, from the label; 0 without one.
    private func labelGrams(_ nutrient: NutritionLabelReading.Nutrient) -> Double {
        guard let label, label.basis != nil, let amount, let per100 = label.values[nutrient] else { return 0 }
        return (per100 * amount / 10).rounded() / 10
    }

    private func save() {
        guard isValid, let kcal else { return }
        let draft = FoodLogDraft(name: trimmedName, slot: slot,
                                 nutrients: Nutrients(kcal: kcal, proteinG: protein ?? 0,
                                                      carbsG: labelGrams(.carbs), fatG: labelGrams(.fat)),
                                 servings: 1, unit: .serving, source: .manual)
        focus = nil
        onLogged(MealLogWriter.log(draft, context: context, isDemo: model.isDemo).receipt)
    }
}

// MARK: - Done

/// The success state: the logged-meal illustration, what was logged, today's total, Undo.
struct FoodLoggedView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let receipt: LogReceipt
    let todayKcal: Double
    let target: ValueRange?
    let onUndo: @MainActor () -> Void
    let onDone: @MainActor () -> Void
    /// Back to search for the next food of the same meal; nil hides the button.
    var onAnother: (@MainActor () -> Void)? = nil
    @State private var appeared = false

    var body: some View {
        VStack(spacing: Space.l) {
            Spacer(minLength: Space.l)
            LoggingArt(name: "meal-logged", symbol: "checkmark", size: 200)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
                .opacity(appeared || reduceMotion ? 1 : 0)
            VStack(spacing: Space.xs) {
                Text(receipt.title).textStyle(.largeTitle).foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(receipt.value).textStyle(.headline).foregroundStyle(Palette.inkSecondary).monospacedDigit()
                Text(todayLine).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary).monospacedDigit()
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: Space.l)
            VStack(spacing: Space.s) {
                PrimaryButton(title: "Done") { onDone() }
                    .accessibilityIdentifier("foodLog.done")
                if let onAnother {
                    SecondaryButton(title: "Add another food", systemImage: "plus") { onAnother() }
                        .accessibilityIdentifier("foodLog.another")
                }
                SecondaryButton(title: "Undo", systemImage: "arrow.uturn.backward") { onUndo() }
                    .accessibilityIdentifier("logToast.undo")
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.bottom, Space.m)
        .readableWidth()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tone(.panel)
        .background(Palette.surface)
        .onAppear {
            withAnimation(Motion.resolve(.spring(duration: 0.5, bounce: 0.35), reduceMotion: reduceMotion)) { appeared = true }
            AccessibilityNotification.Announcement(receipt.accessibilityText).post()
        }
        .accessibilityIdentifier("foodLog.success")
    }

    private var todayLine: String {
        guard let target else { return "\(Format.number(todayKcal)) kcal today" }
        return "\(Format.number(todayKcal)) of \(Format.range(target.lower, target.upper)) kcal today"
    }
}
