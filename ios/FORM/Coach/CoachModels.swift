import Foundation
import FormCore

// Wire and view models for the coach, matching backend/app/schemas/api.py
// (ProposalOut, MemoryOut, CoachEvent names in app/ai/coach.py). Decoders are lenient so a
// small server change degrades a field instead of failing the whole reply.

/// One field of a proposed change. `from` is what the server believed the value was when it
/// made the proposal; the server re-checks the plan revision on accept.
struct ProposalChange: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Dotted path in the plan document, for example `days.2026-11-30.lunch`.
    var field: String
    var from: JSONValue?
    var to: JSONValue?

    var id: String { field }

    enum CodingKeys: String, CodingKey { case field, path, from, to, previous, new }

    init(field: String, from: JSONValue?, to: JSONValue?) {
        self.field = field; self.from = from; self.to = to
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = (try? c.decode(String.self, forKey: .path)) ?? (try? c.decode(String.self, forKey: .field)) ?? "change"
        from = (try? c.decodeIfPresent(JSONValue.self, forKey: .previous)) ?? (try? c.decodeIfPresent(JSONValue.self, forKey: .from))
        to = (try? c.decodeIfPresent(JSONValue.self, forKey: .new)) ?? (try? c.decodeIfPresent(JSONValue.self, forKey: .to))
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(field, forKey: .path)
        try c.encodeIfPresent(from, forKey: .previous)
        try c.encodeIfPresent(to, forKey: .new)
    }

    /// Sentence-case label for a field key or plan path.
    var label: String { Self.label(for: field) }

    static func label(for field: String) -> String {
        let known: [String: String] = [
            "weight_kg": "Weight", "height_cm": "Height", "age_years": "Age", "activity": "Activity",
            "weekly_budget_usd": "Weekly grocery budget", "milestone_percent": "First milestone",
            "bedtime_minutes": "Bedtime", "wake_minutes": "Wake time", "diet": "Diet",
            "allergies": "Allergies", "cuisines": "Cuisines", "waist_cm": "Waist",
            "calories": "Calories", "protein_g": "Protein", "meal": "Meal", "workout": "Workout",
            "sets": "Sets", "reps": "Reps", "duration_minutes": "Duration", "day": "Day",
            "breakfast": "Breakfast", "lunch": "Lunch", "dinner": "Dinner", "snack": "Snack",
        ]
        if let label = known[field] { return label }
        // Plan paths: drop container words, show dates as "Mon 30 Nov", keep the rest readable.
        let containers: Set<String> = ["days", "items", "data", "sessions", "meals", "plan", "profile"]
        let parts = field.split(separator: ".").map(String.init).filter { !containers.contains($0) }
        let words = parts.map { part -> String in
            if let date = JSONCoding.parseDate(part), part.count == 10 {
                return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
            return known[part]?.lowercased() ?? part.replacingOccurrences(of: "_", with: " ")
        }
        let joined = words.isEmpty ? field : words.joined(separator: ", ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }
}

struct Proposal: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var kind: String
    /// meal_plan, workout_plan, schedule, pantry or grocery.
    var planKind: String?
    var summary: String
    var reason: String?
    var confidence: String?
    var warnings: [String]
    var changes: [ProposalChange]
    var expiresAt: Date?
    /// Server status: pending, accepted, rejected, expired or stale.
    var serverStatus: String?
    var createdAt: Date?
    var decidedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, kind, planKind = "plan_kind", title, summary, reason, confidence, warnings, changes
        case expiresAt = "expires_at", status, createdAt = "created_at", decidedAt = "decided_at"
    }

    init(id: String, kind: String, planKind: String? = nil, summary: String, reason: String? = nil, confidence: String? = nil,
         warnings: [String] = [], changes: [ProposalChange], expiresAt: Date?, serverStatus: String? = nil) {
        self.id = id; self.kind = kind; self.planKind = planKind; self.summary = summary; self.reason = reason
        self.confidence = confidence; self.warnings = warnings; self.changes = changes; self.expiresAt = expiresAt
        self.serverStatus = serverStatus
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "plan"
        planKind = try? c.decodeIfPresent(String.self, forKey: .planKind)
        summary = (try? c.decode(String.self, forKey: .title)) ?? (try? c.decode(String.self, forKey: .summary)) ?? ""
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        confidence = try? c.decodeIfPresent(String.self, forKey: .confidence)
        warnings = (try? c.decode([String].self, forKey: .warnings)) ?? []
        changes = (try? c.decode([ProposalChange].self, forKey: .changes)) ?? []
        expiresAt = try? c.decodeIfPresent(Date.self, forKey: .expiresAt)
        serverStatus = try? c.decodeIfPresent(String.self, forKey: .status)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        decidedAt = try? c.decodeIfPresent(Date.self, forKey: .decidedAt)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(planKind, forKey: .planKind)
        try c.encode(summary, forKey: .title)
        try c.encodeIfPresent(reason, forKey: .reason)
        try c.encodeIfPresent(confidence, forKey: .confidence)
        try c.encode(warnings, forKey: .warnings)
        try c.encode(changes, forKey: .changes)
        try c.encodeIfPresent(expiresAt, forKey: .expiresAt)
        try c.encodeIfPresent(serverStatus, forKey: .status)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(decidedAt, forKey: .decidedAt)
    }

    func isExpired(now: Date = .now) -> Bool { expiresAt.map { $0 <= now } ?? false }

    var kindTitle: String {
        switch kind {
        case "profile": "Profile change"
        case "meal_replacement", "meal": "Meal swap"
        case "weekly_meal_plan", "meal_plan": "Meal plan"
        case "workout_adjustment", "workout": "Workout change"
        case "schedule_change", "schedule": "Schedule change"
        case "grocery_list": "Grocery list"
        case "reminder": "Reminder"
        case "targets", "plan": "Plan change"
        default: "Suggested change"
        }
    }

    var confidenceTitle: String? {
        switch confidence {
        case "low"?: "low confidence"
        case "moderate"?, "medium"?: "moderate confidence"
        case "high"?: "high confidence"
        default: nil
        }
    }
}

