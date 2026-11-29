import SwiftUI

/// Privacy summary and controls. Push it inside an existing NavigationStack (the Profile sheet)
/// or wrap it in one when presenting it as a sheet (the Coach tab does).
struct PrivacyCenterView: View {
    @Environment(AIServices.self) private var ai
    let host: PrivacyHost
    @State private var confirmSignOut = false

    private var policyURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "FORMPrivacyPolicyURL") as? String)
            .flatMap { $0.isEmpty ? nil : URL(string: $0) }
            .flatMap { $0.scheme == "https" ? $0 : nil }
    }

    var body: some View {
        Form {
            Section {
                SummaryRow(title: "On this iPhone",
                           detail: "Your profile, meals, weigh-ins and Apple Health data. Not backed up to iCloud.")
                SummaryRow(title: "FORM's server",
                           detail: ai.auth.isSignedIn
                               ? "Your account, coach memory and suggestions, plus anything you allow below."
                               : "Nothing yet. You're not signed in.")
                SummaryRow(title: "OpenAI",
                           detail: !ai.consent.allowsAI
                               ? "Nothing. AI sharing is off."
                               : ai.route == .direct
                                   ? "Your coach messages, scanned photos and the data you allow, sent from this iPhone with your key."
                                   : "Your coach messages, scanned photos and the summaries you allow.")
                SummaryRow(title: "Never", detail: "Ads, tracking, data brokers or selling your data.")
            } header: {
                Text("Where your data goes")
            }

            Section {
                NavigationLink {
                    ConsentSettingsView()
                } label: {
                    LabeledContent("AI sharing", value: ai.consent.allowsAI ? "On" : "Off")
                }
                .accessibilityIdentifier("privacy.aiSharing")
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })

                NavigationLink {
                    OpenAIKeySettingsView()
                } label: {
                    LabeledContent("Your API key", value: ai.openAI.maskedKey ?? "None")
                }
                .accessibilityIdentifier("privacy.openAIKey")
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })

                if ai.auth.isSignedIn {
                    NavigationLink("Coach memory") { MemoryView() }
                        .accessibilityIdentifier("privacy.memory")
                        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                    NavigationLink("Suggestion history") { ProposalHistoryView() }
                        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                }
            } header: {
                Text("Coach")
            }

            Section {
                NavigationLink("Export your data") { DataExportView(host: host) }
                    .accessibilityIdentifier("privacy.export")
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                NavigationLink {
                    AccountDeletionView(host: host)
                } label: {
                    Text(ai.auth.isSignedIn ? "Delete account and data" : "Delete my data")
                        .foregroundStyle(Palette.attention)
                }
                .accessibilityIdentifier("privacy.delete")
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            } header: {
                Text("Your data")
            }

            Section {
                Text("To change what FORM reads, open Health, tap your picture, then Privacy, Apps, FORM.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                if let policyURL {
                    Link("Privacy policy", destination: policyURL)
                        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                }
                if ai.auth.isSignedIn {
                    Button("Sign out") {
                        Haptics.tap()
                        confirmSignOut = true
                    }
                        .accessibilityIdentifier("privacy.signOut")
                }
            } header: {
                Text("Apple Health and account")
            }
        }
        .tint(Palette.panelAccent)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Sign out of FORM?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Haptics.warning()
                Task { await ai.auth.signOut() }
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Your logs stay on this iPhone. Sign in again to use the coach.")
        }
    }
}

private struct SummaryRow: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).textStyle(.headline).foregroundStyle(Palette.ink)
            Text(detail).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }
}
