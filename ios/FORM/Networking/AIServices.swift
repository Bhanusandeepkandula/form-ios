import Foundation
import Observation
import FormCore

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
    /// The person's own OpenAI key, for the coach and scans without FORM's server.
    let openAI: OpenAIKeyStore
    let direct: DirectOpenAIClient
    /// The advice-only conversation that runs with that key.
    let directCoach: DirectCoachSession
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
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let stubbed = args.contains("-stubOpenAI")
        let keyKeychain = stubbed ? OpenAIKeyStore.testKeychain : OpenAIKeyStore.liveKeychain
        #else
        let stubbed = false
        let keyKeychain = OpenAIKeyStore.liveKeychain
        #endif
        AIServices.clearKeychainAfterReinstall([keychain, keyKeychain])
        #if DEBUG
        if args.contains("-resetCoachSession") {
            keychain.removeAll()
            keyKeychain.removeAll()
            try? FileManager.default.removeItem(at: OfflineQueue.defaultURL)
            try? FileManager.default.removeItem(at: CoachCache.defaultURL)
            try? FileManager.default.removeItem(at: CoachCache.directURL)
        }
        if stubbed, args.contains("-seedOpenAIKey") {
            // A fake key in the in-memory test store, never a real one.
            try? keyKeychain.set(Data("sk-test-seeded-0000000000000000000000000000".utf8), for: OpenAIKeyStore.account)
            UserDefaults.standard.set(OpenAIKeyStore.Status.valid.rawValue, forKey: OpenAIKeyStore.statusKey)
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
        let keys = OpenAIKeyStore(keychain: keyKeychain)
        let direct = DirectOpenAIClient(isStubbed: stubbed)
        self.openAI = keys
        self.direct = direct
        self.directCoach = DirectCoachSession(keys: keys, client: direct)
        directCoach.cloudBlocker = { [weak self] in
            guard let self else { return "This one needs OpenAI." }
            return self.cloudBlocker
        }
    }

    /// Apple's model on this iPhone is ready: the coach, "Describe it" and recipes run here first.
    var hasOnDeviceModel: Bool { OnDeviceAI.isAvailable }

    /// Meal photos are read on this iPhone (its model can see images), unless FORM's own server
    /// is set up and signed in.
    var scansOnDevice: Bool { OnDeviceAI.canScanPhotos && !(route == .backend && auth.isSignedIn) }

    /// Why a request can't go to OpenAI right now, or nil when it can: a key, AI sharing on, online.
    var cloudBlocker: String? {
        if !openAI.hasKey { return "This one needs OpenAI. Add your key in Coach settings, or ask it another way." }
        if !consent.allowsAI { return "This one needs OpenAI. Turn on AI sharing in Coach settings first." }
        if !network.isOnline { return "This one needs OpenAI, and you're offline. Try again when you're connected." }
        return nil
    }

    /// The build has a backend URL.
    var isConfigured: Bool { api.isConfigured }

    enum Route: Sendable, Equatable {
        /// FORM's server (signed in or not yet).
        case backend
        /// The person's own OpenAI key, straight from this iPhone. Advice only, no proposals.
        case direct
        /// No server in this build and no key yet.
        case needsKey
    }

    /// Which path the coach and scans take. FORM's server wins when it's configured and signed
    /// in, unless the person chose their key in Settings. A key always beats "sign in first",
    /// since free sideloaded builds can't use Sign in with Apple.
    var route: Route {
        let backendReady = isConfigured && auth.isSignedIn
        if openAI.hasKey && (!backendReady || openAI.preferDirect) { return .direct }
        return isConfigured ? .backend : .needsKey
    }

    /// Checks a pasted key with OpenAI and saves it when it's accepted. `saveIfUnchecked`
    /// stores it anyway when the check couldn't finish (offline), marked as unchecked.
    func addOpenAIKey(_ raw: String, saveIfUnchecked: Bool = false) async -> DirectOpenAIClient.KeyCheck {
        let key = OpenAIKeyFormat.normalize(raw)
        guard OpenAIKeyFormat.isPlausible(key) else { return .rejected }
        let result = await direct.verify(key: key)
        switch result {
        case .valid: try? openAI.save(key, status: .valid)
        case .rejected: break
        case .unknown: if saveIfUnchecked { try? openAI.save(key, status: .unchecked) }
        }
        return result
    }

    /// Re-checks the saved key.
    func recheckOpenAIKey() async -> DirectOpenAIClient.KeyCheck? {
        guard let key = openAI.currentKey() else { return nil }
        let result = await direct.verify(key: key)
        switch result {
        case .valid: openAI.setStatus(.valid)
        case .rejected: openAI.setStatus(.rejected)
        case .unknown: break
        }
        return result
    }

    func removeOpenAIKey() {
        directCoach.cancel()
        openAI.remove()
    }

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
        directCoach.clear()
        openAI.remove()
        consent.reset()
        await auth.signOut(callServer: false)
        KeychainStore.formAuth.removeAll()
    }

    /// Keychain items outlive an uninstall; UserDefaults don't. A missing marker means a fresh
    /// install, so old tokens are removed instead of silently signing someone in.
    private static func clearKeychainAfterReinstall(_ keychains: [KeychainStore]) {
        let marker = "form.install.marker"
        if !UserDefaults.standard.bool(forKey: marker) {
            keychains.forEach { $0.removeAll() }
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