/// The plan document the server returns after an accept (`ProposalDecisionOut.plan`).
struct PlanDocument: Codable, Sendable, Equatable {
    var kind: String
    var revision: Int
    var data: JSONValue
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey { case kind, revision, data, updatedAt = "updated_at" }
}

/// `GET /v1/proposals` page. Malformed items are skipped rather than failing the list.
struct ProposalPage: Decodable, Sendable {
    var items: [Proposal]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decode([JSONValue].self, forKey: .items)) ?? []
        items = raw.compactMap { value in
            (try? JSONCoding.encoder().encode(value)).flatMap { try? JSONCoding.decoder().decode(Proposal.self, from: $0) }
        }
    }
}

/// `POST /v1/proposals/{id}/accept|reject` response.
struct ProposalDecisionResponse: Decodable, Sendable {
    var proposal: Proposal?
    var plan: PlanDocument?

    enum CodingKeys: String, CodingKey { case proposal, plan }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        proposal = try? c.decodeIfPresent(Proposal.self, forKey: .proposal)
        plan = try? c.decodeIfPresent(PlanDocument.self, forKey: .plan)
    }
}

/// A proposal as this iPhone saw it, with the user's decision. Kept for proposal history.
struct ProposalRecord: Codable, Sendable, Equatable, Identifiable {
    enum Status: String, Codable, Sendable {
        case pending, working, accepted, rejected, expired, failed
    }

    var proposal: Proposal
    var status: Status
    var receivedAt: Date
    var decidedAt: Date?
    /// What happened when applying, in one plain line.
    var note: String?
    /// Rejection waiting for the network.
    var isQueued = false

    var id: String { proposal.id }

    func effectiveStatus(now: Date = .now) -> Status {
        if status == .pending, proposal.isExpired(now: now) { return .expired }
        return status
    }
}

