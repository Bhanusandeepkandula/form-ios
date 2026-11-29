import Foundation
import Observation
import FormCore

/// Conversation state: messages, the live stream and proposals. Network mutations that may be
/// queued offline (reject, memory edits) are orchestrated by `AIServices` in `CoachActions.swift`.
@MainActor
@Observable
final class CoachSession {
    private(set) var messages: [ChatMessage] = []
    private(set) var records: [ProposalRecord] = []
    private(set) var isStreaming = false
    private(set) var conversationID: String?
    private(set) var memoryEnabled: Bool

    private let api: APIClient
    /// Every chat on this iPhone; `messages` is the open one.
    let chats: CoachChatStore
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored var onError: (@MainActor (APIError) -> Void)?

    static let memoryEnabledKey = "form.coach.memoryEnabled"

    init(api: APIClient) {
        self.api = api
        self.chats = CoachChatStore(kind: .backend)
        self.memoryEnabled = UserDefaults.standard.object(forKey: CoachSession.memoryEnabledKey) as? Bool ?? true
        records = chats.records
        // Coach reopens the chat used last.
        if let chat = chats.current {
            messages = chats.messages(of: chat.id)
            conversationID = chat.conversationID
        }
        chats.onErase = { [weak self] in self?.clear() }
    }

    var history: [ProposalRecord] { records.sorted { $0.receivedAt > $1.receivedAt } }

    func record(for id: String) -> ProposalRecord? { records.first { $0.id == id } }

    // MARK: Sending

