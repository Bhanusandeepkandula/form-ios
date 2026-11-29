import Foundation
import Observation
import FormCore

/// What the chat screen needs from either conversation (FORM's server or the person's key).
@MainActor
protocol CoachConversation: AnyObject {
    var messages: [ChatMessage] { get }
    var isStreaming: Bool { get }
    func cancel()
    func startNewConversation()
}

extension CoachSession: CoachConversation {}

/// The coach without FORM's server: streams replies from OpenAI's Responses API with the
/// person's own key. Stateless on OpenAI's side (`store: false`); the conversation is kept
/// only on this iPhone, in its own cache file with complete file protection, no backup.
/// Advice only: there are no tools, so nothing in the plan can change from here.
@MainActor
@Observable
final class DirectCoachSession: CoachConversation {
    private(set) var messages: [ChatMessage] = []
    private(set) var isStreaming = false

    private let keys: OpenAIKeyStore
    private let client: DirectOpenAIClient
    private let cache: CoachCache
    @ObservationIgnored private var streamTask: Task<Void, Never>?

    init(keys: OpenAIKeyStore, client: DirectOpenAIClient, cache: CoachCache = CoachCache(url: CoachCache.directURL)) {
        self.keys = keys
        self.client = client
        self.cache = cache
        if let saved = cache.load() {
            messages = saved.messages.map { message in
                var m = message
                if m.status == .streaming { m.status = .cancelled }
                return m
            }
        }
    }

    // MARK: Sending

    /// `context` is today's app data, already filtered by the person's sharing choices.
    func send(_ text: String, context: CoachContext) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        var user = ChatMessage(role: .user, text: String(trimmed.prefix(OpenAIResponses.maxTurnCharacters)))
        user.safetyNotice = SafetyCheck.notice(for: trimmed)
        messages.append(user)
        startReply(context: context)
    }

    func retry(_ assistantID: UUID, context: CoachContext) {
        guard !isStreaming, let index = messages.firstIndex(where: { $0.id == assistantID }),
              messages[..<index].contains(where: { $0.role == .user }) else { return }
        messages.remove(at: index)
        startReply(context: context)
    }

    func cancel() {
        streamTask?.cancel()
        streamTask = nil
        if let index = messages.lastIndex(where: { $0.status == .streaming }) {
            messages[index].status = .cancelled
        }
        isStreaming = false
        persist()
    }

    private func startReply(context: CoachContext) {
        // History: every user turn and every finished reply, before the new placeholder.
        let history = messages.compactMap { m -> OpenAIResponses.Turn? in
            switch m.role {
            case .user: return .init(role: .user, text: m.text)
            case .assistant: return m.status == .complete ? .init(role: .assistant, text: m.text) : nil
            }
        }
        let assistant = ChatMessage(role: .assistant, text: "", status: .streaming)
        messages.append(assistant)
        isStreaming = true
        let id = assistant.id

        guard let key = keys.currentKey() else {
            fail(id, .noKey)
            return
        }
        let body: Data
        do {
            body = try OpenAIResponses.chatBody(model: keys.modelID,
                                                instructions: CoachPrompts.instructions(context: context),
                                                history: history)
        } catch {
            fail(id, .badResponse)
            return
        }
        let stream = client.stream(body: body, key: key)
        streamTask = Task { await self.consume(stream, assistantID: id) }
    }

    private func consume(_ stream: AsyncThrowingStream<ResponsesStreamEvent, any Error>, assistantID: UUID) async {
        do {
            for try await event in stream {
                if Task.isCancelled { break }
                apply(event, to: assistantID)
            }
            finish(assistantID, as: Task.isCancelled ? .cancelled : .complete)
        } catch is CancellationError {
            finish(assistantID, as: .cancelled)
        } catch {
            let failure = error as? DirectAIFailure ?? .network
            if Task.isCancelled { finish(assistantID, as: .cancelled) } else { fail(assistantID, failure) }
        }
        if !messages.contains(where: { $0.status == .streaming }) { isStreaming = false }
        persist()
    }

    private func apply(_ event: ResponsesStreamEvent, to id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        switch event {
        case .delta(let text):
            messages[index].text += text
        case .completed(let text):
            if let text, !text.isEmpty, text != messages[index].text { messages[index].text = text }
            messages[index].status = messages[index].text.isEmpty ? .failed : .complete
            if messages[index].text.isEmpty { messages[index].errorMessage = "The coach didn't send a reply." }
        case .failed(let code):
            // Hitting the length limit still leaves a useful reply.
            if code == "max_output_tokens", !messages[index].text.isEmpty {
                messages[index].status = .complete
            } else {
                fail(id, DirectAIFailure.fromStream(code: code))
            }
        case .ignored:
            break
        }
    }

    private func finish(_ id: UUID, as status: ChatMessage.Status) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        if status == .complete, messages[index].text.isEmpty {
            messages[index].status = .failed
            messages[index].errorMessage = "The coach didn't send a reply."
        } else {
            messages[index].status = status
        }
    }

    private func fail(_ id: UUID, _ failure: DirectAIFailure) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].status = .failed
        messages[index].errorMessage = failure.userMessage
        messages[index].isConnectivityFailure = failure.isConnectivity
        isStreaming = false
        if failure == .invalidKey { keys.setStatus(.rejected) }
        persist()
    }

    // MARK: Lifecycle

    func startNewConversation() {
        guard !isStreaming else { return }
        messages = []
        persist()
    }

    /// Account deletion or key removal: forget the conversation on this iPhone.
    func clear() {
        streamTask?.cancel()
        streamTask = nil
        messages = []
        isStreaming = false
        cache.delete()
    }

    private func persist() {
        cache.save(CoachCache.Snapshot(messages: Array(messages.suffix(80)), records: [], conversationID: nil))
    }
}
