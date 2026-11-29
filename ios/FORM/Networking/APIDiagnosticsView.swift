#if DEBUG
import SwiftUI

/// Development API diagnostics (brief section 15). Compiled into debug builds only.
struct APIDiagnosticsView: View {
    @Environment(AIServices.self) private var ai
    @Environment(\.dismiss) private var dismiss
    @State private var override = UserDefaults.standard.string(forKey: APIConfig.debugOverrideKey) ?? ""
    @State private var ping: String?
    @State private var pending: [PendingMutation] = []

    var body: some View {
        Form {
            Section("Backend") {
                LabeledContent("Base URL", value: ai.api.config?.baseURL.absoluteString ?? "Not set")
                TextField("Override, e.g. http://localhost:8000", text: $override)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Save override") {
                    let trimmed = override.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty {
                        UserDefaults.standard.removeObject(forKey: APIConfig.debugOverrideKey)
                    } else {
                        UserDefaults.standard.set(trimmed, forKey: APIConfig.debugOverrideKey)
                    }
                    ping = "Saved. Relaunch the app to use it."
                }
                Button("Check health") { Task { await checkHealth() } }
                if let ping { Text(ping).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("State") {
                LabeledContent("Network", value: ai.network.isOnline ? "Online" : "Offline")
                LabeledContent("Signed in", value: ai.auth.isSignedIn ? (ai.auth.isAppleAccount ? "Apple" : "Debug") : "No")
                LabeledContent("AI sharing", value: ai.consent.allowsAI ? "On" : "Off")
                LabeledContent("Queued changes", value: "\(pending.count)")
                ForEach(pending) { item in
                    LabeledContent(item.label, value: "\(item.method.rawValue), tries \(item.attempts)")
                        .font(.footnote)
                }
                Button("Sync queued changes") { Task { await ai.syncPending(); pending = await ai.queue.pending } }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("API diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { pending = await ai.queue.pending }
    }

    private func checkHealth() async {
        var endpoint = Endpoint.get("/healthz")
        endpoint.requiresAuth = false
        endpoint.timeout = 8
        do {
            _ = try await ai.api.sendData(endpoint)
            ping = "Backend answered."
        } catch {
            ping = APIError.from(error).userMessage
        }
    }
}
#endif
