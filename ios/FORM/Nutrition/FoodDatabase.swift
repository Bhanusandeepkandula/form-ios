import Foundation
import SQLite3
import FormCore

/// FORM's offline food database, `FoodDB.sqlite` in the app bundle, built by `tools/fooddb` from
/// USDA FoodData Central (CC0) and Open Food Facts India (ODbL). Read only, on the phone: search,
/// barcode and AI item lookups never leave it. Values are per 100 g (per 100 ml for drinks).
/// Foods appear in the app as catalog `Food`s with ids `db-<row>`, so the portion step, saving
/// and re-logging work as for FORM's own catalog.
final class FoodDatabase: @unchecked Sendable {
    static let shared: FoodDatabase? = FoodDatabase()
    static let idPrefix = "db-"

    struct Item: Sendable, Hashable, Identifiable {
        let id: Int64
        let source: String
        let sourceID: String
        let name: String
        let brand: String?
        let per100: Nutrients
        let fibre: Double?
        let isLiquid: Bool
        let category: String?
        let aliases: String

        var foodID: String { FoodDatabase.idPrefix + String(id) }
        var isUSDA: Bool { source.hasPrefix("usda") }
        var displayName: String { brand.map { "\(name), \($0)" } ?? name }

        /// Where the numbers come from, in a few words.
        var sourceLine: String {
            switch source {
            case "usda_fndds": "USDA FoodData Central, FNDDS \(sourceID)"
            case "usda_sr": "USDA FoodData Central, SR Legacy \(sourceID)"
            case "usda_foundation": "USDA FoodData Central, Foundation \(sourceID)"
            case "off": "Open Food Facts, barcode \(sourceID). Crowd data, check the pack"
            default: "FORM food database"
            }
        }
    }

    struct Portion: Sendable, Hashable {
        let label: String
        let grams: Double
    }

    struct Source: Sendable, Decodable, Hashable {
        let name: String
        let version: String?
        let licence: String?
        let url: String?
        let attribution: String?
    }

    private var db: OpaquePointer?
    private let lock = NSLock()
    fileprivate let artLock = NSLock()
    fileprivate var artCache: [String: FoodArtCategory?] = [:]

