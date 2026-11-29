import SwiftUI

/// Two exports: a JSON file built on this iPhone (works offline) and, when signed in, the
/// server-side account export (`POST /v1/data/export`).
struct DataExportView: View {
    @Environment(AIServices.self) private var ai
    let host: PrivacyHost

    @State private var localFile: URL?
    @State private var localError: String?
    @State private var remote: RemoteState = .idle

    enum RemoteState: Equatable {
        case idle, working
        case file(URL)
        case link(URL)
        case preparing
        case failed(String)
    }

    var body: some View {
        Form {
            Section {
                if let localFile {
                    ShareLink(item: localFile) {
                        Label("Share export file", systemImage: "square.and.arrow.up")
                    }
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                    .accessibilityIdentifier("export.local.share")
                } else {
                    Button("Create export file") {
                        Haptics.press()
                        buildLocal()
                    }
                        .accessibilityIdentifier("export.local.create")
                }
                if let localError {
                    Text(localError).textStyle(.footnote).foregroundStyle(Palette.attention)
                }
            } header: {
                Text("On this iPhone")
            } footer: {
                Text("A JSON file with your profile, meals, weigh-ins, AI sharing choices and coach history.")
            }

            if ai.auth.isSignedIn {
                Section {
                    remoteRow
                } header: {
                    Text("Your FORM account")
                } footer: {
                    Text("Coach memory, conversations and suggestions stored on FORM's server.")
                }
            }
        }
        .navigationTitle("Export your data")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var remoteRow: some View {
        switch remote {
        case .idle:
            Button("Request account export") {
                Haptics.press()
                Task { await requestRemote() }
            }
                .accessibilityIdentifier("export.remote.request")
        case .working:
            HStack(spacing: Space.xs) {
                ProgressView()
                Text("Preparing your export")
            }
        case .file(let url):
            ShareLink(item: url) { Label("Share account export", systemImage: "square.and.arrow.up") }
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        case .link(let url):
            Link(destination: url) { Label("Download account export", systemImage: "arrow.down.circle") }
                .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            Text("The link expires soon. Download it now.").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        case .preparing:
            Text("FORM is preparing it. Check back here in a few minutes.")
            Button("Check again") {
                Haptics.tap()
                Task { await requestRemote() }
            }
        case .failed(let message):
            Text(message).foregroundStyle(Palette.attention)
            Button("Try again") {
                Haptics.tap()
                Task { await requestRemote() }
            }
        }
    }

    private func buildLocal() {
        var export = host.localExport()
        export.aiConsent = ai.consent.consent
        export.coachMemoryEnabled = ai.coach.memoryEnabled
        export.coachMessages = ai.coach.messages + ai.directCoach.messages
        export.proposalHistory = ai.coach.history
        do {
            localFile = try export.write()
            localError = nil
            Haptics.success()
        } catch {
            Haptics.error()
            localError = "Couldn't create the file. Check free space and try again."
        }
    }

    private func requestRemote() async {
        remote = .working
        do {
            let data = try await ai.api.sendData(Endpoint.mutation(.post, PrivacyPaths.export))
            remote = Self.interpret(data)
            if case .failed = remote { Haptics.error() } else { Haptics.success() }
        } catch {
            let mapped = APIError.from(error)
            ai.handle(mapped)
            remote = .failed(mapped.userMessage)
            Haptics.error()
        }
    }

    /// Accepts `{download_url|url, status}` or the export JSON itself.
    static func interpret(_ data: Data) -> RemoteState {
        let json = try? JSONCoding.decoder().decode(JSONValue.self, from: data)
        if let link = (json?["download_url"] ?? json?["url"])?.stringValue, let url = URL(string: link), url.scheme == "https" {
            return .link(url)
        }
        if let status = json?["status"]?.stringValue, ["queued", "pending", "processing", "accepted"].contains(status) {
            return .preparing
        }
        guard json != nil, !data.isEmpty else { return .failed("The server didn't return an export.") }
        let url = FileManager.default.temporaryDirectory.appending(path: "exports", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let file = url.appending(path: "FORM-account-export.json")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            return .file(file)
        } catch {
            return .failed("Couldn't save the export on this iPhone.")
        }
    }
}

enum PrivacyPaths {
    static let export = "/v1/data/export"
    static let account = "/v1/account"
}
