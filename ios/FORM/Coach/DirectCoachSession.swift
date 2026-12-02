import Foundation
import Observation
import FormCore

/// What the chat screen needs from either conversation (FORM's server or the person's key).
@MainActor
protocol CoachConversation: AnyObject {
    var messages: [ChatMessage] { get }
    var isStreaming: Bool { get }
    /// Every chat on this iPhone; `messages` is the open one.
    var chats: CoachChatStore { get }
    func cancel()
    /// Keeps the open chat and starts an empty one. A reply in progress stops first.
    func startNewConversation()
    func openChat(_ id: UUID)
    func deleteChat(_ id: UUID)
    func scanPhoto(_ photo: Data, scanner: @escaping @MainActor (Data) async throws -> CoachBlock.Meal)
}

extension CoachSession: CoachConversation {}

/// The coach without FORM's server. Each reply takes the first path that can do the job:
/// 1. a saved answer (`AIMemory`) for the same first question today with the same numbers;
/// 2. OpenAI with the person's own key whenever it's allowed (key, AI sharing, online);
/// 3. otherwise Apple's model on this iPhone (`OnDeviceAI`), with cards from the person's own
///    data (`CoachHarness`), so nothing leaves the phone.
/// Stateless on OpenAI's side (`store: false`); chats are kept only on this iPhone
/// (`CoachChatStore`), and each request carries only the open chat's messages.
/// Advice only: the one tool (`show_blocks`) only draws cards, so nothing in the plan can
/// change from here; card actions always ask the person to confirm first.
@MainActor
@Observable
final class DirectCoachSession: CoachConversation {
    private(set) var messages: [ChatMessage] = []
    private(set) var isStreaming = false

    private let keys: OpenAIKeyStore
    private let client: DirectOpenAIClient
    let chats: CoachChatStore
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    /// The reply in flight, and whether it has already been retried once quietly.
    @ObservationIgnored private var inFlight: Reply?
    @ObservationIgnored private var quietRetryUsed = false
    /// Why OpenAI can't take a request now (no key, AI sharing off, offline), nil when it can.
    /// Set by `AIServices`.
    @ObservationIgnored var cloudBlocker: @MainActor () -> String? = { "This one needs OpenAI." }
    /// Apple's model is ready on this iPhone. Checked for every reply.
    @ObservationIgnored var onDeviceReady: @MainActor () -> Bool = { OnDeviceAI.isAvailable }
    private let memory = AIMemory.shared

    /// Everything a reply needs, kept for a hand-off or a quiet retry.
    private struct Reply {
        let id: UUID
        let history: [OpenAIResponses.Turn]
        /// Filtered by the sharing choices: the only data OpenAI gets.
        let context: CoachContext
        /// Everything, for Apple's model and the cards. Never sent anywhere.
        let local: CoachContext
        let question: String
        /// Saves the answer under this fingerprint when set (first question of a chat only).
        let remember: String?
    }

    init(keys: OpenAIKeyStore, client: DirectOpenAIClient) {
        self.keys = keys
        self.client = client
        self.chats = CoachChatStore(kind: .direct)
        // Coach reopens the chat used last.
        if let id = chats.currentID { messages = chats.messages(of: id) }
        chats.onErase = { [weak self] in self?.clear() }
    }

    // MARK: Sending