    init?(url: URL? = Bundle.main.url(forResource: "FoodDB", withExtension: "sqlite")) {
        guard let url else { return nil }
        var handle: OpaquePointer?
        let path = "file:\(url.path(percentEncoded: true))?immutable=1"
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            return nil
        }
        db = handle
    }

    deinit { sqlite3_close(db) }

    // MARK: Search

    /// Foods whose name or aliases contain every word typed (prefixes count), best first:
    /// an exact alias or name, then USDA records before crowd data, then shorter names.
    func search(_ text: String, limit: Int = 20) -> [Item] {
        let words = Self.words(text)
        guard !words.isEmpty else { return [] }
        // Singular stems with a prefix match, so "eggs" finds "egg" and "eggs" alike.
        let match = words.map { "\"\(FoodSearch.stem($0))\"*" }.joined(separator: " ")
        let rows = query("""
            SELECT f.id, f.source, f.source_id, f.name, f.brand, f.kcal, f.protein, f.carbs, f.fat, f.fibre, f.is_liquid, f.category, t.aliases
            FROM food_fts t JOIN food f ON f.id = t.rowid
            WHERE food_fts MATCH ? ORDER BY bm25(food_fts, 1.0, 3.0) LIMIT 80
            """, [match])
        let phrase = words.joined(separator: " ")
        return rows.enumerated().sorted { a, b in
            let sa = Self.score(a.element, phrase: phrase, words: words) - Double(a.offset) * 0.05
            let sb = Self.score(b.element, phrase: phrase, words: words) - Double(b.offset) * 0.05
            return sa > sb
        }.prefix(limit).map(\.element)
    }

    /// The one database food an AI-read item name clearly is, or nil. Strict on purpose, because
    /// a wrong match puts a wrong number on a log: an alias FORM wrote by hand, or a USDA food
    /// whose own name (the part before the first comma) is exactly what was said. "Salad" never
    /// becomes "salad dressing", "oats" never dry oats (a described bowl is cooked), "fried chicken"
    /// never a meatless nugget. No match is better than a wrong one.
    func bestMatch(_ itemName: String) -> Item? {
        let words = Self.words(itemName).filter { !Self.fillers.contains($0) }
        guard !words.isEmpty else { return nil }
        let phrase = words.joined(separator: " ")
        let asked = Set(words.map(Self.singular))
        return search(phrase, limit: 12).first { item in
            guard Self.fitsAsEaten(item, asked: asked) else { return false }
            let aliases = item.aliases.components(separatedBy: "|").map { Self.words($0).joined(separator: " ") }
            if aliases.contains(phrase) { return true }
            guard item.isUSDA, !(asked.count == 1 && !asked.isDisjoint(with: Self.tooGeneric)) else { return false }
            let segments = item.name.components(separatedBy: ",")
            let head = Self.words(segments[0]).map(Self.singular)
            guard Set(head) == asked else { return false }
            // What follows the name may only describe it ("raw", "cooked", "NFS"), never name a
            // kind of it ("Soup, bouillabaisse", "Cake, fruit cake").
            let rest = segments.dropFirst().flatMap { Self.words($0) }.map(Self.singular)
            return rest.allSatisfy { Self.describes.contains($0) || $0.allSatisfy(\.isNumber) }
        }
    }

    /// A single word like these names a whole group of foods, so no one record stands for it.
    static let tooGeneric: Set<String> = ["cereal", "meat", "sauce", "soup", "cake", "snack", "drink", "dessert", "sweet", "curry",
                                          "gravy", "salad", "food", "dish", "meal", "fat", "oil", "fish", "vegetable"]

    /// Words USDA adds after a food's name that don't change what the food is.
    static let describes: Set<String> = [
        "raw", "cooked", "boiled", "steamed", "roasted", "baked", "plain", "whole", "white", "regular", "nfs", "ns", "as", "to", "fat",
        "with", "without", "salt", "salted", "unsalted", "skin", "skinless", "added", "vitamin", "d", "milkfat", "enriched",
        "unenriched", "long", "grain", "medium", "commercially", "prepared", "fresh", "mature", "seed", "all", "type", "meat",
        "only", "drained", "solid", "and", "or", "fryer", "broiler", "lean", "separable", "trimmed", "includes", "soft",
        "crumb", "bread", "commercial", "home", "recipe", "low", "reduced", "nonfat", "skim", "percent", "lowfat", "unsweetened",
        "all", "purpose", "wheat", "brown", "red", "green", "yellow", "ripe", "fruit", "from", "the", "of", "in", "no", "not",
    ]

    /// The record describes the food as a person eats it: not dry, powdered or uncooked when
    /// that wasn't asked, and cooked where the food is eaten cooked.
    static func fitsAsEaten(_ item: Item, asked: Set<String>) -> Bool {
        if item.category == "Baby Foods" { return false }
        let name = Set(words(item.name).map(singular))
        let notAsked = { (w: String) in name.contains(w) && !asked.contains(w) }
        if ["dry", "dried", "uncooked", "powder", "powdered", "flour", "dehydrated", "concentrate", "mix"].contains(where: notAsked) { return false }
        if name.contains("raw"), !asked.contains("raw"), !eatenRaw.contains(item.category ?? "") { return false }
        // FNDDS records are foods as eaten (an oatmeal, a dal, a rice dish); SR and Foundation
        // list the dry grain or pulse unless the name says cooked.
        let head = Set(words(item.name.components(separatedBy: ",")[0]).map(singular))
        if item.source != "usda_fndds", !head.isDisjoint(with: eatenCooked),
           name.isDisjoint(with: ["cooked", "boiled", "steamed", "prepared", "porridge"]) { return false }
        return true
    }

    /// Foods that are only eaten cooked. A record without a cooked state is the dry grain or pulse.
    static let eatenCooked: Set<String> = [
        "oat", "rice", "pasta", "spaghetti", "macaroni", "noodle", "lentil", "bean", "chickpea", "quinoa", "couscous",
        "semolina", "barley", "millet", "bulgur", "vermicelli", "pea", "sago", "tapioca", "buckwheat",
    ]
    /// USDA categories whose raw records are eaten as they are.
    static let eatenRaw: Set<String> = [
        "Vegetables and Vegetable Products", "Fruits and Fruit Juices", "Dairy and Egg Products", "Nut and Seed Products",
        "Nuts and seeds", "Other vegetables and combinations", "Eggs and omelets",
    ]

    static func singular(_ w: String) -> String {
        w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
    }

    func item(_ foodID: String) -> Item? {
        guard foodID.hasPrefix(Self.idPrefix), let id = Int64(foodID.dropFirst(Self.idPrefix.count)) else { return nil }
        return query("""
            SELECT f.id, f.source, f.source_id, f.name, f.brand, f.kcal, f.protein, f.carbs, f.fat, f.fibre, f.is_liquid, f.category,
                   COALESCE((SELECT aliases FROM food_fts WHERE rowid = f.id), '')
            FROM food f WHERE f.id = ?
            """, [String(id)]).first
    }

    func item(barcode: String) -> Item? {
        let code = barcode.filter(\.isNumber)
        guard !code.isEmpty else { return nil }
        // UPC-A, EAN-13 and GTIN-14 write the same product with more or fewer leading zeros.
        for variant in Barcode.variants(code) {
            if let found = query("""
                SELECT f.id, f.source, f.source_id, f.name, f.brand, f.kcal, f.protein, f.carbs, f.fat, f.fibre, f.is_liquid, f.category, ''
                FROM barcode b JOIN food f ON f.id = b.food_id WHERE b.code = ?
                """, [variant]).first { return found }
        }
        return nil
    }

    func portions(_ item: Item) -> [Portion] {
        lock.lock(); defer { lock.unlock() }
        var out: [Portion] = []
        let sql = "SELECT label, grams FROM portion WHERE food_id = ? ORDER BY grams"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, item.id)
        while sqlite3_step(stmt) == SQLITE_ROW {
            let label = String(cString: sqlite3_column_text(stmt, 0))
            let grams = sqlite3_column_double(stmt, 1)
            if grams > 0, grams <= 2000 { out.append(Portion(label: label, grams: grams)) }
        }
        return out
    }

    /// The sources and their credit lines, for You > Data sources.
    var sources: [Source] {
        lock.lock(); defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM meta WHERE key = 'sources'", -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) else { return [] }
        return (try? JSONDecoder().decode([Source].self, from: Data(String(cString: text).utf8))) ?? []
    }

    // MARK: As a catalog food

    /// The database food as a catalog `Food`, with its household portions as the serving.
    func food(_ item: Item) -> Food {
        let first = portionChoices(item).first
        return Food(id: item.foodID, name: item.displayName, category: Self.category(item), kind: Self.kind(item),
                    state: .asSold, per100g: item.per100, fdcId: item.isUSDA ? Int(item.sourceID) : nil,
                    fdcDescription: item.isUSDA ? item.name : nil, source: item.sourceLine, verified: item.isUSDA,
                    servingGrams: first?.grams, servingLabel: first.map { "\($0.label), \(Int($0.grams.rounded())) g" })
    }

    func food(_ foodID: String) -> Food? { item(foodID).map(food) }

    /// Household portions as portion units, then grams.
    func measures(_ item: Item) -> [PortionMeasure] {
        var out = portionChoices(item).map { choice in
            PortionMeasure(kind: choice.kind, title: Self.title(choice.kind, label: choice.label),
                           detail: "\(choice.label), \(Int(choice.grams.rounded())) \(item.isLiquid ? "ml" : "g")",
                           gramsPerUnit: choice.grams, weighed: .asSold)
        }
        out.append(PortionMeasure(kind: .grams, title: item.isLiquid ? "ml" : "g", gramsPerUnit: 1, weighed: .asSold,
                                  step: 10, range: 1...3000, defaultQuantity: (out.first?.gramsPerUnit ?? 100).rounded()))
        return out
    }

    /// One portion per unit kind, at most four: the medium size where there are sizes (a medium
    /// roti, not the smallest), else the middle one. Useless entries ("1 surface inch") are left out.
    func portionChoices(_ item: Item) -> [(kind: PortionMeasure.Kind, label: String, grams: Double)] {
        let usable = portions(item).filter { p in
            let l = p.label.lowercased()
            let notHousehold = ["surface inch", "quantity not specified", "serving size", "quart", "gallon", "liter", "litre", "pint",
                                " oz", "pound", " lb"]
            return !notHousehold.contains(where: l.contains) && p.grams >= 3
        }
        var byKind: [PortionMeasure.Kind: [Portion]] = [:]
        for p in usable { byKind[Self.kind(of: p.label), default: []].append(p) }
        let order: [PortionMeasure.Kind] = [.roti, .piece, .katori, .glass, .cup, .serving, .tbsp, .tsp]
        return order.compactMap { kind in
            guard let list = byKind[kind]?.sorted(by: { $0.grams < $1.grams }), !list.isEmpty else { return nil }
            let pick = list.first { $0.label.lowercased().contains("medium") } ?? list[list.count / 2]
            return (kind, pick.label, pick.grams)
        }.prefix(4).map { $0 }
    }

    // MARK: Helpers

    static let fillers: Set<String> = [
        "a", "an", "the", "of", "some", "my", "plain", "homemade", "home", "made", "style", "fresh", "small", "medium",
        "large", "big", "bowl", "cup", "glass", "katori", "plate", "serving", "portion", "piece", "pieces", "helping", "with", "and",
    ]
    /// Words in USDA names that don't change what the food is.
    static let harmless: Set<String> = [
        "plain", "cooked", "boiled", "steamed", "prepared", "regular", "ns", "as", "to", "form", "made", "from", "home", "recipe",
        "or", "and", "without", "added", "fat", "salt", "raw", "fresh", "whole", "white", "mature", "seeds", "drained", "solids",
    ]
    /// Words that make it a different food than the one named.
    static let changesTheFood: Set<String> = [
        "with", "fried", "sauce", "gravy", "chicken", "beef", "pork", "mutton", "lamb", "fish", "shrimp", "egg", "cheese",
        "cream", "sugar", "sweetened", "chocolate", "flour", "dry", "dried", "powder", "frozen", "canned", "juice", "baby", "infant",
    ]

    static func words(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func score(_ item: Item, phrase: String, words: [String]) -> Double {
        var s = 0.0
        let name = Self.words(item.name).joined(separator: " ")
        let aliases = item.aliases.lowercased().components(separatedBy: "|").map { Self.words($0).joined(separator: " ") }
        if aliases.contains(phrase) { s += 6 }
        if name == phrase { s += 5 } else if name.hasPrefix(phrase) { s += 2 }
        // Plural or singular, and close names (OpenNutriTracker's soft overlap).
        s += 3 * FoodSearch.score(phrase, item.name)
        if item.isUSDA { s += 1.5 }
        if item.source == "usda_fndds" { s += 0.5 }
        s -= Double(Self.words(item.name).count) * 0.15
        return s
    }

    private static func kind(of label: String) -> PortionMeasure.Kind {
        let l = label.lowercased()
        if l.contains("roti") || l.contains("chapati") || l.contains("paratha") { return .roti }
        if l.contains("katori") || l.contains("bowl") { return .katori }
        if l.contains("tbsp") || l.contains("tablespoon") { return .tbsp }
        if l.contains("tsp") || l.contains("teaspoon") { return .tsp }
        if l.contains("glass") { return .glass }
        if l.contains("cup") { return .cup }
        let pieceWords = ["piece", "slice", "medium", "small", "large", "each", "item", "idli", "dosa", "egg", "fruit", "biscuit", "cookie", "jumbo"]
        if pieceWords.contains(where: l.contains) { return .piece }
        return .serving
    }

    private static func title(_ kind: PortionMeasure.Kind, label: String) -> String {
        switch kind {
        case .roti: "Roti"
        case .katori: "Katori"
        case .tbsp: "Tbsp"
        case .tsp: "Tsp"
        case .glass: "Glass"
        case .cup: "Cup"
        case .piece: "Piece"
        default: "Serving"
        }
    }

    private static func kind(_ item: Item) -> FoodKind {
        let w = Set(words(item.name + " " + (item.category ?? "")))
        if !w.isDisjoint(with: ["chicken", "beef", "pork", "mutton", "lamb", "goat", "meat", "turkey", "ham", "bacon", "sausage"]) { return .meat }
        if !w.isDisjoint(with: ["fish", "shrimp", "prawn", "prawns", "crab", "tuna", "salmon", "sardine", "seafood", "mackerel"]) { return .fish }
        if !w.isDisjoint(with: ["egg", "eggs", "omelet", "omelette"]) { return .egg }
        if !w.isDisjoint(with: ["milk", "curd", "yogurt", "yoghurt", "cheese", "paneer", "ghee", "butter", "cream", "lassi", "dairy"]) { return .dairy }
        return .plant
    }

    private static func category(_ item: Item) -> FoodCategory {
        let w = Set(words(item.name + " " + (item.category ?? "")))
        switch kind(item) {
        case .meat, .fish, .egg: return .protein
        case .dairy: return .dairy
        case .plant: break
        }
        if !w.isDisjoint(with: ["dal", "lentil", "lentils", "beans", "chickpeas", "chole", "rajma", "legumes", "peas"]) { return .legume }
        if !w.isDisjoint(with: ["oil", "ghee", "fats"]) { return .fat }
        if !w.isDisjoint(with: ["nuts", "almonds", "cashews", "peanuts", "seeds", "walnuts"]) { return .nutSeed }
        if !w.isDisjoint(with: ["fruit", "fruits", "banana", "apple", "mango", "orange", "grapes", "papaya", "guava"]) { return .fruit }
        if !w.isDisjoint(with: ["vegetable", "vegetables", "spinach", "potato", "tomato", "onion", "cabbage", "salad"]) { return .vegetable }
        return .grain
    }

    private func query(_ sql: String, _ args: [String]) -> [Item] {
        lock.lock(); defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() { sqlite3_bind_text(stmt, Int32(i + 1), arg, -1, transient) }
        var out: [Item] = []
        func text(_ i: Int32) -> String? { sqlite3_column_text(stmt, i).map { String(cString: $0) } }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let fibre = sqlite3_column_type(stmt, 9) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 9)
            out.append(Item(id: sqlite3_column_int64(stmt, 0), source: text(1) ?? "", sourceID: text(2) ?? "",
                            name: text(3) ?? "", brand: text(4),
                            per100: Nutrients(kcal: sqlite3_column_double(stmt, 5), proteinG: sqlite3_column_double(stmt, 6),
                                              carbsG: sqlite3_column_double(stmt, 7), fatG: sqlite3_column_double(stmt, 8)),
                            fibre: fibre, isLiquid: sqlite3_column_int(stmt, 10) != 0, category: text(11), aliases: text(12) ?? ""))
        }
        return out
    }
}