    /// `lite` asks the server for the Lite model.
    func send(_ text: String, lite: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }
        var user = ChatMessage(role: .user, text: String(trimmed.prefix(4000)))
        user.safetyNotice = SafetyCheck.notice(for: trimmed)
        messages.append(user)
        startReply(to: user, lite: lite)
    }

    /// Re-sends the user message before a failed or stopped reply.
    func retry(_ assistantID: UUID, lite: Bool = false) {
        guard !isStreaming, let index = messages.firstIndex(where: { $0.id == assistantID }),
              let user = messages[..<index].last(where: { $0.role == .user }), user.isPhoto != true else { return }
        messages.remove(at: index)
        startReply(to: user, lite: lite)
    }

    /// A meal photo: the scan pipeline runs on this iPhone's route and the estimate comes back
    /// as a meal card to review and log. Nothing goes to the coach conversation on the server.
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

    func cancel() {
        streamTask?.cancel()
        streamTask = nil
        if let index = messages.lastIndex(where: { $0.status == .streaming }) {
            messages[index].status = .cancelled
            messages[index].toolStatus = nil
        }
        isStreaming = false
        persist()
    }

    private func startReply(to user: ChatMessage, lite: Bool) {
        let assistant = ChatMessage(role: .assistant, text: "", status: .streaming)
        messages.append(assistant)
        isStreaming = true
        let request = CoachMessageRequest(text: user.text, conversationID: conversationID, lite: lite)
        let endpoint: Endpoint
        do {
            // A new key per attempt: a retry is a new reply, not a replay of the old one.
            endpoint = try request.endpoint(idempotencyKey: UUID().uuidString)
        } catch {
            fail(assistant.id, .invalidResponse)
            return
        }
        let id = assistant.id
        streamTask = Task { await self.consume(endpoint, assistantID: id) }
    }

    private func consume(_ endpoint: Endpoint, assistantID: UUID) async {
        do {
            for try await message in api.events(endpoint) {
                if Task.isCancelled { break }
                apply(CoachStreamEvent.decode(message), to: assistantID)
            }
            if Task.isCancelled {
                finish(assistantID, as: .cancelled)
            } else {
                finish(assistantID, as: .complete)
            }
        } catch {
            let mapped = APIError.from(error)
            if mapped == .cancelled || Task.isCancelled {
                finish(assistantID, as: .cancelled)
            } else {
                fail(assistantID, mapped)
                onError?(mapped)
            }
        }
        if messages.last(where: { $0.status == .streaming }) == nil { isStreaming = false }
        persist()
    }

    private func apply(_ event: CoachStreamEvent, to id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        switch event {
        case .conversation(let conversation):
            conversationID = conversation
        case .delta(let text):
            messages[index].text += text
            messages[index].toolStatus = nil
        case .tool(let name, let finished):
            messages[index].toolStatus = finished ? nil : CoachStreamEvent.toolDescription(name)
        case .proposal(let proposal):
            upsert(proposal)
            if !messages[index].proposalIDs.contains(proposal.id) { messages[index].proposalIDs.append(proposal.id) }
        case .block(let block):
            messages[index].blocks = messages[index].cards + [block]
            messages[index].toolStatus = nil
        case .done(let messageID, let conversation, let text, let cards):
            messages[index].serverID = messageID
            if let conversation { conversationID = conversation }
            // A replayed reply (same Idempotency-Key) or a dropped chunk: the final text and cards win.
            if let text, !text.isEmpty, text != messages[index].text { messages[index].text = text }
            if let cards, cards != messages[index].cards { messages[index].blocks = cards }
            messages[index].status = .complete
            messages[index].toolStatus = nil
        case .error(let code, let message, _):
            messages[index].status = .failed
            messages[index].toolStatus = nil
            messages[index].errorMessage = message
            messages[index].isConnectivityFailure = code == "ai_unavailable"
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
        messages[index].toolStatus = nil
    }

    private func fail(_ id: UUID, _ error: APIError) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].status = .failed
        messages[index].toolStatus = nil
        messages[index].errorMessage = error.userMessage
        messages[index].isConnectivityFailure = error.isConnectivity
        isStreaming = false
    }

    // MARK: Proposals

    private func upsert(_ proposal: Proposal) {
        if let index = records.firstIndex(where: { $0.id == proposal.id }) {
            records[index].proposal = proposal
        } else {
            records.append(ProposalRecord(proposal: proposal, status: Self.status(fromServer: proposal.serverStatus), receivedAt: .now))
        }
    }

    /// Server history is authoritative for decisions; local notes are kept.
    func merge(server proposals: [Proposal]) {
        for proposal in proposals {
            let status = Self.status(fromServer: proposal.serverStatus)
            if let index = records.firstIndex(where: { $0.id == proposal.id }) {
                records[index].proposal = proposal
                if status != .pending || records[index].status == .working {
                    records[index].status = status
                    records[index].decidedAt = proposal.decidedAt ?? records[index].decidedAt
                    records[index].isQueued = false
                }
            } else {
                var record = ProposalRecord(proposal: proposal, status: status, receivedAt: proposal.createdAt ?? .now)
                record.decidedAt = proposal.decidedAt
                records.append(record)
            }
        }
        persist()
    }

    static func status(fromServer raw: String?) -> ProposalRecord.Status {
        switch raw {
        case "accepted"?: .accepted
        case "rejected"?: .rejected
        case "expired"?, "stale"?: .expired
        default: .pending
        }
    }

    func setStatus(_ id: String, _ status: ProposalRecord.Status, note: String? = nil, queued: Bool = false) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].status = status
        records[index].note = note
        records[index].isQueued = queued
        if status == .accepted || status == .rejected || status == .expired { records[index].decidedAt = .now }
        persist()
    }

    // MARK: Memory flag

    func setMemoryEnabled(_ on: Bool) {
        memoryEnabled = on
        UserDefaults.standard.set(on, forKey: Self.memoryEnabledKey)
    }

    // MARK: Lifecycle

    /// Sign out or deletion: forget every chat on this iPhone.
    func clear() {
        streamTask?.cancel()
        streamTask = nil
        messages = []
        records = []
        conversationID = nil
        isStreaming = false
        chats.deleteAll()
    }

    // MARK: Chats

    /// Keeps the open chat and starts an empty one; its first message starts a new
    /// conversation on FORM's server. A reply in progress stops first.
    func startNewConversation() { switchChat(to: nil) }

    func openChat(_ id: UUID) {
        guard id != chats.currentID else { return }
        switchChat(to: id)
    }

    func deleteChat(_ id: UUID) {
        if id == chats.currentID {
            stopStream()
            messages = []
            conversationID = nil
        }
        chats.delete(id)
    }

    private func switchChat(to id: UUID?) {
        if isStreaming { cancel() } else { persist() }
        messages = chats.open(id)
        conversationID = chats.current?.conversationID
    }

    /// Stops the reply without saving it (the chat it belongs to is going away).
    private func stopStream() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    private func persist() {
        chats.save(messages, conversationID: conversationID, records: records)
    }
}

/// The single conversation kept before chats (`CoachChatStore` moves it into the chats list
/// once). Only read now; the URLs stay for the debug reset.
struct CoachCache: Sendable {
    struct Snapshot: Codable, Sendable {
        var messages: [ChatMessage]
        var records: [ProposalRecord]
        var conversationID: String?
    }

    let url: URL

    init(url: URL = CoachCache.defaultURL) { self.url = url }

    static var defaultURL: URL {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appending(path: "coach-cache.json")
    }

    /// The advice-only conversation that runs with the person's own OpenAI key.
    static var directURL: URL {
        defaultURL.deletingLastPathComponent().appending(path: "coach-direct-cache.json")
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONCoding.decoder().decode(Snapshot.self, from: data)
    }
}
