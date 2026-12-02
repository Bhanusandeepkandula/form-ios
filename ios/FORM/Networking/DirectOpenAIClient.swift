import Foundation
import FormCore

/// Talks to OpenAI straight from the iPhone with the person's own key (no FORM backend).
/// Only four calls: `GET /v1/models` to check a key, a streamed `POST /v1/responses` for the
/// coach (text plus the display-only `show_blocks` cards), a non-streamed one for photo scans and
/// AI recipes, and `POST /v1/images/generations` for recipe photos.
///
/// Never logs requests, bodies, headers or the key. OpenAI's error messages are never shown
/// (an invalid-key message echoes part of the key); failures map to `DirectAIFailure`.
struct DirectOpenAIClient: Sendable {
    static let baseURL = URL(string: "https://api.openai.com/v1")!

    enum KeyCheck: Sendable, Equatable {
        case valid
        case rejected
        /// The check couldn't finish; the key may still be fine.
        case unknown(DirectAIFailure)
    }

    let session: URLSession
    /// DEBUG UI tests only (`-stubOpenAI`): canned answers, no network.
    let isStubbed: Bool

    init(isStubbed: Bool = false) {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 45       // idle time between streamed bytes
        c.timeoutIntervalForResource = 180
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil                       // replies can mention health; never cache them
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.tlsMinimumSupportedProtocolVersion = .TLSv12
        c.httpAdditionalHeaders = ["User-Agent": "FORM-iOS"]
        session = URLSession(configuration: c)
        self.isStubbed = isStubbed
    }

    private static func request(_ path: String, key: String, method: String = "GET", body: Data? = nil,
                                accept: String = "application/json", timeout: TimeInterval = 60) -> URLRequest {
        var r = URLRequest(url: baseURL.appending(path: path), timeoutInterval: timeout)
        r.httpMethod = method
        r.httpBody = body
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return r
    }