extension FoodDatabase {
    /// An AI-read item as a "Describe it" database value, when the database clearly has it.
    func reviewMatch(_ itemName: String) -> MealDatabaseMatch? {
        guard let item = bestMatch(itemName) else { return nil }
        let unit = portionChoices(item).first?.grams ?? 100
        return MealDatabaseMatch(kind: .food(item.foodID), basis: item.displayName, sourceName: item.sourceLine,
                                 verified: item.isUSDA, fdcIds: item.isUSDA ? Int(item.sourceID).map { [$0] } ?? [] : [],
                                 per100g: item.per100, unitGrams: unit.rounded(),
                                 portions: Dictionary(portions(item).map { ($0.label, $0.grams) }, uniquingKeysWith: { a, _ in a }))
    }

    /// For FormCore's matchers (`MealReview`, the photo scan).
    static func match(_ itemName: String) -> MealDatabaseMatch? { shared?.reviewMatch(itemName) }
}

// MARK: - Pictures

extension FoodDatabase {
    /// A picture from the food's USDA category, for names the picture rules don't know.
    func art(forFoodID foodID: String) -> FoodArtCategory? {
        artLock.lock(); defer { artLock.unlock() }
        if let cached = artCache[foodID] { return cached }
        let found = item(foodID).flatMap { item -> FoodArtCategory? in
            switch item.category ?? "" {
            case "Fruits and Fruit Juices": .fruit
            case "Vegetables and Vegetable Products", "Other vegetables and combinations": .greens
            case "Legumes and Legume Products", "Beans, peas, legumes": .dal
            case "Nut and Seed Products", "Nuts and seeds": .nuts
            case "Finfish and Shellfish Products", "Fish", "Seafood mixed dishes": .fish
            case "Poultry Products", "Chicken, whole pieces", "Poultry mixed dishes": .chicken
            case "Dairy and Egg Products": .milk
            case "Eggs and omelets": .egg
            case "Sweets", "Desserts", "Cookies and brownies", "Cakes and pies", "Doughnuts, sweet rolls, pastries": .sweets
            case "Snacks": .snack
            case "Pizza": .pizza
            case "Rice mixed dishes", "Cereal Grains and Pasta": .rice
            case "Pasta mixed dishes, excludes macaroni and cheese": .pasta
            case "Yeast breads", "Baked Products": .sandwich
            case "Coffee": .coffee
            case "Breakfast Cereals": .oats
            case "Meat mixed dishes", "Beef Products", "Pork Products", "Lamb, Veal, and Game Products": .curry
            default: nil
            }
        }
        artCache[foodID] = .some(found)
        return found
    }
}

extension FoodArtCategory {
    /// The one picture for a food, the same on every screen: by its name, else (for a database
    /// food) by its category. nil shows the plain fork and knife.
    static func picture(name: String, foodID: String? = nil) -> FoodArtCategory? {
        category(name: name) ?? foodID.flatMap { FoodDatabase.shared?.art(forFoodID: $0) }
    }
}
