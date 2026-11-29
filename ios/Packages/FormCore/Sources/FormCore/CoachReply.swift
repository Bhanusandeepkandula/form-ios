import Foundation

// The coach's structured reply (schema version 1), shared by FORM's server and the on-device
// chat. The model streams its text, then calls the display-only `show_blocks` function once;
// its arguments are the blocks the app draws as native cards. prompts/coach_reply.schema.json
// is the source of truth; `CoachReplySchema.json` is a copy a FormCore test keeps identical.
// Decoding is defensive: an unknown or malformed block is skipped, never fatal.

public enum CoachReplySchema {
    public static let version = 1
    public static let toolName = "show_blocks"

    /// prompts/coach_reply.schema.json, compact.
    public static let json = #"""
{"name":"show_blocks","version":1,"description":"Show native cards under your reply: numbers, charts, meals, recipes, a plan, quick replies, buttons, warnings, next questions. Call it at most once, after your text. Only use numbers that are in the app data or tool results.","parameters":{"type":"object","properties":{"blocks":{"type":"array","items":{"anyOf":[{"type":"object","properties":{"type":{"type":"string","enum":["text"]},"markdown":{"type":"string","description":"Short Markdown: bold and bullet lists only"}},"required":["type","markdown"],"additionalProperties":false,"description":"A short paragraph."},{"type":"object","properties":{"type":{"type":"string","enum":["metric"]},"title":{"type":"string","description":"What it is, for example Steps today"},"value":{"type":["number","null"],"description":"The number from app data, null when missing"},"unit":{"type":["string","null"],"description":"steps, ml, kcal, g, min, h, kg"},"goal":{"type":["number","null"],"description":"Goal from app data, or null"},"caption":{"type":["string","null"],"description":"One short line of context"},"provenance":{"type":"string","enum":["measured","estimated","planned","projected","missing"]},"pastel":{"type":"string","enum":["lemon","pistachio","mint","blush","lilac","sky","peach"]}},"required":["type","title","value","unit","goal","caption","provenance","pastel"],"additionalProperties":false,"description":"One number on a pastel card."},{"type":"object","properties":{"type":{"type":"string","enum":["chart"]},"title":{"type":"string"},"kind":{"type":"string","enum":["bar","line"]},"unit":{"type":"string"},"points":{"type":"array","items":{"type":"object","properties":{"label":{"type":"string","description":"Short label, for example Mon or 24 Nov"},"value":{"type":["number","null"],"description":"null when that day has no data"}},"required":["label","value"],"additionalProperties":false},"maxItems":31},"goal":{"type":["number","null"]},"caption":{"type":["string","null"]},"provenance":{"type":"string","enum":["measured","estimated","planned","projected","missing"]}},"required":["type","title","kind","unit","points","goal","caption","provenance"],"additionalProperties":false,"description":"A small chart of daily values from app data."},{"type":"object","properties":{"type":{"type":"string","enum":["meal"]},"title":{"type":"string","description":"Meal name"},"items":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"food_key":{"type":["string","null"],"enum":["roti","chicken","egg","dosa","dal","fish","rice","curry","oats","idli","snack","greens","curd","sambar","upma","poha","paratha","biryani","paneer","chole","rajma","khichdi","pongal","vada","chapati-curry","salad","fruit","banana","apple","milk","chai","coffee","smoothie","yogurt-bowl","sandwich","pasta","pizza","burger","noodles","soup","sweets","nuts","protein-shake",null],"description":"Illustration key, or null"},"grams_low":{"type":"number"},"grams_high":{"type":"number"},"kcal_low":{"type":["number","null"]},"kcal_high":{"type":["number","null"]}},"required":["name","food_key","grams_low","grams_high","kcal_low","kcal_high"],"additionalProperties":false},"maxItems":12},"kcal_low":{"type":"number"},"kcal_high":{"type":"number"},"protein_g":{"type":["number","null"]},"carbs_g":{"type":["number","null"]},"fat_g":{"type":["number","null"]},"confidence":{"type":"number","description":"0 to 1"},"questions":{"type":"array","items":{"type":"string"},"maxItems":3,"description":"What to check before logging"}},"required":["type","title","items","kcal_low","kcal_high","protein_g","carbs_g","fat_g","confidence","questions"],"additionalProperties":false,"description":"A meal estimate the person reviews before logging."},{"type":"object","properties":{"type":{"type":"string","enum":["plan"]},"title":{"type":"string"},"steps":{"type":"array","items":{"type":"object","properties":{"title":{"type":"string"},"detail":{"type":["string","null"]}},"required":["title","detail"],"additionalProperties":false},"maxItems":8}},"required":["type","title","steps"],"additionalProperties":false,"description":"A short ordered plan. Advice only."},{"type":"object","properties":{"type":{"type":"string","enum":["choices"]},"prompt":{"type":["string","null"],"description":"The one question you are asking"},"options":{"type":"array","items":{"type":"object","properties":{"label":{"type":"string","description":"Two to five words"},"reply":{"type":"string","description":"What the person sends if they tap it"}},"required":["label","reply"],"additionalProperties":false},"maxItems":4}},"required":["type","prompt","options"],"additionalProperties":false,"description":"Quick replies for the one question you asked."},{"type":"object","properties":{"type":{"type":"string","enum":["action"]},"kind":{"type":"string","enum":["log_water","log_meal","start_walk","open_tracker","set_goal"]},"title":{"type":"string","description":"Button label"},"tracker":{"type":["string","null"],"enum":["steps","water","food","exercise","sleep",null]},"amount":{"type":["number","null"],"description":"ml for log_water, steps for start_walk, the goal for set_goal"}},"required":["type","kind","title","tracker","amount"],"additionalProperties":false,"description":"A button the person can tap. The app always asks them to confirm."},{"type":"object","properties":{"type":{"type":"string","enum":["warning"]},"text":{"type":"string"},"urgent":{"type":"boolean"}},"required":["type","text","urgent"],"additionalProperties":false,"description":"A safety note. urgent is true only for emergency symptoms."},{"type":"object","properties":{"type":{"type":"string","enum":["follow_ups"]},"items":{"type":"array","items":{"type":"string","description":"A next question the person might ask"},"maxItems":3}},"required":["type","items"],"additionalProperties":false,"description":"Up to three next questions."},{"type":"object","properties":{"type":{"type":"string","enum":["recipe"]},"name":{"type":"string","description":"Dish name in sentence case"},"cuisine":{"type":"string","description":"For example South Indian, Punjabi, Mediterranean"},"meal_type":{"type":"string","enum":["breakfast","lunch","dinner","snack"]},"summary":{"type":"string","description":"One short line about the dish"},"servings":{"type":"integer","description":"1 to 8"},"ingredients":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"amount":{"type":["number","null"],"description":"For all servings, null for to taste"},"unit":{"type":["string","null"],"description":"g, ml, tsp, tbsp, cup or piece"}},"required":["name","amount","unit"],"additionalProperties":false},"maxItems":20},"steps":{"type":"array","items":{"type":"string"},"maxItems":12},"cook_minutes":{"type":"integer","description":"Total minutes, prep included"},"kcal":{"type":"number","description":"Per serving, an estimate"},"protein_g":{"type":"number","description":"Per serving"},"carbs_g":{"type":"number","description":"Per serving"},"fat_g":{"type":"number","description":"Per serving"},"food_key":{"type":["string","null"],"enum":["roti","chicken","egg","dosa","dal","fish","rice","curry","oats","idli","snack","greens","curd","sambar","upma","poha","paratha","biryani","paneer","chole","rajma","khichdi","pongal","vada","chapati-curry","salad","fruit","banana","apple","milk","chai","coffee","smoothie","yogurt-bowl","sandwich","pasta","pizza","burger","noodles","soup","sweets","nuts","protein-shake",null],"description":"Closest illustration key, or null"}},"required":["type","name","cuisine","meal_type","summary","servings","ingredients","steps","cook_minutes","kcal","protein_g","carbs_g","fat_g","food_key"],"additionalProperties":false,"description":"A complete recipe the person can save to their recipe book. Nutrition per serving, an estimate."}]},"maxItems":8}},"required":["blocks"],"additionalProperties":false}}
"""#

    /// The Responses API function tool (strict), built from `json`.
    public static func tool() -> [String: Any] {
        guard let root = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return [:] }
        return ["type": "function", "name": toolName, "description": root["description"] ?? "",
                "parameters": root["parameters"] ?? [:], "strict": true]
    }
}

/// Food illustrations (`Food/<key>` in the asset catalog, V4_BRIEF §4.5). A meal block names
/// one per item; scan results get one by matching the food's name.
public enum CoachFoodArt {
    /// The Food/ asset names, one per `FoodArtCategory`.
    public static let keys: [String] = FoodArtCategory.allCases.map(\.rawValue)

    /// Words that point at an illustration when the key itself isn't in the name.
    static let synonyms: [(String, String)] = [
        ("omelette", "egg"), ("omelet", "egg"), ("chapati", "roti"), ("phulka", "roti"), ("naan", "roti"),
        ("lentil", "dal"), ("salmon", "fish"), ("tuna", "fish"), ("prawn", "fish"), ("porridge", "oats"),
        ("oatmeal", "oats"), ("yoghurt", "curd"), ("dahi", "curd"), ("raita", "curd"), ("spinach", "greens"),
        ("sabzi", "greens"), ("vegetable", "greens"), ("broccoli", "greens"), ("tea", "chai"), ("latte", "coffee"),
        ("shake", "protein-shake"), ("whey", "protein-shake"), ("dessert", "sweets"), ("cake", "sweets"),
        ("laddu", "sweets"), ("almond", "nuts"), ("peanut", "nuts"), ("cashew", "nuts"), ("walnut", "nuts"),
        ("chickpea", "chole"), ("kidney bean", "rajma"), ("ramen", "noodles"), ("spaghetti", "pasta"),
        ("toast", "sandwich"), ("wrap", "sandwich"), ("pulao", "biryani"), ("berries", "fruit"), ("mango", "fruit"),
        ("orange", "fruit"), ("papaya", "fruit"), ("biscuit", "snack"), ("chips", "snack"), ("samosa", "snack"),
    ]

    /// The illustration for a food name, or nil. Longest key first, so "chapati-curry" beats "curry".
    /// Matches at word starts, so "steak" never reads as "tea".
    public static func match(_ name: String) -> String? {
        let words = name.lowercased().map { $0.isLetter ? $0 : " " }
        let padded = " " + String(words) + " "
        func has(_ term: String) -> Bool { padded.contains(" " + term.replacingOccurrences(of: "-", with: " ")) }
        if let key = keys.sorted(by: { $0.count > $1.count }).first(where: has) { return key }
        return synonyms.first { has($0.0) }?.1
    }
}

// MARK: - Blocks

/// One card in a coach reply. `proposal` only ever comes from FORM's server (the model cannot
/// make one up); everything else comes from `show_blocks`.
public enum CoachBlock: Sendable, Equatable, Codable {
    case text(String)
    case metric(Metric)
    case chart(Chart)
    case meal(Meal)
    case plan(Plan)
    case choices(Choices)
    case action(Action)
    case proposal(id: String)
    case warning(Warning)
    case followUps([String])
    /// A complete recipe the person can save to their recipe book (`RecipeDraft`).
    case recipe(RecipeDraft)

    public struct Metric: Sendable, Equatable, Codable {
        public var title: String
        public var value: Double?
        public var unit: String?
        public var goal: Double?
        public var caption: String?
        public var provenance: Provenance?
        /// lemon, pistachio, mint, blush, lilac, sky or peach.
        public var pastel: String?

        public init(title: String, value: Double?, unit: String? = nil, goal: Double? = nil, caption: String? = nil,
                    provenance: Provenance? = nil, pastel: String? = nil) {
            self.title = title; self.value = value; self.unit = unit; self.goal = goal; self.caption = caption
            self.provenance = provenance; self.pastel = pastel
        }
    }

    public struct Chart: Sendable, Equatable, Codable {
        public struct Point: Sendable, Equatable, Codable {
            public var label: String
            public var value: Double?
            public init(label: String, value: Double?) { self.label = label; self.value = value }
        }
        public enum Kind: String, Sendable, Codable { case bar, line }
        public var title: String
        public var kind: Kind?
        public var unit: String?
        public var points: [Point]
        public var goal: Double?
        public var caption: String?
        public var provenance: Provenance?

        public init(title: String, kind: Kind? = .bar, unit: String? = nil, points: [Point], goal: Double? = nil,
                    caption: String? = nil, provenance: Provenance? = nil) {
            self.title = title; self.kind = kind; self.unit = unit; self.points = points; self.goal = goal
            self.caption = caption; self.provenance = provenance
        }
    }

    public struct Meal: Sendable, Equatable, Codable {
        public struct Item: Sendable, Equatable, Codable {
            public var name: String
            public var foodKey: String?
            public var gramsLow: Double
            public var gramsHigh: Double
            /// nil when this food has no energy estimate (never shown as zero).
            public var kcalLow: Double?
            public var kcalHigh: Double?
            enum CodingKeys: String, CodingKey {
                case name, foodKey = "food_key", gramsLow = "grams_low", gramsHigh = "grams_high", kcalLow = "kcal_low", kcalHigh = "kcal_high"
            }
            public init(name: String, foodKey: String?, gramsLow: Double, gramsHigh: Double, kcalLow: Double? = nil, kcalHigh: Double? = nil) {
                self.name = name; self.foodKey = foodKey; self.gramsLow = gramsLow; self.gramsHigh = gramsHigh
                self.kcalLow = kcalLow; self.kcalHigh = kcalHigh
            }
        }
        public var title: String
        public var items: [Item]
        public var kcalLow: Double
        public var kcalHigh: Double
        public var proteinG: Double?
        public var carbsG: Double?
        public var fatG: Double?
        /// 0 to 1.
        public var confidence: Double?
        public var questions: [String]?

        enum CodingKeys: String, CodingKey {
            case title, items, kcalLow = "kcal_low", kcalHigh = "kcal_high", proteinG = "protein_g", carbsG = "carbs_g"
            case fatG = "fat_g", confidence, questions
        }

        public init(title: String, items: [Item], kcalLow: Double, kcalHigh: Double, proteinG: Double? = nil, carbsG: Double? = nil,
                    fatG: Double? = nil, confidence: Double? = nil, questions: [String]? = nil) {
            self.title = title; self.items = items; self.kcalLow = kcalLow; self.kcalHigh = kcalHigh; self.proteinG = proteinG
            self.carbsG = carbsG; self.fatG = fatG; self.confidence = confidence; self.questions = questions
        }

        /// The illustration for the meal: the first item that has one.
        public var artKey: String? {
            items.lazy.compactMap { $0.foodKey.flatMap { CoachFoodArt.keys.contains($0) ? $0 : nil } ?? CoachFoodArt.match($0.name) }.first
        }
    }

    public struct Plan: Sendable, Equatable, Codable {
        public struct Step: Sendable, Equatable, Codable {
            public var title: String
            public var detail: String?
            public init(title: String, detail: String? = nil) { self.title = title; self.detail = detail }
        }
        public var title: String
        public var steps: [Step]
        public init(title: String, steps: [Step]) { self.title = title; self.steps = steps }
    }

    public struct Choices: Sendable, Equatable, Codable {
        public struct Option: Sendable, Equatable, Codable {
            public var label: String
            public var reply: String
            public init(label: String, reply: String) { self.label = label; self.reply = reply }
        }
        public var prompt: String?
        public var options: [Option]
        public init(prompt: String?, options: [Option]) { self.prompt = prompt; self.options = options }
    }

    public struct Action: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable, CaseIterable { case logWater = "log_water", logMeal = "log_meal", startWalk = "start_walk", openTracker = "open_tracker", setGoal = "set_goal" }
        public var kind: Kind
        public var title: String
        /// steps, water, food, exercise or sleep.
        public var tracker: String?
        /// ml for log_water, steps for start_walk, the goal for set_goal.
        public var amount: Double?
        public init(kind: Kind, title: String, tracker: String? = nil, amount: Double? = nil) {
            self.kind = kind; self.title = title; self.tracker = tracker; self.amount = amount
        }
    }

    public struct Warning: Sendable, Equatable, Codable {
        public var text: String
        public var urgent: Bool?
        public init(text: String, urgent: Bool = false) { self.text = text; self.urgent = urgent }
    }

    enum TypeKey: String, CodingKey { case type, markdown, items, proposalID = "proposal_id" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: TypeKey.self)
        switch try c.decode(String.self, forKey: .type) {
        case "text": self = .text(try c.decode(String.self, forKey: .markdown))
        case "metric": self = .metric(try Metric(from: decoder))
        case "chart": self = .chart(try Chart(from: decoder))
        case "meal": self = .meal(try Meal(from: decoder))
        case "plan": self = .plan(try Plan(from: decoder))
        case "choices": self = .choices(try Choices(from: decoder))
        case "action": self = .action(try Action(from: decoder))
        case "proposal": self = .proposal(id: try c.decode(String.self, forKey: .proposalID))
        case "warning": self = .warning(try Warning(from: decoder))
        case "follow_ups": self = .followUps(try c.decode([String].self, forKey: .items))
        case "recipe": self = .recipe(try RecipeDraft(from: decoder))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown block \(other)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: TypeKey.self)
        try c.encode(typeName, forKey: .type)
        switch self {
        case .text(let markdown): try c.encode(markdown, forKey: .markdown)
        case .metric(let v): try v.encode(to: encoder)
        case .chart(let v): try v.encode(to: encoder)
        case .meal(let v): try v.encode(to: encoder)
        case .plan(let v): try v.encode(to: encoder)
        case .choices(let v): try v.encode(to: encoder)
        case .action(let v): try v.encode(to: encoder)
        case .proposal(let id): try c.encode(id, forKey: .proposalID)
        case .warning(let v): try v.encode(to: encoder)
        case .followUps(let items): try c.encode(items, forKey: .items)
        case .recipe(let v): try v.encode(to: encoder)
        }
    }

    public var typeName: String {
        switch self {
        case .text: "text"
        case .metric: "metric"
        case .chart: "chart"
        case .meal: "meal"
        case .plan: "plan"
        case .choices: "choices"
        case .action: "action"
        case .proposal: "proposal"
        case .warning: "warning"
        case .followUps: "follow_ups"
        case .recipe: "recipe"
        }
    }

    /// Lenient list decoding: unknown types and malformed blocks are dropped, and so are
    /// values the app could never draw honestly (non-finite numbers, empty lists).
    public static func list(from data: Data) -> [CoachBlock] {
        struct Lossy: Decodable {
            let block: CoachBlock?
            init(from decoder: any Decoder) throws { block = try? CoachBlock(from: decoder) }
        }
        struct Root: Decodable { let blocks: [Lossy] }
        let decoder = JSONDecoder()
        let lossy = (try? decoder.decode(Root.self, from: data).blocks) ?? (try? decoder.decode([Lossy].self, from: data)) ?? []
        return lossy.compactMap(\.block).compactMap { $0.sanitized }.prefix(12).map { $0 }
    }

    /// `show_blocks` arguments (a JSON string) as blocks.
    public static func list(fromArguments arguments: String) -> [CoachBlock] { list(from: Data(arguments.utf8)) }

    var sanitized: CoachBlock? {
        func finite(_ v: Double?) -> Double? { v.flatMap { $0.isFinite ? $0 : nil } }
        switch self {
        case .text(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
        case .metric(var m):
            m.value = finite(m.value); m.goal = finite(m.goal)
            return .metric(m)
        case .chart(var c):
            c.points = c.points.prefix(31).map { .init(label: $0.label, value: finite($0.value)) }
            c.goal = finite(c.goal)
            return c.points.contains { $0.value != nil } ? .chart(c) : nil
        case .meal(var m):
            guard m.kcalLow.isFinite, m.kcalHigh.isFinite, m.kcalHigh >= 0 else { return nil }
            if m.kcalLow > m.kcalHigh { swap(&m.kcalLow, &m.kcalHigh) }
            m.items = m.items.filter { $0.gramsLow.isFinite && $0.gramsHigh.isFinite }.prefix(12).map { $0 }
            m.confidence = finite(m.confidence).map { min(1, max(0, $0)) }
            return .meal(m)
        case .plan(let p): return p.steps.isEmpty ? nil : self
        case .choices(var c):
            c.options = Array(c.options.filter { !$0.reply.isEmpty }.prefix(4))
            return c.options.isEmpty ? nil : .choices(c)
        case .action(var a):
            a.amount = finite(a.amount)
            return .action(a)
        case .followUps(let items):
            let kept = Array(items.filter { !$0.isEmpty }.prefix(3))
            return kept.isEmpty ? nil : .followUps(kept)
        case .recipe(let r): return r.sanitized.map { .recipe($0) }
        case .proposal, .warning: return self
        }
    }
}

extension CoachBlock {
    /// A short plain echo of the cards, added to the assistant turn in the next request's
    /// history so the model remembers what it showed (its question, the meal it estimated).
    public static func transcript(_ blocks: [CoachBlock]) -> String {
        func n(_ v: Double?) -> String { v.map { CoachContext.num($0, $0.rounded() == $0 ? 0 : 1) } ?? "-" }
        return blocks.compactMap { block -> String? in
            switch block {
            case .text: return nil
            case .metric(let m): return "[card] \(m.title): \(n(m.value)) \(m.unit ?? "")".trimmingCharacters(in: .whitespaces)
            case .chart(let c): return "[chart] \(c.title), \(c.points.count) days"
            case .meal(let m): return "[meal] \(m.title), \(n(m.kcalLow))-\(n(m.kcalHigh)) kcal, not logged yet"
            case .plan(let p): return "[plan] \(p.title): " + p.steps.map(\.title).joined(separator: "; ")
            case .choices(let c): return "[question] \(c.prompt ?? "") options: " + c.options.map(\.label).joined(separator: " | ")
            case .action(let a): return "[button] \(a.title)"
            case .proposal: return "[proposal card]"
            case .warning(let w): return "[warning] \(w.text)"
            case .followUps: return nil
            case .recipe(let r): return "[recipe] \(r.name), \(n(r.kcal)) kcal a serving, not saved yet"
            }
        }.joined(separator: "\n")
    }
}
