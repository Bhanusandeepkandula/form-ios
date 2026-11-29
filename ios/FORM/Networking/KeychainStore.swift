import Foundation
import Security

enum KeychainError: Error, Sendable, Equatable {
    case unhandled(OSStatus)
}

/// Generic-password Keychain items for this app only (no access group; items are not synchronizable,
/// so they never reach iCloud Keychain).
/// Items use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable after the first unlock
/// so background refresh works, never migrated to another device or restored from a backup.
struct KeychainStore: Sendable {
    let service: String
    #if DEBUG
    /// UI tests only: keep items in this process's memory instead of the Keychain. CI builds
    /// the simulator app with signing off, and an unsigned app has no application-identifier
    /// entitlement, so every SecItem call fails with errSecMissingEntitlement (-34018).
    var inMemory = false
    #endif

    static var formAuth: KeychainStore { KeychainStore(service: "app.form.coach.auth") }

    private func base(_ account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        return query
    }

    func set(_ data: Data, for account: String) throws {
        #if DEBUG
        if inMemory { return MemorySecrets.shared.set(data, service: service, account: account) }
        #endif
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(base(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = base(account)
            add.merge(attributes) { _, new in new }
            let added = SecItemAdd(add as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainError.unhandled(added) }
        } else if status != errSecSuccess {
            throw KeychainError.unhandled(status)
        }
    }

    func data(for account: String) throws -> Data? {
        #if DEBUG
        if inMemory { return MemorySecrets.shared.data(service: service, account: account) }
        #endif
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw KeychainError.unhandled(status)
        }
    }

    func remove(_ account: String) {
        #if DEBUG
        if inMemory { return MemorySecrets.shared.set(nil, service: service, account: account) }
        #endif
        _ = SecItemDelete(base(account) as CFDictionary)
    }

    /// Deletes every item this store owns. Used on sign out, account deletion and first launch
    /// after a reinstall (Keychain items survive app deletion).
    func removeAll() {
        #if DEBUG
        if inMemory { return MemorySecrets.shared.removeAll(service: service) }
        #endif
        _ = SecItemDelete(base() as CFDictionary)
    }
}

#if DEBUG
/// Backing for `KeychainStore(inMemory: true)`. Lives only as long as the process.
private final class MemorySecrets: @unchecked Sendable {
    static let shared = MemorySecrets()
    private let lock = NSLock()
    private var items: [String: [String: Data]] = [:]

    func set(_ data: Data?, service: String, account: String) {
        lock.withLock { items[service, default: [:]][account] = data }
    }

    func data(service: String, account: String) -> Data? {
        lock.withLock { items[service]?[account] }
    }

    func removeAll(service: String) {
        lock.withLock { items[service] = nil }
    }
}
#endif

/// Session tokens issued by the FORM backend after it verifies Sign in with Apple.
struct AuthTokens: Codable, Sendable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?
    var userID: String?
    /// How the user signed in: "apple" or "debug".
    var method: String

    /// Refresh a minute early so a request never leaves with a token about to expire.
    func isExpired(now: Date = .now) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < 60
    }
}

/// Token persistence. Tokens live only in the Keychain, never in UserDefaults, files or logs.
struct TokenStore: Sendable {
    let keychain: KeychainStore
    private static let tokensAccount = "session"
    private static let appleUserAccount = "apple.user"

    init(keychain: KeychainStore = .formAuth) { self.keychain = keychain }

    func load() -> AuthTokens? {
        guard let data = try? keychain.data(for: Self.tokensAccount) else { return nil }
        return try? JSONCoding.decoder().decode(AuthTokens.self, from: data)
    }

    func save(_ tokens: AuthTokens) throws {
        try keychain.set(try JSONCoding.encoder().encode(tokens), for: Self.tokensAccount)
    }

    func clearSession() { keychain.remove(Self.tokensAccount) }

    /// Apple's stable per-team user identifier, kept to check credential state at launch.
    var appleUserID: String? {
        (try? keychain.data(for: Self.appleUserAccount)).flatMap { String(data: $0, encoding: .utf8) }
    }

    func setAppleUserID(_ id: String?) {
        if let id, let data = id.data(using: .utf8) {
            try? keychain.set(data, for: Self.appleUserAccount)
        } else {
            keychain.remove(Self.appleUserAccount)
        }
    }

    func clearAll() { keychain.removeAll() }
}
