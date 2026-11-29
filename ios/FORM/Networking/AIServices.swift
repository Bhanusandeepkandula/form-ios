import Foundation
import Observation

/// Everything the AI features share: one API client, auth, network state, consent, the offline
/// queue and the coach session. Created once by the app and put in the environment.
@MainActor
@Observable
final class AIServices {
    let api: APIClient
    let auth: AuthManager
    let network: NetworkMonitor
    let consent: ConsentManager
    let queue: OfflineQueue
    let coach: CoachSession
    private(set) var pendingMutations = 0

    @ObservationIgnored private var started = false
    /// The server hasn't confirmed the device's current consent yet.
    @ObservationIgnored private var consentDirty = true
    /// Last bodies synced (see CoachSync.swift), so unchanged data isn't sent again.
    @ObservationIgnored var lastProfileSync: Data?
    @ObservationIgnored var lastDailySync: Data?

    enum Outcome: Sendable, Equatable { case sent, queued }

    init() {
        let keychain = KeychainStore.formAuth
        AIServices.clearKeychainAfterReinstall(keychain)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetCoachSession") {
            keychain.removeAll()
            try? FileManager.default.removeItem(at: OfflineQueue.defaultURL)
            try? FileManager.default.removeItem(at: CoachCache.defaultURL)
        }
        #endif
        let tokens = TokenStore(keychain: keychain)
        let api = APIClient(tokens: tokens)
        self.api = api
        self.auth = AuthManager(api: api, tokens: tokens)
        self.network = NetworkMonitor()
        self.consent = ConsentManager()
        self.queue = OfflineQueue()
        self.coach = CoachSession(api: api)
    }

    /// The build has a backend URL.
    var isConfigured: Bool { api.isConfigured }

    /// Call from the app's root `.task`. Safe to call more than once.
    func start() async {
        guard !started else { return }
        started = true
        network.start()
        network.onReconnect = { [weak self] in
            guard let self else { return }
            Task { await self.syncPending() }
        }
        consent.onChange = { [weak self] _ in
            guard let self else { return }
            self.consentDirty = true
            Task {
                await self.ensureConsentSynced()
                await self.clearServerProfileIfNeeded()
            }
        }
        auth.onSignedOut = { [weak self] in
            self?.coach.clear()
            self?.consentDirty = true
            self?.lastProfileSync = nil
            self?.lastDailySync = nil
        }
        coach.onError = { [weak self] error in
            guard let self else { return }
            self.handle(error)
        }
        await auth.start()
        await syncPending()
        await ensureConsentSynced()
    }

    /// Sends a mutation now, or keeps it for later if the network is down. Errors other than
    /// connectivity are thrown so the caller can show them.
    @discardableResult
    func perform(_ endpoint: Endpoint, label: String) async throws -> Outcome {
        guard isConfigured else { throw APIError.notConfigured }
        if !network.isOnline {
            await queue.enqueue(endpoint, label: label)
            pendingMutations = await queue.count
            return .queued
        }
        do {
            try await api.sendIgnoringResponse(endpoint)
            return .sent
        } catch {
            let mapped = APIError.from(error)
            if mapped.isConnectivity {
                await queue.enqueue(endpoint, label: label)
                pendingMutations = await queue.count
                return .queued
            }
            handle(mapped)
            throw mapped
        }
    }

    /// Replays the offline queue when signed in and online.
    func syncPending() async {
        guard isConfigured, auth.isSignedIn, network.isOnline else {
            pendingMutations = await queue.count
            return
        }
        await queue.drain(using: api)
        pendingMutations = await queue.count
    }

    /// Central reaction to API errors that change app state.
    func handle(_ error: APIError) {
        switch error {
        case .unauthorized:
            auth.sessionExpired()
        case .forbidden(let code, _) where code == "consent_required":
            consentDirty = true // the server's copy is behind; the next send pushes it again
        default:
            break
        }
    }

    /// Pushes the device's consent to the server (the server enforces it on every AI call).
    /// Awaited before a coach message or scan so a just-given consent is in place first.
    /// Revocations that can't be sent now are queued and replayed in order.
    func ensureConsentSynced() async {
        guard isConfigured, auth.isSignedIn, consentDirty else { return }
        consentDirty = false
        for item in consent.consent.serverConsents {
            guard let endpoint = try? Endpoint.json(.put, ConsentPaths.consent(item.kind),
                                                    body: ConsentRequest(granted: item.granted),
                                                    idempotencyKey: nil) else { continue }
            do {
                if try await perform(endpoint, label: "consent.\(item.kind)") == .queued { consentDirty = true }
            } catch {
                consentDirty = true
            }
        }
    }

    /// Account deletion or sign out from every device: forget the session, the queue, cached
    /// coach history and consent on this iPhone.
    func eraseLocalAIData() async {
        await queue.removeAll()
        pendingMutations = 0
        coach.clear()
        consent.reset()
        await auth.signOut(callServer: false)
        KeychainStore.formAuth.removeAll()
    }

    /// Keychain items outlive an uninstall; UserDefaults don't. A missing marker means a fresh
    /// install, so old tokens are removed instead of silently signing someone in.
    private static func clearKeychainAfterReinstall(_ keychain: KeychainStore) {
        let marker = "form.install.marker"
        if !UserDefaults.standard.bool(forKey: marker) {
            keychain.removeAll()
            UserDefaults.standard.set(true, forKey: marker)
        }
    }
}

enum ConsentPaths {
    static let list = "/v1/consents"
    static func consent(_ kind: String) -> String { "/v1/consents/\(kind)" }
}

struct ConsentRequest: Encodable, Sendable {
    var granted: Bool
}
