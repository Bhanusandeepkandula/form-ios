import SwiftUI
import UIKit
import FormCore

/// Paste, check and save an OpenAI API key. The key is checked live with `GET /v1/models`
/// and saved to the Keychain only when OpenAI accepts it (or, when the check can't finish,
/// after the person chooses to save it unchecked). The field is a SecureField and the key is
/// never shown again, only `sk-…abcd`.
struct OpenAIKeyEntry: View {
    @Environment(AIServices.self) private var ai
    var onSaved: (@MainActor () -> Void)? = nil

    @State private var draft = ""
    @State private var state: EntryState = .idle
    @FocusState private var focused: Bool

    enum EntryState: Equatable {
        case idle, checking
        case problem(String)
        /// The check couldn't finish; offer to save anyway.
        case unchecked(String)
    }

    private var isChecking: Bool { state == .checking }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Image(systemName: "key.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.inkSecondary)
                    .accessibilityHidden(true)
                SecureField("sk-…", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .focused($focused)
                    .submitLabel(.go)
                    .onSubmit { verify() }
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("OpenAI API key")
                    .accessibilityIdentifier("openai.key.field")
                Button(action: paste) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.panelAccent)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Paste key")
                .accessibilityIdentifier("openai.key.paste")
            }
            .padding(.leading, Space.s)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.elevated))

            switch state {
            case .problem(let message):
                Label(message, systemImage: "xmark.octagon.fill")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.attention)
                    .accessibilityIdentifier("openai.key.problem")
            case .unchecked(let message):
                Label(message, systemImage: "wifi.exclamationmark")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            case .checking:
                HStack(spacing: Space.xs) {
                    ProgressView().controlSize(.small)
                    Text("Checking with OpenAI").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityElement(children: .combine)
            case .idle:
                EmptyView()
            }

            PrimaryButton(title: "Verify", isEnabled: !isChecking && !draft.isEmpty) { verify() }
                .accessibilityIdentifier("openai.key.verify")
            if case .unchecked = state {
                SecondaryButton(title: "Save without checking") { verify(saveIfUnchecked: true) }
                    .accessibilityIdentifier("openai.key.saveUnchecked")
            }
        }
        .animation(Motion.number, value: state)
    }

    private func paste() {
        Haptics.tap()
        guard let string = UIPasteboard.general.string else { return }
        draft = OpenAIKeyFormat.normalize(string)
        state = .idle
    }

    private func verify(saveIfUnchecked: Bool = false) {
        let key = OpenAIKeyFormat.normalize(draft)
        if let problem = OpenAIKeyFormat.problem(key) {
            Haptics.error()
            state = .problem(OpenAIKeyFormat.message(for: problem))
            return
        }
        focused = false
        state = .checking
        Task {
            let result = await ai.addOpenAIKey(key, saveIfUnchecked: saveIfUnchecked)
            switch result {
            case .valid:
                saved()
            case .rejected:
                Haptics.error()
                state = .problem("OpenAI didn't accept this key.")
            case .unknown(let failure):
                if saveIfUnchecked {
                    saved()
                } else {
                    Haptics.error()
                    state = .unchecked(failure.userMessage)
                }
            }
        }
    }

    private func saved() {
        Haptics.success()
        draft = ""
        state = .idle
        onSaved?()
    }
}

/// Verified, not accepted, or not checked yet.
struct OpenAIKeyStatusLabel: View {
    let status: OpenAIKeyStore.Status

    var body: some View {
        Label(title, systemImage: symbol)
            .textStyle(.footnote)
            .foregroundStyle(tint)
            .symbolRenderingMode(.hierarchical)
            .symbolEffect(.bounce, value: status)
            .accessibilityIdentifier("openai.key.status")
    }

    private var title: String {
        switch status {
        case .valid: "Verified"
        case .rejected: "Not accepted by OpenAI"
        case .unchecked: "Not checked yet"
        }
    }

    private var symbol: String {
        switch status {
        case .valid: "checkmark.seal.fill"
        case .rejected: "xmark.octagon.fill"
        case .unchecked: "questionmark.circle"
        }
    }

    private var tint: Color {
        switch status {
        case .valid: Palette.success
        case .rejected: Palette.attention
        case .unchecked: Palette.inkSecondary
        }
    }
}

/// Link-style note that opens three short facts about the key.
struct KeyStorageNote: View {
    @Environment(\.surfaceTone) private var tone
    @State private var showDetails = false

