import Foundation

/// Every failure the networking layer can surface. Views show `userMessage`, never raw errors.
enum APIError: Error, Sendable, Equatable {
    /// No backend URL in this build.
    case notConfigured
    /// No network path (NWPathMonitor or URLError says so).
    case offline
    case timeout
    /// Not signed in, or the session could not be refreshed. The user must sign in again.
    case unauthorized
    case forbidden(code: String?, message: String?)
    case notFound
    /// Revision or state conflict, for example a proposal that changed or expired on the server.
    case conflict(code: String?, message: String?)
    case validation(message: String?)
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, code: String?, message: String?)
    case invalidResponse
    case decoding(String)
    case cancelled
    case transport(String)

    /// Worth retrying automatically for a request that is safe to repeat.
    var isTransient: Bool {
        switch self {
        case .timeout, .transport, .rateLimited: return true
        case .server(let status, _, _): return [502, 503, 504].contains(status)
        default: return false
        }
    }

    /// The backend is unreachable for reasons that are not the user's fault.
    var isConnectivity: Bool {
        switch self {
        case .offline, .timeout, .transport, .notConfigured: return true
        case .server(let status, _, _): return status >= 500
        default: return false
        }
    }

    var userMessage: String {
        switch self {
        case .notConfigured: return "The coach isn't connected in this build."
        case .offline: return "You're offline. Your logs are saved on this iPhone."
        case .timeout: return "The server took too long to answer. Try again."
        case .unauthorized: return "Please sign in again."
        case .forbidden(let code, let message):
            if code == "consent_required" { return "FORM's server hasn't got your AI sharing choice yet. Try again." }
            return message ?? "This isn't allowed for your account."
        case .notFound: return "That item no longer exists."
        case .conflict(_, let message): return message ?? "This changed since it was suggested."
        case .validation(let message): return message ?? "Some details weren't accepted."
        case .rateLimited(let after):
            if let after, after >= 60 { return "Too many requests. Try again in \(Int((after / 60).rounded(.up))) min." }
            return "Too many requests. Try again in a moment."
        case .server(_, let code, let message):
            if code == "ai_budget_exceeded" { return message ?? "This month's AI budget is used up. Logging and your plan still work." }
            if code == "ai_unavailable" { return "The coach is unavailable right now. Logging and your plan still work." }
            return "The server had a problem. Try again soon."
        case .invalidResponse, .decoding: return "The server sent something unexpected."
        case .cancelled: return "Stopped."
        case .transport: return "Couldn't reach the server."
        }
    }

    static func from(_ error: any Error) -> APIError {
        if let api = error as? APIError { return api }
        if error is CancellationError { return .cancelled }
        if let url = error as? URLError {
            switch url.code {
            case .cancelled: return .cancelled
            case .timedOut: return .timeout
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .transport(url.code.rawValue.description)
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot, .clientCertificateRejected, .secureConnectionFailed:
                return .transport("tls")
            default:
                return .transport(url.code.rawValue.description)
            }
        }
        if error is DecodingError { return .decoding(String(describing: error).prefix(200).description) }
        return .transport("unknown")
    }

    /// Maps an HTTP status and the backend's standard error body to a typed error.
    static func from(status: Int, body: Data, retryAfter: String?) -> APIError {
        let parsed = ErrorBody.parse(body)
        switch status {
        case 400, 422: return .validation(message: parsed.message)
        case 401: return .unauthorized
        case 403: return .forbidden(code: parsed.code, message: parsed.message)
        case 404: return .notFound
        case 409, 410, 412: return .conflict(code: parsed.code, message: parsed.message)
        case 429:
            // The monthly AI spending cap is not a short rate limit: don't retry it.
            if parsed.code == "ai_budget_exceeded" { return .server(status: 429, code: parsed.code, message: parsed.message) }
            return .rateLimited(retryAfter: retryAfter.flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) })
        default: return .server(status: status, code: parsed.code, message: parsed.message)
        }
    }
}

/// Reads the backend's error envelope. Accepts `{"error":{"code","message"}}`, `{"code","message"}`
/// and FastAPI's default `{"detail": "..."}` so the app degrades gracefully if the shape changes.
struct ErrorBody: Sendable {
    var code: String?
    var message: String?

    static func parse(_ data: Data) -> ErrorBody {
        guard !data.isEmpty, let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return ErrorBody() }
        let envelope = value["error"]?.objectValue != nil ? value["error"] : value
        let code = envelope?["code"]?.stringValue
        var message = envelope?["message"]?.stringValue
        if message == nil, let detail = value["detail"] {
            message = detail.stringValue ?? detail.arrayValue?.first?["msg"]?.stringValue
        }
        // Server messages are shown to the user only if short and plain.
        if let m = message, m.count > 160 { message = nil }
        return ErrorBody(code: code, message: message)
    }
}