    /// `context` is today's app data filtered by the person's sharing choices (all OpenAI ever
    /// sees); `onDevice` is the full pack for Apple's model on this iPhone.
    func send(_ text: String, context: CoachContext, onDevice: CoachContext) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        var user = ChatMessage(role: .user, text: String(trimmed.prefix(OpenAIResponses.maxTurnCharacters)))
        user.safetyNotice = SafetyCheck.notice(for: trimmed)
        messages.append(user)
        quietRetryUsed = false
        startReply(context: context, onDevice: onDevice)
    }

    func retry(_ assistantID: UUID, context: CoachContext, onDevice: CoachContext) {
        guard !isStreaming, let index = messages.firstIndex(where: { $0.id == assistantID }),
              let user = messages[..<index].last(where: { $0.role == .user }), user.isPhoto != true else { return }
        messages.remove(at: index)
        quietRetryUsed = false
        startReply(context: context, onDevice: onDevice)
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

    func scanPhoto(_ photo: Data, scanner: @escaping @MainActor (Data) async throws -> CoachBlock.Meal) {
        guard !isStreaming else { return }
        let id = CoachPhotoScan.begin(&messages)
        isStreaming = true
        streamTask = Task {
            let result = await CoachPhotoScan.run(photo, scanner: scanner)
            CoachPhotoScan.finish(&self.messages, id, with: result)
            if !self.messages.contains(where: { $0.status == .streaming }) { self.isStreaming = false }
            self.persist()
        }
    }

    private func startReply(context: CoachContext, onDevice local: CoachContext) {
        // History: every user turn and every finished reply (its cards echoed in plain words, so
        // the model remembers its question or the meal it estimated), before the new placeholder.
        let history = messages.compactMap { m -> OpenAIResponses.Turn? in
            switch m.role {
            case .user: return .init(role: .user, text: m.text)
            case .assistant:
                guard m.status == .complete else { return nil }
                let echo = CoachBlock.transcript(m.cards)
                return .init(role: .assistant, text: [m.text, echo].filter { !$0.isEmpty }.joined(separator: "\n\n"))
            }
        }
        let assistant = ChatMessage(role: .assistant, text: "", status: .streaming)
        messages.append(assistant)
        isStreaming = true
        let question = history.last?.text ?? ""
        let firstTurn = history.count == 1
        let fingerprint = CoachHarness.fingerprint(local)
        let reply = Reply(id: assistant.id, history: history, context: context, local: local, question: question,
                          remember: firstTurn ? fingerprint : nil)
        inFlight = reply

        // 1. Asked before today with the same numbers: the saved answer, at once. Not one from
        // Apple's model while OpenAI can answer instead.
        if firstTurn, let saved = memory.answer(for: question, fingerprint: fingerprint),
           !(saved.engine == .onDevice && cloudBlocker() == nil),
           let index = messages.firstIndex(where: { $0.id == reply.id }) {
            messages[index].text = saved.text
            messages[index].blocks = saved.blocks.isEmpty ? nil : saved.blocks
            messages[index].engine = .saved
            messages[index].status = .complete
            isStreaming = false
            persist()
            return
        }
        // 2. Apple's model on this iPhone only when OpenAI can't be used (no key, no AI sharing,
        // offline): as the first answer it misread questions and never gave recipe cards.
        if onDeviceReady(), cloudBlocker() != nil {
            streamTask = Task { await self.replyOnDevice(reply) }
            return
        }
        // 3. OpenAI with the person's key.
        startCloudReply(reply)
    }

    // MARK: On this iPhone

    private func replyOnDevice(_ reply: Reply) async {
        let id = reply.id
        if let index = messages.firstIndex(where: { $0.id == id }) { messages[index].engine = .onDevice }
        var text = ""
        do {
            let canEscalate = cloudBlocker() == nil
            let stream = OnDeviceAI.streamText(instructions: CoachHarness.instructions(context: reply.local, canEscalate: canEscalate),
                                               prompt: CoachHarness.prompt(history: reply.history))
            for try await partial in stream {
                if Task.isCancelled { break }
                text = partial
                // Held back while it might be the hand-off word, so that never flashes on screen.
                guard !CoachHarness.mayBeEscalating(text),
                      let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { continue }
                messages[index].text = CoachTextPolish.clean(text)
            }
            if Task.isCancelled {
                finish(id, as: .cancelled)
            } else if CoachHarness.isEscalation(text) || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                handOff(reply)
            } else if let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming {
                messages[index].text = CoachTextPolish.clean(text)
                let cards = CoachHarness.cards(for: reply.question, reply: messages[index].text, context: reply.local)
                messages[index].blocks = cards.isEmpty ? nil : cards
                messages[index].status = .complete
                if let fingerprint = reply.remember {
                    memory.remember(answer: messages[index].text, blocks: cards, engine: .onDevice,
                                    question: reply.question, fingerprint: fingerprint)
                }
            }
        } catch {
            if Task.isCancelled || error is CancellationError { finish(id, as: .cancelled) } else { handOff(reply) }
        }
        if !messages.contains(where: { $0.status == .streaming }) { isStreaming = false }
        persist()
    }

    /// Apple's model couldn't do it well: OpenAI takes over when it's allowed, else the person
    /// is told what would let it answer.
    private func handOff(_ reply: Reply) {
        guard let index = messages.firstIndex(where: { $0.id == reply.id }) else { return }
        if let blocker = cloudBlocker() {
            messages[index].status = .failed
            messages[index].errorMessage = blocker
            return
        }
        messages[index].text = ""
        messages[index].blocks = nil
        messages[index].toolStatus = "Asking OpenAI"
        startCloudReply(reply)
    }

    // MARK: OpenAI

    private func startCloudReply(_ reply: Reply) {
        let id = reply.id
        guard let key = keys.currentKey() else {
            fail(id, .noKey)
            return
        }
        let body: Data
        do {
            body = try OpenAIResponses.chatBody(model: keys.modelID,
                                                instructions: CoachPrompts.instructions(context: reply.context),
                                                history: reply.history,
                                                requireCards: OpenAIResponses.asksForRecipe(reply.question))
        } catch {
            fail(id, .badResponse)
            return
        }
        if let index = messages.firstIndex(where: { $0.id == id }) { messages[index].engine = .openAI }
        isStreaming = true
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
        addSuggestedActions(assistantID)
        rememberCloudAnswer(assistantID)
        if !messages.contains(where: { $0.status == .streaming }) { isStreaming = false }
        persist()
    }

    /// OpenAI's reply rarely brings buttons: add the topic's (start a walk, log water or a meal).
    private func addSuggestedActions(_ id: UUID) {
        guard let reply = inFlight, reply.id == id,
              let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .complete else { return }
        let blocks = CoachHarness.withActions(messages[index].cards, question: reply.question, reply: messages[index].text)
        if blocks != messages[index].cards { messages[index].blocks = Array(blocks.prefix(12)) }
    }

    /// A finished OpenAI answer to the first question of a chat is saved for the rest of the day.
    private func rememberCloudAnswer(_ id: UUID) {
        guard let reply = inFlight, reply.id == id, let fingerprint = reply.remember,
              let message = messages.first(where: { $0.id == id }), message.status == .complete else { return }
        memory.remember(answer: message.text, blocks: message.cards, engine: .openAI,
                        question: reply.question, fingerprint: fingerprint)
    }

    private func apply(_ event: ResponsesStreamEvent, to id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        switch event {
        case .delta(let text):
            messages[index].toolStatus = nil
            messages[index].text += text
        case .blocks(let blocks):
            messages[index].blocks = Array((messages[index].cards + blocks).prefix(12))
        case .completed(let text):
            if let text, !text.isEmpty, text != messages[index].text { messages[index].text = text }
            let empty = !messages[index].hasContent
            messages[index].status = empty ? .failed : .complete
            if empty { messages[index].errorMessage = "The coach didn't send a reply." }
        case .failed(let code):
            // Hitting the length limit still leaves a useful reply.
            if code == "max_output_tokens", messages[index].hasContent {
                messages[index].status = .complete
            } else if !messages[index].hasContent, !quietRetryUsed, let reply = inFlight, reply.id == id,
                      DirectAIFailure.fromStream(code: code) == .badResponse || code == "server_error" {
                // A reply that ended before any text (the model spent its budget thinking, or a
                // transient stream error) is retried once without showing an error.
                // A fresh placeholder: the stream that ended still finishes its own (removed) one.
                quietRetryUsed = true
                messages.remove(at: index)
                let fresh = ChatMessage(role: .assistant, text: "", status: .streaming)
                messages.append(fresh)
                let retry = Reply(id: fresh.id, history: reply.history, context: reply.context, local: reply.local,
                                  question: reply.question, remember: reply.remember)
                inFlight = retry
                startCloudReply(retry)
            } else {
                fail(id, DirectAIFailure.fromStream(code: code))
            }
        case .ignored:
            break
        }
    }

    private func finish(_ id: UUID, as status: ChatMessage.Status) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        if status == .complete, !messages[index].hasContent {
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

    func startNewConversation() { switchChat(to: nil) }

    func openChat(_ id: UUID) {
        guard id != chats.currentID else { return }
        switchChat(to: id)
    }

    func deleteChat(_ id: UUID) {
        if id == chats.currentID {
            stopStream()
            messages = []
        }
        chats.delete(id)
    }

    private func switchChat(to id: UUID?) {
        if isStreaming { cancel() } else { persist() }
        messages = chats.open(id)
    }

    /// Stops the reply without saving it (the chat it belongs to is going away).
    private func stopStream() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    /// Account deletion: forget every chat on this iPhone.
    func clear() {
        stopStream()
        messages = []
        chats.deleteAll()
        memory.eraseAll()
    }

    private func persist() {
        chats.save(messages, conversationID: nil)
    }
}
