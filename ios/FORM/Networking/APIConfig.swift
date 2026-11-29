import Foundation

/// Where the FORM backend lives. The release value comes from the Info.plist key
/// `FORMAPIBaseURL` (set per build configuration). Debug builds can override it with the
/// `FORMAPIBaseURLOverride` user default, which a launch argument also sets:
/// `-FORMAPIBaseURLOverride http://localhost:8000`.
///
/// The OpenAI key never reaches the app. The app only talks to this backend.
struct APIConfig: Sendable, Equatable {
    let baseURL: URL

    static let infoPlistKey = "FORMAPIBaseURL"
    static let debugOverrideKey = "FORMAPIBaseURLOverride"

    /// nil when no backend is configured for this build. The coach then shows its offline fallback.
    static func resolve(bundle: Bundle = .main, defaults: UserDefaults = .standard) -> APIConfig? {
        #if DEBUG
        if let override = defaults.string(forKey: debugOverrideKey), let config = make(override, allowInsecureLocal: true) {
            return config
        }
        #endif
        guard let raw = bundle.object(forInfoDictionaryKey: infoPlistKey) as? String else { return nil }
        #if DEBUG
        return make(raw, allowInsecureLocal: true)
        #else
        return make(raw, allowInsecureLocal: false)
        #endif
    }

    /// Only HTTPS is accepted, except plain HTTP to this Mac or simulator in debug builds.
    static func make(_ raw: String, allowInsecureLocal: Bool) -> APIConfig? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$("),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased()
        else { return nil }
        let isLocal = host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local")
        switch scheme {
        case "https": break
        case "http" where allowInsecureLocal && isLocal: break
        default: return nil
        }
        // Normalise: no trailing slash, so paths like "/v1/coach/messages" join cleanly.
        var string = url.absoluteString
        while string.hasSuffix("/") { string.removeLast() }
        guard let normalized = URL(string: string) else { return nil }
        return APIConfig(baseURL: normalized)
    }

    func url(for path: String, query: [URLQueryItem] = []) -> URL? {
        let joined = baseURL.absoluteString + (path.hasPrefix("/") ? path : "/" + path)
        guard var components = URLComponents(string: joined) else { return nil }
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }
}

/// Backend features the app depends on that the current server does not offer yet. Flip a
/// flag when the backend ships the feature; the client code path is already written.
enum BackendCapabilities {
    /// The server exchanges Apple's authorization code at sign-in and calls Apple's
    /// `/auth/revoke` on account deletion (TN3194). Until then the app does not send the code
    /// (the sign-in body is strict) and deletion skips the Apple re-confirmation step.
    static let appleTokenRevocation = false
}
