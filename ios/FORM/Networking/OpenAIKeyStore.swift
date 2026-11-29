import Foundation
import Observation
import FormCore

/// The person's own OpenAI API key, for the coach and photo scans without FORM's server.
///
/// The key lives only in this iPhone's Keychain (its own service, separate from FORM's session
/// tokens, never synchronizable, this device only). It is never logged, never written to
/// UserDefaults or files, and the UI only ever shows `maskedKey`. UserDefaults holds only
/// non-secret choices: the model, the route preference and whether the key last checked out.
@MainActor
@Observable
final class OpenAIKeyStore {
    enum Status: String, Sendable, Equatable {
        /// Saved without a live check (offline when it was added).
        case unchecked
        case valid
        /// OpenAI answered 401/403 for this key.
        case rejected
    }

    private(set) var hasKey = false
    private(set) var maskedKey: String?
    private(set) var status: Status = .unchecked
    private(set) var checkedAt: Date?
    private(set) var modelID: String
    /// With FORM's server signed in, use this key anyway.
    private(set) var preferDirect: Bool

    private let keychain: KeychainStore
    private let defaults: UserDefaults

    static let account = "api-key"
    static let modelKey = "form.openai.model"
    static let statusKey = "form.openai.keyStatus"
    static let checkedKey = "form.openai.keyCheckedAt"
    static let preferKey = "form.openai.preferDirect"

    static var liveKeychain: KeychainStore { KeychainStore(service: "app.form.openai.key") }
    #if DEBUG
    /// UI tests (`-stubOpenAI`) keep the fake key in memory so they never touch a real key, and
    /// so they work in CI's unsigned simulator build, where the Keychain refuses every call.
    static var testKeychain: KeychainStore { KeychainStore(service: "app.form.openai.uitest", inMemory: true) }
    #endif

    init(keychain: KeychainStore, defaults: UserDefaults = .standard) {
        self.keychain = keychain
        self.defaults = defaults
        modelID = OpenAIModelChoice.resolve(defaults.string(forKey: Self.modelKey))
        preferDirect = defaults.bool(forKey: Self.preferKey)
        reload()
    }

    /// Reads the Keychain once to refresh the masked key and flags. The key itself isn't kept.
    func reload() {
        if let key = currentKey() {
            hasKey = true
            maskedKey = OpenAIKeyFormat.mask(key)
            status = defaults.string(forKey: Self.statusKey).flatMap(Status.init(rawValue:)) ?? .unchecked
            checkedAt = defaults.object(forKey: Self.checkedKey) as? Date
        } else {
            hasKey = false
            maskedKey = nil
            status = .unchecked
            checkedAt = nil
        }
    }

    /// The key, for building one request's Authorization header. Never store or log it.
    func currentKey() -> String? {
        guard let data = try? keychain.data(for: Self.account), let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    /// Saves a key the caller already normalised and format-checked.
    func save(_ key: String, status: Status) throws {
        try keychain.set(Data(key.utf8), for: Self.account)
        setStatus(status)
        hasKey = true
        maskedKey = OpenAIKeyFormat.mask(key)
    }

    func setStatus(_ new: Status) {
        status = new
        checkedAt = new == .unchecked ? nil : .now
        defaults.set(new.rawValue, forKey: Self.statusKey)
        if let checkedAt { defaults.set(checkedAt, forKey: Self.checkedKey) } else { defaults.removeObject(forKey: Self.checkedKey) }
    }

    func remove() {
        keychain.remove(Self.account)
        defaults.removeObject(forKey: Self.statusKey)
        defaults.removeObject(forKey: Self.checkedKey)
        reload()
    }

    var isLite: Bool { OpenAIModelChoice.isLite(modelID) }

    func setModel(_ id: String) {
        modelID = OpenAIModelChoice.resolve(id)
        defaults.set(modelID, forKey: Self.modelKey)
    }

    func setPreferDirect(_ on: Bool) {
        preferDirect = on
        defaults.set(on, forKey: Self.preferKey)
    }
}
