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
        _ = SecItemDelete(base(account) as CFDictionary)
    }

    /// Deletes every item this store owns. Used on sign out, account deletion and first launch
    /// after a reinstall (Keychain items survive app deletion).
    func removeAll() {
        _ = SecItemDelete(base() as CFDictionary)
    }
}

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