    static func failure(from error: any Error) -> DirectAIFailure {
        if let failure = error as? DirectAIFailure { return failure }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut: return .timeout
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: return .offline
            default: return .network
            }
        }
        return .network
    }

    // MARK: Key check

    func verify(key: String) async -> KeyCheck {
        #if DEBUG
        if isStubbed {
            try? await Task.sleep(for: .milliseconds(400))
            return key.hasPrefix("sk-test-") ? .valid : .rejected
        }
        #endif
        do {
            let (data, response) = try await session.data(for: Self.request("models", key: key, timeout: 20))
            guard let http = response as? HTTPURLResponse else { return .unknown(.badResponse) }
            if (200..<300).contains(http.statusCode) { return .valid }
            let failure = DirectAIFailure.classify(status: http.statusCode, body: data)
            return failure == .invalidKey ? .rejected : .unknown(failure)
        } catch {
            return .unknown(Self.failure(from: error))
        }
    }

    // MARK: Streamed reply

    /// Streams a Responses API reply. Cancelling the consumer (or dropping the stream) cancels
    /// the request. `AsyncBytes` is created and read inside one detached task, so it never
    /// crosses an isolation boundary; only Sendable events come out.
    func stream(body: Data, key: String) -> AsyncThrowingStream<ResponsesStreamEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    #if DEBUG
                    if isStubbed {
                        try await Self.stubStream(continuation)
                        return
                    }
                    #endif
                    let request = Self.request("responses", key: key, method: "POST", body: body, accept: "text/event-stream")
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw DirectAIFailure.badResponse }
                    guard (200..<300).contains(http.statusCode) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 16_384 { break }
                        }
                        throw DirectAIFailure.classify(status: http.statusCode, body: data)
                    }
                    var splitter = SSELineSplitter()
                    var parser = SSEParser()
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        if let line = splitter.push(byte), let message = parser.feed(line: line) {
                            continuation.yield(ResponsesStreamEvent.decode(event: message.event, data: message.data))
                        }
                    }
                    if let line = splitter.finish(), let message = parser.feed(line: line) {
                        continuation.yield(ResponsesStreamEvent.decode(event: message.event, data: message.data))
                    }
                    if let message = parser.finish() {
                        continuation.yield(ResponsesStreamEvent.decode(event: message.event, data: message.data))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let url as URLError where url.code == .cancelled {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: Self.failure(from: error))
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    // MARK: One-shot response

    /// Non-streamed Responses API call. Returns the output text. `stub` is the canned answer
    /// under `-stubOpenAI` (a photo scan when nil).
    func respond(body: Data, key: String, stub: String? = nil) async throws -> String {
        #if DEBUG
        if isStubbed {
            try await Task.sleep(for: .milliseconds(600))
            return stub ?? Self.stubScanOutput
        }
        #endif
        do {
            var (data, response) = try await session.data(for: Self.request("responses", key: key, method: "POST", body: body, timeout: 90))
            // A busy or briefly failing server gets one more try after 1.5 s (as fud-ai does).
            if let status = (response as? HTTPURLResponse)?.statusCode, [429, 500, 502, 503].contains(status),
               !Self.isQuotaError(data) {
                try await Task.sleep(for: .milliseconds(1500))
                (data, response) = try await session.data(for: Self.request("responses", key: key, method: "POST", body: body, timeout: 90))
            }
            guard let http = response as? HTTPURLResponse else { throw DirectAIFailure.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw DirectAIFailure.classify(status: http.statusCode, body: data)
            }
            guard OpenAIResponses.status(fromResponse: data).map({ $0 == "completed" }) ?? true,
                  let text = OpenAIResponses.outputText(fromResponse: data) else { throw DirectAIFailure.badResponse }
            return text
        } catch is CancellationError {
            throw CancellationError()
        } catch let url as URLError where url.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Self.failure(from: error)
        }
    }

    /// An out-of-credit 429, which a retry can't fix.
    private static func isQuotaError(_ data: Data) -> Bool {
        String(decoding: data.prefix(2000), as: UTF8.self).contains("insufficient_quota")
    }

    // MARK: Image

    /// `POST /v1/images/generations`. Returns the image bytes (WebP).
    func generateImage(body: Data, key: String) async throws -> Data {
        #if DEBUG
        if isStubbed {
            // No canned photo: the recipe keeps its illustration, as after a real failure.
            try await Task.sleep(for: .milliseconds(600))
            throw DirectAIFailure.badResponse
        }
        #endif
        do {
            let request = Self.request("images/generations", key: key, method: "POST", body: body, timeout: 120)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw DirectAIFailure.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw DirectAIFailure.classify(status: http.statusCode, body: data)
            }
            guard let image = RecipeDrafting.imageData(fromResponse: data) else { throw DirectAIFailure.badResponse }
            return image
        } catch is CancellationError {
            throw CancellationError()
        } catch let url as URLError where url.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Self.failure(from: error)
        }
    }

    // MARK: Test stubs

    #if DEBUG
    private static func stubStream(_ continuation: AsyncThrowingStream<ResponsesStreamEvent, any Error>.Continuation) async throws {
        let reply = "You have room for a **balanced dinner** today.\n\n- Rice, dal and a vegetable side\n- Add curd or eggs for protein\n\nThis is a test reply."
        var sent = ""
        for word in reply.split(separator: " ", omittingEmptySubsequences: false) {
            try await Task.sleep(for: .milliseconds(60))
            let chunk = (sent.isEmpty ? "" : " ") + word
            sent += chunk
            continuation.yield(.delta(chunk))
        }
        continuation.yield(.blocks([
            .metric(.init(title: "Eaten today", value: 1240, unit: "kcal", goal: 2200, provenance: .measured, pastel: "lemon")),
            .choices(.init(prompt: "Veg or eggs tonight?", options: [.init(label: "Veg", reply: "Veg tonight"),
                                                                    .init(label: "Eggs", reply: "Eggs tonight")])),
        ]))
        continuation.yield(.completed(text: reply))
        continuation.finish()
    }

    private static let stubScanOutput = """
    {"candidates":[{"name":"Rice","food_key":null,"grams_low":150,"grams_high":220,"preparation":"steamed","confidence":0.7,\
    "assumptions":["assumed white rice"],"may_contain_hidden_fat":false,"kcal_per_100g":130,"protein_per_100g":2.7}],\
    "clarifying_questions":[],"overall_confidence":0.7,"notes":"Test scan"}
    """
    #endif
}
