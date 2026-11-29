import Foundation

enum CoachPaths {
    static let messages = "/v1/coach/messages"
    /// GET lists memory (paged `{items, next_cursor}`); PATCH `{enabled}` turns memory on or off.
    static let memory = "/v1/coach/memory"

    static let proposals = "/v1/proposals"

    static func memoryItem(_ id: String) -> String { "/v1/coach/memory/\(component(id))" }
    static func accept(_ id: String) -> String { "/v1/proposals/\(component(id))/accept" }
    static func reject(_ id: String) -> String { "/v1/proposals/\(component(id))/reject" }

    /// IDs come from the server; encode them so one can never change the path.
    static func component(_ raw: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

/// Body of `POST /v1/coach/messages` (`CoachMessageIn`, strict: no other keys). The server
/// builds the model's context itself from what this iPhone synced with consent (profile,
/// daily summaries) and from coach memory, so no health data travels in the message.
struct CoachMessageRequest: Encodable, Sendable {
    var text: String
    var conversationID: String?
    var deep = false
    /// The Lite model (`OPENAI_CHEAP_MODEL` on the server).
    var lite = false

    enum CodingKeys: String, CodingKey { case text, conversationID = "conversation_id", deep, lite }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(conversationID, forKey: .conversationID)
        if deep { try c.encode(deep, forKey: .deep) }
        if lite { try c.encode(lite, forKey: .lite) }
    }

    func endpoint(idempotencyKey: String) throws -> Endpoint {
        var e = try Endpoint.json(.post, CoachPaths.messages, body: self, idempotencyKey: idempotencyKey)
        e.accept = "text/event-stream"
        e.timeout = 60 // idle time between streamed chunks
        return e
    }
}

struct MemoryUpdateRequest: Encodable, Sendable {
    var value: String
    var confirmed: Bool
}

struct MemorySettingsRequest: Encodable, Sendable {
    var enabled: Bool
}
