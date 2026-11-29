import SwiftUI
import AuthenticationServices

/// Account and data deletion (App Review 5.1.1(v)). One confirmation, then
/// `DELETE /v1/account?confirm=true`, then everything on this iPhone: Keychain, consent, coach
/// cache, offline queue, SwiftData logs and the profile file.
///
/// Sign in with Apple revocation needs the server to call Apple's `/auth/revoke`. When the
/// backend supports it (`BackendCapabilities.appleTokenRevocation`), Apple accounts get one
/// extra Apple confirmation that hands the server a fresh authorization code for that call.
struct AccountDeletionView: View {
    @Environment(AIServices.self) private var ai
    let host: PrivacyHost

    @State private var confirming = false
    @State private var showAppleStep = false
    @State private var phase: Phase = .idle

    enum Phase: Equatable { case idle, deleting, failed(String) }

    private var signedIn: Bool { ai.auth.isSignedIn }

    var body: some View {
        Form {
            Section {
                if signedIn {
                    Text("Your FORM account, coach memory, conversations and suggestions")
                    if ai.auth.isAppleAccount { Text("FORM's link to your Apple ID") }
                }
                Text("Your profile, meals and weigh-ins on this iPhone")
                Text("Your AI sharing choices and sign-in details on this iPhone")
            } header: {
                Text("What gets deleted")
            } footer: {
                if !signedIn {
                    Text("You're signed out. Sign in from the Coach tab first if you also want your FORM account deleted.")
                }
            }

            Section {
                Text("Apple Health data. Manage it in the Health app.")
                if ai.auth.isAppleAccount, !BackendCapabilities.appleTokenRevocation {
                    Text("To also remove FORM from your Apple ID, open Settings, your name, Sign in with Apple.")
                }
            } header: {
                Text("What stays")
            }

            Section {
                NavigationLink("Export your data first") { DataExportView(host: host) }
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            }

            Section {
                Button(role: .destructive) {
                    Haptics.tap()
                    confirming = true
                } label: {
                    HStack {
                        Text(signedIn ? "Delete account and data" : "Delete my data")
                        if phase == .deleting { Spacer(); ProgressView() }
                    }
                }
                .disabled(phase == .deleting)
                .accessibilityIdentifier("privacy.delete.start")
            } footer: {
                if case .failed(let message) = phase {
                    Text(message).foregroundStyle(Palette.attention)
                }
            }
        }
        .navigationTitle(signedIn ? "Delete account" : "Delete data")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(signedIn ? "Delete your account and data?" : "Delete your data?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                Haptics.warning()
                proceed()
            }
                .accessibilityIdentifier("deletion.confirm")
            Button("Cancel", role: .cancel) { Haptics.tap() }
                .accessibilityIdentifier("deletion.cancel")
        } message: {
            Text("This can't be undone.")
        }
        .sheet(isPresented: $showAppleStep) {
            AppleConfirmStep { code in
                showAppleStep = false
                Task { await delete(appleAuthorizationCode: code) }
            } onCancel: {
                showAppleStep = false
            }
            .formSheet(detents: [.medium])
        }
    }

    private func proceed() {
        if signedIn, ai.auth.isAppleAccount, BackendCapabilities.appleTokenRevocation {
            showAppleStep = true
        } else {
            Task { await delete(appleAuthorizationCode: nil) }
        }
    }

    private func delete(appleAuthorizationCode: String?) async {
        phase = .deleting
        if signedIn {
            do {
                var endpoint = Endpoint(method: .delete, path: PrivacyPaths.account,
                                        query: [URLQueryItem(name: "confirm", value: "true")])
                if let appleAuthorizationCode {
                    endpoint.body = try JSONCoding.encoder().encode(AccountDeletionRequest(appleAuthorizationCode: appleAuthorizationCode))
                    endpoint.contentType = "application/json"
                }
                endpoint.timeout = 30
                try await ai.api.sendIgnoringResponse(endpoint)
            } catch {
                let mapped = APIError.from(error)
                switch mapped {
                case .notFound:
                    break // already gone on the server; finish locally
                case _ where mapped.isConnectivity:
                    phase = .failed("Deleting your account needs a connection. Nothing was deleted.")
                    Haptics.error()
                    return
                default:
                    ai.handle(mapped)
                    phase = .failed("\(mapped.userMessage) Nothing was deleted.")
                    Haptics.error()
                    return
                }
            }
        }
        await ai.eraseLocalAIData()
        Haptics.success()
        host.deleteLocalData() // the app returns to onboarding
        phase = .idle
    }
}

struct AccountDeletionRequest: Encodable, Sendable {
    var appleAuthorizationCode: String?
    enum CodingKeys: String, CodingKey { case appleAuthorizationCode = "apple_authorization_code" }
}

/// Re-confirms with Apple to get a fresh authorization code for token revocation.
private struct AppleConfirmStep: View {
    @Environment(\.colorScheme) private var colorScheme
    let onConfirmed: @MainActor (String?) -> Void
    let onCancel: @MainActor () -> Void
    @State private var appleFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Confirm with Apple").textStyle(.title).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("This lets FORM remove its link to your Apple ID as it deletes your account.")
                    .textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            SignInWithAppleButton(.continue) { request in
                Haptics.tap()
                request.requestedScopes = []
            } onCompletion: { result in
                if case .failure(let error) = result {
                    if (error as? ASAuthorizationError)?.code == .canceled { return }
                    Haptics.error()
                    appleFailed = true
                    return
                }
                onConfirmed(AuthManager.authorizationCode(from: result))
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 50)
            .accessibilityIdentifier("deletion.apple")

            if appleFailed {
                Text("Apple couldn't confirm. You can still delete, and FORM's server will remove the link itself.")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                Button("Delete without Apple confirmation", role: .destructive) {
                    Haptics.warning()
                    onConfirmed(nil)
                }
                .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            }
            Button("Cancel", role: .cancel) {
                Haptics.tap()
                onCancel()
            }
                .frame(maxWidth: .infinity, minHeight: Size.minTouch)
        }
        .padding(Space.gutter)
    }
}
