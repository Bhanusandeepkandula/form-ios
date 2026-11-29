import Foundation
import Observation

/// Proposal and memory mutations. Accepting needs the server (it checks the proposal's
/// revision and expiry). Rejections and memory edits work offline and sync later.
extension AIServices {
    enum AcceptOutcome: Equatable {
        /// The server applied it. `plan` is the new plan document when the proposal changed one.
        case accepted(Proposal, plan: PlanDocument?)
        case expired
        case failed(String)
    }

    func acceptProposal(_ id: String) async -> AcceptOutcome {
        guard let record = coach.record(for: id) else { return .failed("This suggestion is no longer available.") }
        if record.effectiveStatus() == .expired {
            coach.setStatus(id, .expired, note: "This suggestion expired. Ask the coach again.")
            return .expired
        }
        guard record.status == .pending else { return .failed("This suggestion was already handled.") }
        guard network.isOnline else {
            coach.setStatus(id, .pending, note: "Accepting needs a connection so FORM can check it's still current.")
            return .failed("Accepting needs a connection.")
        }
        coach.setStatus(id, .working)
        do {
            let response: ProposalDecisionResponse = try await api.send(
                Endpoint.mutation(.post, CoachPaths.accept(id), idempotencyKey: "accept-\(id)"))
            coach.setStatus(id, .accepted)
            return .accepted(response.proposal ?? record.proposal, plan: response.plan)
        } catch {
            let mapped = APIError.from(error)
            handle(mapped)
            switch mapped {
            case .conflict(let code, _) where code == "stale_revision":
                coach.setStatus(id, .expired, note: "Your plan changed since this was suggested. Ask the coach again.")
                return .expired
            case .conflict, .notFound:
                coach.setStatus(id, .expired, note: "This suggestion expired. Ask the coach again.")
                return .expired
            default:
                coach.setStatus(id, .pending, note: mapped.userMessage)
                return .failed(mapped.userMessage)
            }
        }
    }

    /// Pulls the server's proposal history (newest first) into the local record.
    func refreshProposalHistory() async {
        guard isConfigured, auth.isSignedIn, network.isOnline else { return }
        do {
            let page: ProposalPage = try await api.send(.get(CoachPaths.proposals, query: [URLQueryItem(name: "limit", value: "50")]))
            coach.merge(server: page.items)
        } catch {
            handle(APIError.from(error))
        }
    }

    func rejectProposal(_ id: String) async {
        coach.setStatus(id, .rejected)
        let endpoint = Endpoint.mutation(.post, CoachPaths.reject(id), idempotencyKey: "reject-\(id)")
        if let outcome = try? await perform(endpoint, label: "proposal.reject"), outcome == .queued {
            coach.setStatus(id, .rejected, note: "Syncs when you're back online.", queued: true)
        }
    }
}

/// Coach memory screen state.
@MainActor
@Observable
final class MemoryModel {
    enum Phase: Equatable { case loading, loaded, offline, failed(String) }

    private(set) var phase: Phase = .loading
    private(set) var items: [MemoryItem] = []
    private(set) var message: String?

    func load(using ai: AIServices) async {
        if items.isEmpty { phase = .loading }
        guard ai.isConfigured, ai.network.isOnline else { phase = .offline; return }
        do {
            let response: MemoryListResponse = try await ai.api.send(.get(CoachPaths.memory))
            items = response.items.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            if let enabled = response.enabled, enabled != ai.coach.memoryEnabled { ai.coach.setMemoryEnabled(enabled) }
            phase = .loaded
        } catch {
            let mapped = APIError.from(error)
            ai.handle(mapped)
            phase = mapped.isConnectivity ? .offline : .failed(mapped.userMessage)
        }
    }

    func delete(_ item: MemoryItem, using ai: AIServices) async {
        let previous = items
        items.removeAll { $0.id == item.id }
        do {
            let outcome = try await ai.perform(Endpoint.mutation(.delete, CoachPaths.memoryItem(item.id),
                                                                 idempotencyKey: "memory-delete-\(item.id)"),
                                               label: "memory.delete")
            message = outcome == .queued ? "Deleted here. Syncs when you're back online." : nil
        } catch {
            if case .notFound = APIError.from(error) { return } // already gone
            items = previous
            message = APIError.from(error).userMessage
        }
    }

    func deleteAll(using ai: AIServices) async {
        for item in items { await delete(item, using: ai) }
    }

    func update(_ item: MemoryItem, value: String, using ai: AIServices) async {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.value, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let previous = items[index]
        items[index].value = trimmed
        items[index].confirmed = true
        items[index].source = "user_stated"
        items[index].updatedAt = .now
        do {
            let endpoint = try Endpoint.json(.patch, CoachPaths.memoryItem(item.id),
                                             body: MemoryUpdateRequest(value: trimmed, confirmed: true))
            let outcome = try await ai.perform(endpoint, label: "memory.update")
            message = outcome == .queued ? "Saved here. Syncs when you're back online." : nil
        } catch {
            if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = previous }
            message = APIError.from(error).userMessage
        }
    }

    func setEnabled(_ on: Bool, using ai: AIServices) async {
        ai.coach.setMemoryEnabled(on) // takes effect on the next message even if this call fails
        guard let endpoint = try? Endpoint.json(.patch, CoachPaths.memory, body: MemorySettingsRequest(enabled: on)) else { return }
        _ = try? await ai.perform(endpoint, label: "memory.settings")
    }
}