    var body: some View {
        Button {
            Haptics.tap()
            showDetails = true
        } label: {
            Label("Stored only in this iPhone's Keychain", systemImage: "lock.fill")
                .textStyle(.footnote)
                .foregroundStyle(tone.accent)
                .frame(minHeight: Size.minTouch, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityHint("Shows how your key and data are handled")
        .accessibilityIdentifier("openai.key.storageNote")
        .popover(isPresented: $showDetails) {
            VStack(alignment: .leading, spacing: Space.s) {
                fact("iphone", "Your key stays on this iPhone and goes only to OpenAI.")
                fact("creditcard", "Usage is billed to your OpenAI account.")
                fact("hand.raised", "Health data is sent only if you allow it in Privacy.")
            }
            .padding(Space.m)
            .frame(idealWidth: 300)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: symbol).foregroundStyle(Palette.panelAccent).frame(width: 22).accessibilityHidden(true)
            Text(text).textStyle(.callout).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The Coach tab when there's no FORM server and no key yet: hero, key field, one line on
/// where the key lives, and a link to get one.
struct CoachKeySetupView: View {
    private static let keysPage = URL(string: "https://platform.openai.com/api-keys")!

    var body: some View {
        CoachHeroLayout(title: "Add your OpenAI key", identifier: "coach.keySetup") {
            VStack(alignment: .leading, spacing: Space.s) {
                OpenAIKeyEntry()
            }
            .tone(.panel)
            .padding(Space.l - Space.xxs)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))

            KeyStorageNote()

            Link(destination: Self.keysPage) {
                Label("Get a key", systemImage: "arrow.up.right")
                    .textStyle(.callout)
                    .foregroundStyle(Palette.onCanvas)
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            .accessibilityHint("Opens OpenAI's API keys page")
            .accessibilityIdentifier("openai.key.getKey")
        }
    }
}

/// Key settings: status, replace, remove, model and route. Push it inside a NavigationStack.
struct OpenAIKeySettingsView: View {
    @Environment(AIServices.self) private var ai
    @State private var replacing = false
    @State private var confirmRemove = false
    @State private var checking = false
    @State private var checkMessage: String?

    private var keys: OpenAIKeyStore { ai.openAI }

    var body: some View {
        Form {
            // Apple's model on this iPhone comes first; the key is only for harder questions.
            Section {
                Label(ai.hasOnDeviceModel ? "Ready on this iPhone" : (OnDeviceAI.unavailableReason ?? "Not available"),
                      systemImage: ai.hasOnDeviceModel ? "checkmark.circle.fill" : "iphone.slash")
                    .textStyle(.body)
                    .accessibilityIdentifier("keySettings.onDevice")
            } header: {
                Text("Apple Intelligence")
            } footer: {
                Text(ai.hasOnDeviceModel
                     ? "The coach, Describe it and recipes run on this iPhone first, and nothing leaves it. Your OpenAI key is only used when a question needs more."
                     : "Without it, the coach, Describe it and recipes use your OpenAI key.")
            }
            Section {
                if keys.hasKey && !replacing {
                    HStack(spacing: Space.s) {
                        SymbolTile(symbol: "key.fill", size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(keys.maskedKey ?? "sk-…")
                                .textStyle(.body)
                                .monospaced()
                                .accessibilityLabel("Key ending in \(String((keys.maskedKey ?? "").suffix(4)))")
                            OpenAIKeyStatusLabel(status: keys.status)
                        }
                        Spacer(minLength: 0)
                        if checking { ProgressView().controlSize(.small) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("openai.key.saved")
                    if let checkMessage {
                        Text(checkMessage).textStyle(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        Haptics.tap()
                        recheck()
                    } label: { Label("Check again", systemImage: "arrow.clockwise") }
                        .disabled(checking)
                        .accessibilityIdentifier("openai.key.recheck")
                    Button {
                        Haptics.tap()
                        replacing = true
                    } label: { Label("Replace key", systemImage: "arrow.triangle.2.circlepath") }
                        .accessibilityIdentifier("openai.key.replace")
                    Button(role: .destructive) {
                        Haptics.tap()
                        confirmRemove = true
                    } label: { Label("Remove key", systemImage: "trash") }
                        .accessibilityIdentifier("openai.key.remove")
                } else {
                    OpenAIKeyEntry(onSaved: { replacing = false })
                        .padding(.vertical, Space.xs)
                    if replacing {
                        Button("Keep current key") {
                            Haptics.tap()
                            replacing = false
                        }
                    }
                }
            } header: {
                Text("API key")
            } footer: {
                KeyStorageNote()
            }

            Section {
                Picker("Coach model", selection: Binding(get: { keys.modelID }, set: { id in
                    guard id != keys.modelID else { return }
                    Haptics.selection()
                    keys.setModel(id)
                })) {
                    ForEach(OpenAIModelChoice.options) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("openai.model")
            } header: {
                Text("Coach model")
            } footer: {
                Text(modelFooter)
            }

            if ai.isConfigured {
                Section {
                    Toggle("Use my key instead of FORM's server",
                           isOn: Binding(get: { keys.preferDirect }, set: { on in
                               Haptics.selection()
                               keys.setPreferDirect(on)
                           }))
                        .accessibilityIdentifier("openai.preferDirect")
                } footer: {
                    Text("With your key the coach gives advice only. Plan suggestions need FORM's server.")
                }
            }

            Section {
                Label("Health data goes only with your sharing choices.", systemImage: "hand.raised")
                Label("Chats stay on this iPhone, not in iCloud.", systemImage: "iphone")
            } header: {
                Text("Privacy")
            }
            .textStyle(.subheadline)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("OpenAI API key")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Remove your key?", isPresented: $confirmRemove) {
            Button("Remove key", role: .destructive) {
                Haptics.warning()
                ai.removeOpenAIKey()
            }
                .accessibilityIdentifier("openai.key.remove.confirm")
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("The coach stops until you add a key again.")
        }
    }

    private var modelFooter: String {
        let standard = OpenAIModelChoice.options.first { $0.id == OpenAIModelChoice.standardID }?.detail ?? ""
        let lite = OpenAIModelChoice.options.first { $0.id == OpenAIModelChoice.liteID }?.detail ?? ""
        var text = "Standard: \(standard.lowercased()). Lite: \(lite.lowercased()). Usage with your key is billed to your OpenAI account. Photo scans and meal descriptions always use Standard, so what you log is right."
        if ai.isConfigured { text += " FORM's server uses the same choice." }
        return text
    }

    private func recheck() {
        checking = true
        checkMessage = nil
        Task {
            let result = await ai.recheckOpenAIKey()
            checking = false
            switch result {
            case .valid?: Haptics.success()
            case .unknown(let failure)?:
                Haptics.error()
                checkMessage = failure.userMessage
            case .rejected?, nil: Haptics.error()
            }
        }
    }
}
