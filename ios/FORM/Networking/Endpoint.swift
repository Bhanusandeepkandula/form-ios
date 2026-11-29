import Foundation

/// One HTTP call to the FORM backend.
struct Endpoint: Sendable {
    enum Method: String, Sendable, Codable {
        case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
        /// RFC 9110 idempotent methods, safe to retry on transient failures.
        var isIdempotent: Bool { self != .post && self != .patch }
    }

    var method: Method
    var path: String
    var query: [URLQueryItem] = []
    var body: Data? = nil
    var contentType: String? = nil
    var accept = "application/json"
    /// Sent as `Idempotency-Key`. Generated once per user action and reused across retries
    /// and offline replays, so the server applies a mutation at most once.
    var idempotencyKey: String? = nil
    var requiresAuth = true
    var timeout: TimeInterval = 20

    /// Retries are allowed for idempotent methods and for mutations that carry an idempotency key.
    var isRetryable: Bool { method.isIdempotent || idempotencyKey != nil }

    static func get(_ path: String, query: [URLQueryItem] = []) -> Endpoint {
        Endpoint(method: .get, path: path, query: query)
    }

    static func json<Body: Encodable>(_ method: Method, _ path: String, body: Body,
                                      idempotencyKey: String? = UUID().uuidString) throws -> Endpoint {
        Endpoint(method: method, path: path, body: try JSONCoding.encoder().encode(body),
                 contentType: "application/json", idempotencyKey: idempotencyKey)
    }

    static func mutation(_ method: Method, _ path: String, idempotencyKey: String? = UUID().uuidString) -> Endpoint {
        Endpoint(method: method, path: path, idempotencyKey: idempotencyKey)
    }
}

/// Shared JSON settings. Models declare explicit snake_case `CodingKeys` instead of a key
/// strategy, so dictionary keys and nested free-form values are never rewritten.
enum JSONCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Double.self) { return Date(timeIntervalSince1970: seconds) }
            let raw = try container.decode(String.self)
            guard let date = parseDate(raw) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognised date \(raw)")
            }
            return date
        }
        return d
    }

    /// Accepts ISO 8601 with or without fractional seconds (Pydantic sends microseconds) and
    /// with `Z`, an offset, or no zone (treated as UTC).
    static func parseDate(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if let dot = s.firstIndex(of: ".") {
            var end = s.index(after: dot)
            while end < s.endIndex, s[end].isNumber { end = s.index(after: end) }
            s.removeSubrange(dot..<end)
        }
        let hasZone = s.hasSuffix("Z") || s.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil
        if !hasZone, s.contains("T") { s += "Z" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = s.contains("T") ? [.withInternetDateTime] : [.withFullDate]
        if !s.contains("T") { formatter.timeZone = .current } // a calendar day, shown as that local day
        return formatter.date(from: s)
    }
}

/// A free-form JSON value, used for proposal diffs (`from`/`to` can be numbers, strings,
/// lists or null) and for lenient decoding of SSE payloads.
enum JSONValue: Codable, Sendable, Equatable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value") }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return Format.number(n, decimals: n.rounded() == n ? 0 : 1)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var isNull: Bool { self == .null }

    /// Plain text for showing a value to the user. Missing is a dash, never zero.
    var displayText: String {
        switch self {
        case .null: return Format.missing
        case .string(let s): return s.isEmpty ? Format.missing : s
        case .number(let n): return Format.number(n, decimals: n.rounded() == n ? 0 : 1)
        case .bool(let b): return b ? "On" : "Off"
        case .array(let a): return a.isEmpty ? "None" : a.map(\.displayText).joined(separator: ", ")
        case .object(let o): return o.keys.sorted().map { "\($0) \(o[$0]?.displayText ?? Format.missing)" }.joined(separator: ", ")
        }
    }
}

/// Decodes and discards any body, for endpoints whose response the app does not need.
struct EmptyResponse: Decodable, Sendable {
    init() {}
    init(from decoder: any Decoder) throws {}
}
