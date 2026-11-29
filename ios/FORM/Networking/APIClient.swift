import Foundation
import Security

/// The only door to the FORM backend. Adds the bearer token, refreshes it once when it expires
/// (single flight, so parallel requests share one refresh), retries safe requests with
/// exponential backoff and jitter, and maps every failure to `APIError`.
///
/// Never logs bodies, tokens or health data.
actor APIClient {
    nonisolated let config: APIConfig?
    nonisolated let session: URLSession
    private let tokens: TokenStore
    private var cached: AuthTokens?
    private var refreshTask: Task<AuthTokens, any Error>?

    var maxAttempts = 3

    init(config: APIConfig? = APIConfig.resolve(), tokens: TokenStore = TokenStore(), session: URLSession? = nil) {
        self.config = config
        self.tokens = tokens
        self.cached = tokens.load()
        self.session = session ?? APIClient.makeSession()
    }

    static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30      // idle time between bytes
        c.timeoutIntervalForResource = 180    // whole request, including a long coach reply
        c.waitsForConnectivity = false        // fail fast; the offline queue handles retries
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil                      // never write health data to the HTTP cache
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.httpAdditionalHeaders = ["User-Agent": "FORM-iOS"]
        return URLSession(configuration: c)
    }

    nonisolated var isConfigured: Bool { config != nil }

    // MARK: Session state

    var hasSession: Bool { cached != nil }
    var currentTokens: AuthTokens? { cached }

    func store(_ new: AuthTokens) throws {
        try tokens.save(new)
        cached = new
    }

    func clearSession() {
        refreshTask?.cancel()
        refreshTask = nil
        cached = nil
        tokens.clearSession()
    }

    // MARK: Requests

    /// Sends a request and decodes a JSON response.
    func send<Response: Decodable & Sendable>(_ endpoint: Endpoint, as type: Response.Type = Response.self) async throws -> Response {
        let data = try await sendData(endpoint)
        do {
            return try JSONCoding.decoder().decode(Response.self, from: data.isEmpty ? Data("{}".utf8) : data)
        } catch {
            throw APIError.decoding(String(describing: type))
        }
    }

    /// Sends a request and discards the response body.
    func sendIgnoringResponse(_ endpoint: Endpoint) async throws {
        _ = try await sendData(endpoint)
    }

    /// Sends a request and returns the raw body (used by export, whose shape the app passes through).
    func sendData(_ endpoint: Endpoint) async throws -> Data {
        var attempt = 0
        var didRefresh = false
        while true {
            attempt += 1
            do {
                let request = try await makeRequest(endpoint)
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
                if http.statusCode == 401, endpoint.requiresAuth, !didRefresh {
                    didRefresh = true
                    _ = try await refreshedTokens(force: true)
                    attempt -= 1 // a refresh is not a retry
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw APIError.from(status: http.statusCode, body: data,
                                        retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
                }
                return data
            } catch {
                let mapped = APIError.from(error)
                if mapped == .unauthorized, endpoint.requiresAuth { clearSession() }
                guard endpoint.isRetryable, mapped.isTransient, attempt < maxAttempts, !Task.isCancelled else { throw mapped }
                try await Task.sleep(for: Self.backoff(attempt: attempt, error: mapped))
            }
        }
    }

    /// 0.5 s, 1 s, 2 s… with ±30 % jitter, capped at 8 s. Honours `Retry-After` up to 30 s.
    static func backoff(attempt: Int, error: APIError) -> Duration {
        if case .rateLimited(let after?) = error { return .seconds(min(after, 30)) }
        let base = min(8, 0.5 * pow(2, Double(attempt - 1)))
        let jitter = Double.random(in: 0.7...1.3)
        return .milliseconds(Int(base * jitter * 1000))
    }

    /// Builds the URLRequest, attaching a fresh bearer token when needed.
    func makeRequest(_ endpoint: Endpoint) async throws -> URLRequest {
        guard let config else { throw APIError.notConfigured }
        guard let url = config.url(for: endpoint.path, query: endpoint.query) else { throw APIError.invalidResponse }
        var request = URLRequest(url: url, timeoutInterval: endpoint.timeout)
        request.httpMethod = endpoint.method.rawValue
        request.httpBody = endpoint.body
        request.setValue(endpoint.accept, forHTTPHeaderField: "Accept")
        if let type = endpoint.contentType { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        if let key = endpoint.idempotencyKey { request.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Timezone")
        if endpoint.requiresAuth {
            let tokens = try await refreshedTokens(force: false)
            request.setValue("Bearer \(tokens.accessToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    // MARK: Token refresh (single flight)

    func refreshedTokens(force: Bool) async throws -> AuthTokens {
        guard let current = cached else { throw APIError.unauthorized }
        if !force, !current.isExpired() { return current }
        if let refreshTask { return try await refreshTask.value }
        guard let refreshToken = current.refreshToken else {
            clearSession()
            throw APIError.unauthorized
        }
        let method = current.method
        let task = Task<AuthTokens, any Error> { [session, config] in
            try await Self.performRefresh(refreshToken: refreshToken, method: method, session: session, config: config)
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let fresh = try await task.value
            try store(fresh)
            return fresh
        } catch {
            let mapped = APIError.from(error)
            // Only a definite rejection ends the session; a network blip keeps the old tokens.
            if case .unauthorized = mapped { clearSession() }
            if case .forbidden = mapped { clearSession() }
            if case .validation = mapped { clearSession() }
            throw mapped
        }
    }

    private static func performRefresh(refreshToken: String, method: String, session: URLSession, config: APIConfig?) async throws -> AuthTokens {
        guard let config, let url = config.url(for: AuthPaths.refresh) else { throw APIError.notConfigured }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONCoding.encoder().encode(RefreshRequest(refreshToken: refreshToken))
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.from(status: http.statusCode, body: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        }
        let decoded = try JSONCoding.decoder().decode(TokenResponse.self, from: data)
        return decoded.tokens(method: method, fallbackRefresh: refreshToken)
    }

    // MARK: Streaming (Server-Sent Events)

    /// Opens an SSE stream. Cancelling the consuming task (or dropping the stream) cancels the
    /// HTTP request. A 401 at open triggers one refresh and one reopen.
    nonisolated func events(_ endpoint: Endpoint) -> AsyncThrowingStream<SSEMessage, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) { [self] in
                do {
                    let bytes = try await self.openStream(endpoint)
                    var splitter = SSELineSplitter()
                    var parser = SSEParser()
                    for try await byte in bytes {
                        if let line = splitter.push(byte), let message = parser.feed(line: line) {
                            continuation.yield(message)
                        }
                    }
                    if let line = splitter.finish(), let message = parser.feed(line: line) { continuation.yield(message) }
                    if let message = parser.finish() { continuation.yield(message) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: APIError.from(error))
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    /// Runs outside the actor so `AsyncBytes` (not Sendable) never crosses an isolation boundary.
    /// Only Sendable values (`URLRequest`, `AuthTokens`) come back from the actor.
    private nonisolated func openStream(_ endpoint: Endpoint) async throws -> URLSession.AsyncBytes {
        var didRefresh = false
        while true {
            let request = try await makeRequest(endpoint)
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            if http.statusCode == 401, endpoint.requiresAuth, !didRefresh {
                didRefresh = true
                _ = try await refreshedTokens(force: true)
                continue
            }
            guard (200..<300).contains(http.statusCode) else {
                var body = Data()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count > 16_384 { break }
                }
                let error = APIError.from(status: http.statusCode, body: body,
                                          retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
                if error == .unauthorized { await clearSession() }
                throw error
            }
            return bytes
        }
    }
}

// MARK: Auth wire types (backend/app/schemas/api.py: AppleSignIn, RefreshIn, TokenOut)

enum AuthPaths {
    static let apple = "/v1/auth/apple"
    static let refresh = "/v1/auth/refresh"
    /// Development only; the server returns 404 outside ENV=development.
    static let debug = "/v1/auth/dev"
    /// Revokes the refresh token's whole rotation family. Body `{refresh_token}`, no bearer.
    static let signOut = "/v1/auth/logout"
}

struct RefreshRequest: Encodable, Sendable {
    var refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}

struct TokenResponse: Decodable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresIn: Double?
    var userID: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", refreshToken = "refresh_token", expiresIn = "expires_in", userID = "user_id"
    }

    func tokens(method: String, fallbackRefresh: String? = nil, now: Date = .now) -> AuthTokens {
        AuthTokens(accessToken: accessToken, refreshToken: refreshToken ?? fallbackRefresh,
                   expiresAt: expiresIn.map { now.addingTimeInterval($0) }, userID: userID, method: method)
    }
}
