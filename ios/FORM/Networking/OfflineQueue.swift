import Foundation

/// A mutation made while offline (or that failed for a connectivity reason), replayed in order
/// when the network returns. The idempotency key is fixed at creation, so a replay that
/// already reached the server is applied once.
struct PendingMutation: Codable, Sendable, Identifiable, Equatable {
    var id: UUID
    var method: Endpoint.Method
    var path: String
    var body: Data?
    var idempotencyKey: String
    var createdAt: Date
    var attempts: Int
    /// Short label for diagnostics, never user content.
    var label: String

    init(endpoint: Endpoint, label: String, now: Date = .now) {
        id = UUID()
        method = endpoint.method
        path = endpoint.path
        body = endpoint.body
        idempotencyKey = endpoint.idempotencyKey ?? UUID().uuidString
        createdAt = now
        attempts = 0
        self.label = label
    }

    var endpoint: Endpoint {
        Endpoint(method: method, path: path, body: body, contentType: body == nil ? nil : "application/json",
                 idempotencyKey: idempotencyKey)
    }
}

/// Durable FIFO of pending mutations, stored as a small JSON file with complete file protection
/// and excluded from backup. Survives relaunches; cleared on sign out and account deletion.
actor OfflineQueue {
    static let maxAttempts = 8
    static let maxAge: TimeInterval = 14 * 86_400

    private let url: URL
    private var items: [PendingMutation]
    private var isDraining = false

    init(url: URL = OfflineQueue.defaultURL) {
        self.url = url
        self.items = (try? Data(contentsOf: url)).flatMap { try? JSONCoding.decoder().decode([PendingMutation].self, from: $0) } ?? []
    }

    static var defaultURL: URL {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appending(path: "offline-queue.json")
    }

    var count: Int { items.count }
    var pending: [PendingMutation] { items }

    func enqueue(_ endpoint: Endpoint, label: String) {
        let item = PendingMutation(endpoint: endpoint, label: label)
        // The same action queued twice (double tap while offline) is stored once.
        guard !items.contains(where: { $0.idempotencyKey == item.idempotencyKey }) else { return }
        items.append(item)
        persist()
    }

    func removeAll() {
        items = []
        try? FileManager.default.removeItem(at: url)
    }

    /// Replays pending mutations in order. Stops at the first connectivity failure (the rest
    /// would fail too). Drops a mutation the server rejects outright (4xx other than 401/429),
    /// one that failed too often, or one older than two weeks.
    @discardableResult
    func drain(using client: APIClient, now: Date = .now) async -> Int {
        guard !isDraining, !items.isEmpty else { return 0 }
        isDraining = true
        defer { isDraining = false }
        var sent = 0
        while let first = items.first {
            if now.timeIntervalSince(first.createdAt) > Self.maxAge || first.attempts >= Self.maxAttempts {
                items.removeFirst(); persist(); continue
            }
            do {
                try await client.sendIgnoringResponse(first.endpoint)
                items.removeAll { $0.id == first.id }
                sent += 1
                persist()
            } catch {
                let mapped = APIError.from(error)
                if let index = items.firstIndex(where: { $0.id == first.id }) { items[index].attempts += 1 }
                switch mapped {
                case .unauthorized, .rateLimited, .cancelled, .notConfigured:
                    persist(); return sent
                case _ where mapped.isConnectivity:
                    persist(); return sent
                default:
                    items.removeAll { $0.id == first.id } // validation, not found, conflict: replaying won't help
                    persist()
                }
            }
        }
        return sent
    }

    private func persist() {
        do {
            if items.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            let data = try JSONCoding.encoder().encode(items)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = url
            try mutable.setResourceValues(values)
        } catch {
            // Losing the queue file only loses unsynced server-side mirrors; local logs are untouched.
        }
    }
}