struct ChatMessage: Codable, Sendable, Equatable, Identifiable {
    var cards: [CoachBlock] { blocks ?? [] }
    /// Something to show: text, cards or a proposal.
    var hasContent: Bool { !text.isEmpty || !cards.isEmpty || !proposalIDs.isEmpty }

    enum Role: String, Codable, Sendable { case user, assistant }
    enum Status: String, Codable, Sendable { case streaming, complete, cancelled, failed }

    var id = UUID()
    var role: Role
    var text: String
    var status: Status = .complete
    var createdAt = Date.now
    var serverID: String?
    /// Friendly description of the tool the coach is using right now.
    var toolStatus: String?
    var proposalIDs: [String] = []
    /// Cards after the text (coach reply schema v1), proposals excluded (see `proposalIDs`).
    /// Optional so caches written before v4 still decode.
    var blocks: [CoachBlock]?
    /// The person sent a meal photo (the photo itself is never kept).
    var isPhoto: Bool?
    var errorMessage: String?
    /// The reply failed because FORM's server couldn't be reached (shows the offline numbers).
    var isConnectivityFailure: Bool?
    /// Urgent-care line shown under a user message that mentions emergency symptoms.
    var safetyNotice: String?
    /// Who wrote a reply: Apple's model on this iPhone, OpenAI, or a saved answer reused.
    var engine: Engine?

    enum Engine: String, Codable, Sendable { case onDevice, openAI, saved }
}

/// Events from `POST /v1/coach/messages` (text/event-stream). Server names: `conversation`,
/// `text.delta`, `tool.started`, `tool.completed`, `proposal.created`, `action.suggested`,
/// `message.completed`, `error`. The short names from the original brief are accepted too.
enum CoachStreamEvent: Sendable, Equatable {
    case conversation(id: String)
    case delta(String)
    case tool(name: String, finished: Bool)
    case proposal(Proposal)
    /// One card (`block` event). Text and proposal blocks never arrive this way.
    case block(CoachBlock)
    /// `cards` is the final reply's cards (text and proposals removed), nil when the server sent no reply.
    case done(messageID: String?, conversationID: String?, text: String?, cards: [CoachBlock]?)
    case error(code: String, message: String, retryable: Bool)
    case ignored

    static func decode(_ message: SSEMessage) -> CoachStreamEvent {
        let json = try? JSONCoding.decoder().decode(JSONValue.self, from: Data(message.data.utf8))
        var name = message.event
        if name == "message", let type = json?["type"]?.stringValue ?? json?["event"]?.stringValue { name = type }
        switch name {
        case "conversation":
            guard let id = json?["conversation_id"]?.stringValue else { return .ignored }
            return .conversation(id: id)
        case "text.delta", "delta":
            if let text = json?["text"]?.stringValue ?? json?["delta"]?.stringValue { return .delta(text) }
            return json == nil ? .delta(message.data) : .ignored
        case "tool.started", "tool.completed", "tool":
            let status = json?["status"]?.stringValue?.lowercased()
            let finished = name == "tool.completed" || ["done", "complete", "completed", "finished", "succeeded"].contains(status ?? "")
            return .tool(name: json?["name"]?.stringValue ?? "tool", finished: finished)
        case "proposal.created", "proposal":
            let payload = json?["proposal"] != nil ? json?["proposal"] : json
            guard let payload, let data = try? JSONCoding.encoder().encode(payload),
                  let proposal = try? JSONCoding.decoder().decode(Proposal.self, from: data) else { return .ignored }
            return .proposal(proposal)
        case "block":
            let value: JSONValue? = json?["block"]
            guard let block = value.flatMap(Self.blocks(from:))?.first else { return .ignored }
            return .block(block)
        case "message.completed", "done":
            let reply: JSONValue? = json?["reply"]
            let cards = reply.flatMap(Self.blocks(from:))?.filter(Self.isCard)
            return .done(messageID: json?["assistant_message_id"]?.stringValue ?? json?["message_id"]?.stringValue,
                         conversationID: json?["conversation_id"]?.stringValue,
                         text: json?["text"]?.stringValue, cards: cards)
        case "error":
            return .error(code: json?["code"]?.stringValue ?? "error",
                          message: json?["message"]?.stringValue ?? "The coach couldn't finish that reply.",
                          retryable: json?["retryable"]?.boolValue ?? true)
        default:
            return .ignored
        }
    }

