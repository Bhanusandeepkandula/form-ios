import Foundation
import Observation
import AuthenticationServices
import CryptoKit

/// Sign in with Apple, then exchange Apple's identity token for FORM session tokens.
///
/// FORM asks Apple for no name or email (data minimisation). The backend verifies the identity
/// token against Apple's keys, checks the nonce and returns its own short-lived JWT plus a
/// rotating refresh token (reusing an old refresh token revokes the whole session family).
@MainActor
@Observable
final class AuthManager {
    enum State: Equatable {
        case signedOut
        case signingIn
        case signedIn(userID: String?, method: String)
    }

    private(set) var state: State = .signedOut
    private(set) var lastError: String?

    private let api: APIClient
    private let tokens: TokenStore
    @ObservationIgnored private var pendingNonce: String?
    @ObservationIgnored private var revokeObserver: (any NSObjectProtocol)?
    @ObservationIgnored var onSignedOut: (@MainActor () -> Void)?

    init(api: APIClient, tokens: TokenStore) {
        self.api = api
        self.tokens = tokens
        if let saved = tokens.load() {
            state = .signedIn(userID: saved.userID, method: saved.method)
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = state { return true }
        return false
    }

    var isAppleAccount: Bool {
        if case .signedIn(_, let method) = state { return method == "apple" }
        return false
    }

    /// Call once at launch: drops the session if the user revoked FORM in Settings, and listens
    /// for revocation while the app runs.
    func start() async {
        if revokeObserver == nil {
            revokeObserver = NotificationCenter.default.addObserver(
                forName: ASAuthorizationAppleIDProvider.credentialRevokedNotification, object: nil, queue: .main
            ) { @Sendable [weak self] _ in
                guard let self else { return }
                Task { @MainActor in await self.signOut(callServer: false) }
            }
        }
        guard isAppleAccount, let appleID = tokens.appleUserID else { return }
        do {
            let credentialState = try await ASAuthorizationAppleIDProvider().credentialState(forUserID: appleID)
            if credentialState == .revoked || credentialState == .notFound {
                await signOut(callServer: false)
            }
        } catch {
            // Can't reach Apple: keep the session, the backend still enforces its own expiry.
        }
    }

    // MARK: Sign in with Apple

    /// Configure the `SignInWithAppleButton` request. Stores a fresh nonce; Apple embeds its
    /// SHA-256 in the identity token so the backend can reject replayed tokens.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        pendingNonce = nonce
        request.requestedScopes = []
        request.nonce = Self.sha256(nonce)
    }

    func handle(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case .failure(let error):
            pendingNonce = nil
            if let code = (error as? ASAuthorizationError)?.code, code == .canceled { return }
            lastError = "Sign in with Apple didn't finish. Try again."
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let identityToken = String(data: tokenData, encoding: .utf8)
            else {
                lastError = "Apple didn't return a sign-in token."
                return
            }
            let code = BackendCapabilities.appleTokenRevocation
                ? credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) } : nil
            let appleUser = credential.user
            let nonce = pendingNonce
            pendingNonce = nil
            Task { await self.exchange(identityToken: identityToken, authorizationCode: code, nonce: nonce, appleUser: appleUser) }
        }
    }

    private func exchange(identityToken: String, authorizationCode: String?, nonce: String?, appleUser: String) async {
        state = .signingIn
        lastError = nil
        do {
            let body = AppleSignInRequest(identityToken: identityToken, authorizationCode: authorizationCode, nonce: nonce)
            var endpoint = try Endpoint.json(.post, AuthPaths.apple, body: body)
            endpoint.requiresAuth = false
            let response: TokenResponse = try await api.send(endpoint)
            let session = response.tokens(method: "apple")
            try await api.store(session)
            tokens.setAppleUserID(appleUser)
            state = .signedIn(userID: session.userID, method: "apple")
        } catch {
            state = .signedOut
            lastError = APIError.from(error).userMessage
        }
    }

    /// Fresh authorization code for account deletion, so the backend can revoke the Apple link
    /// (used once `BackendCapabilities.appleTokenRevocation` is on). Nil if Apple returned none.
    static func authorizationCode(from result: Result<ASAuthorization, any Error>) -> String? {
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return nil }
        return credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
    }

    // MARK: Debug sign in

    #if DEBUG
    /// Development only, compiled out of release builds. The backend must also refuse this
    /// route outside development.
    func debugSignIn() async {
        state = .signingIn
        lastError = nil
        do {
            var endpoint = try Endpoint.json(.post, AuthPaths.debug, body: DebugSignInRequest(handle: "ios-simulator"))
            endpoint.requiresAuth = false
            let response: TokenResponse = try await api.send(endpoint)
            let session = response.tokens(method: "debug")
            try await api.store(session)
            state = .signedIn(userID: session.userID, method: "debug")
        } catch {
            state = .signedOut
            lastError = APIError.from(error).userMessage
        }
    }
    #endif

    // MARK: Sign out

    /// Ends the session locally (and on the server when reachable). Keychain items are removed.
    func signOut(callServer: Bool = true) async {
        if callServer, let refresh = await api.currentTokens?.refreshToken,
           var endpoint = try? Endpoint.json(.post, AuthPaths.signOut, body: RefreshRequest(refreshToken: refresh)) {
            endpoint.requiresAuth = false
            endpoint.timeout = 8
            try? await api.sendIgnoringResponse(endpoint)
        }
        await api.clearSession()
        tokens.clearAll()
        state = .signedOut
        onSignedOut?()
    }

    /// The API rejected the session (refresh failed). Local state follows.
    func sessionExpired() {
        guard isSignedIn else { return }
        tokens.clearAll()
        state = .signedOut
        lastError = "Your session ended. Sign in again."
        onSignedOut?()
    }

    // MARK: Nonce helpers

    static func randomNonce(length: Int = 32) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<length).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// `AppleSignIn` on the server is strict (unknown keys are a 422), so `authorization_code` is
/// only sent once the backend accepts it (`BackendCapabilities.appleTokenRevocation`).
struct AppleSignInRequest: Encodable, Sendable {
    var identityToken: String
    var authorizationCode: String?
    var nonce: String?

    enum CodingKeys: String, CodingKey {
        case identityToken = "identity_token", authorizationCode = "authorization_code", nonce
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(identityToken, forKey: .identityToken)
        try c.encodeIfPresent(nonce, forKey: .nonce)
        if BackendCapabilities.appleTokenRevocation { try c.encodeIfPresent(authorizationCode, forKey: .authorizationCode) }
    }
}

struct DebugSignInRequest: Encodable, Sendable {
    var handle: String
}