    /// A reply object (`{blocks}`) or a single block, decoded leniently.
    private static func blocks(from value: JSONValue) -> [CoachBlock]? {
        guard let data = try? JSONCoding.encoder().encode(value) else { return nil }
        if value["blocks"] != nil { return CoachBlock.list(from: data) }
        return CoachBlock.list(from: Data("[".utf8) + data + Data("]".utf8))
    }

    static func isCard(_ block: CoachBlock) -> Bool {
        switch block {
        case .text, .proposal: false
        default: true
        }
    }

    /// Plain words for what the coach is doing. Unknown tools get a neutral line.
    static func toolDescription(_ name: String) -> String {
        switch name {
        case "get_user_profile": "Reading your profile"
        case "get_daily_summary": "Checking today's numbers"
        case "get_weekly_progress", "get_weight_trend", "get_tracker_history": "Looking at your trend"
        case "get_nutrition_targets": "Checking your targets"
        case "get_meal_plan", "propose_meal_replacement", "propose_weekly_meal_plan": "Working on meals"
        case "get_workout_plan", "propose_workout_adjustment": "Working on training"
        case "get_recovery_summary": "Checking recovery"
        case "calculate_recipe_nutrition": "Calculating nutrition"
        case "get_pantry_inventory", "get_grocery_budget", "create_grocery_list": "Checking groceries"
        default: "Working on it"
        }
    }
}

struct MemoryItem: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var category: String
    var value: String
    /// "user_stated" when you told FORM, "inferred" when the coach worked it out.
    var source: String?
    var confidence: Double?
    var confirmed: Bool?
    var createdAt: Date?
    var updatedAt: Date?
    var expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, category, value, source, confidence, confirmed
        case createdAt = "created_at", updatedAt = "updated_at", expiresAt = "expires_at"
    }

    init(id: String, category: String, value: String, source: String? = nil, confidence: Double? = nil,
         confirmed: Bool? = nil, createdAt: Date? = nil, updatedAt: Date? = nil, expiresAt: Date? = nil) {
        self.id = id; self.category = category; self.value = value; self.source = source; self.confidence = confidence
        self.confirmed = confirmed; self.createdAt = createdAt; self.updatedAt = updatedAt; self.expiresAt = expiresAt
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .id) { id = s } else { id = String(try c.decode(Int.self, forKey: .id)) }
        category = (try? c.decode(String.self, forKey: .category)) ?? "note"
        value = (try? c.decode(JSONValue.self, forKey: .value))?.displayText ?? ""
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        confidence = try? c.decodeIfPresent(Double.self, forKey: .confidence)
        confirmed = try? c.decodeIfPresent(Bool.self, forKey: .confirmed)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        expiresAt = try? c.decodeIfPresent(Date.self, forKey: .expiresAt)
    }

    /// Facts you confirmed versus things the coach inferred (brief section 12).
    var isInferred: Bool { confirmed != true && source != "user_stated" && source != "user" }

    var categoryTitle: String { ProposalChange.label(for: category) }
}

/// `GET /v1/coach/memory`. Accepts a bare array or an object with `items`/`memories` and an
/// optional `enabled` flag.
struct MemoryListResponse: Decodable, Sendable {
    var items: [MemoryItem]
    var enabled: Bool?

    enum CodingKeys: String, CodingKey { case items, memories, data, enabled }

    init(from decoder: any Decoder) throws {
        if let array = try? decoder.singleValueContainer().decode([MemoryItem].self) {
            items = array; enabled = nil; return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decode([MemoryItem].self, forKey: .items))
            ?? (try? c.decode([MemoryItem].self, forKey: .memories))
            ?? (try? c.decode([MemoryItem].self, forKey: .data)) ?? []
        enabled = try? c.decodeIfPresent(Bool.self, forKey: .enabled)
    }
}
