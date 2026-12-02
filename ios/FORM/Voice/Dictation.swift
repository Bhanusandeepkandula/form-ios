import AVFoundation
import Speech
import SwiftUI
import UIKit

/// Speech to text for the mic buttons beside text fields. On-device recognition when the phone
/// supports it for the current language; audio is never stored. Stops on a second tap, on a final
/// result, or after a minute (the recognizer's own limit).
@MainActor
@Observable
final class Dictation {
    enum Status: Equatable { case idle, listening, denied, failed(String) }

    private(set) var status: Status = .idle
    private(set) var transcript = ""

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?

    var isListening: Bool { status == .listening }

    func start() async {
        guard status != .listening else { return }
        transcript = ""
        guard await Self.speechAllowed(), await AVAudioApplication.requestRecordPermission() else {
            status = .denied
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            status = .failed("Voice input isn't available right now.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            request.taskHint = .dictation
            // Food and fitness words it would otherwise mishear ("pesarattu", "chaas", "ragi").
            request.contextualStrings = Self.vocabulary
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }

            let engine = AVAudioEngine()
            Self.installTap(on: engine.inputNode, feeding: request)
            engine.prepare()
            try engine.start()

            self.engine = engine
            self.request = request
            self.task = Self.recognize(recognizer, request: request, owner: self)
            status = .listening
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { self?.stop() }
            }
        } catch {
            teardown()
            status = .failed("Couldn't start the microphone.")
        }
    }

    func stop() {
        guard status == .listening else { return }
        request?.endAudio()
        teardown()
        status = .idle
    }

    /// Called from the recognizer callback, hopped to the main actor.
    fileprivate func receive(_ text: String?, isFinal: Bool, failed: Bool) {
        if let text { transcript = text }
        if isFinal || failed {
            teardown()
            if status == .listening { status = .idle }
        }
    }

    private func teardown() {
        timeout?.cancel()
        timeout = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        task?.finish()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Formed outside the main actor on purpose: the audio tap and the recognizer call back on
    // their own threads, and a main-actor closure there would trap under Swift 6.
    private nonisolated static func installTap(on input: AVAudioInputNode, feeding request: SFSpeechAudioBufferRecognitionRequest) {
        nonisolated(unsafe) let request = request
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest, owner: Dictation) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in owner.receive(text, isFinal: isFinal, failed: failed) }
        }
    }

    private nonisolated static func speechAllowed() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    /// Words people say when they log a meal or talk to the coach, weighted by the recogniser.
    /// Apple suggests keeping this list to about a hundred phrases.
    static let vocabulary: [String] = [
        "roti", "chapati", "phulka", "paratha", "aloo paratha", "puri", "naan", "kulcha", "bhatura",
        "dal", "moong dal", "toor dal", "masoor dal", "chana dal", "dal tadka", "dal makhani", "pappu", "sambar", "rasam",
        "idli", "dosa", "masala dosa", "uttapam", "pesarattu", "upma", "poha", "pongal", "vada", "medu vada", "appam",
        "biryani", "pulao", "khichdi", "curd rice", "lemon rice", "jeera rice", "bisi bele bath",
        "chole", "rajma", "kadhi", "palak paneer", "paneer", "paneer bhurji", "aloo gobi", "bhindi", "baingan bharta",
        "chicken curry", "butter chicken", "chicken tikka", "tandoori chicken", "egg curry", "egg bhurji", "omelette",
        "fish curry", "fish fry", "mutton curry", "keema", "kebab", "prawns",
        "poriyal", "kootu", "avial", "thoran", "kurma", "korma", "raita", "pickle", "papad", "chutney",
        "curd", "dahi", "buttermilk", "chaas", "lassi", "ghee", "chai", "filter coffee",
        "samosa", "pakora", "bhaji", "dhokla", "khakhra", "chakli", "murukku", "bhel puri", "pani puri",
        "ragi", "jowar", "bajra", "millet", "oats", "muesli", "sprouts", "makhana",
        "jalebi", "gulab jamun", "laddu", "halwa", "kheer", "payasam", "rasgulla",
        "katori", "protein shake", "whey", "steps", "walk",
    ]
}

/// Round mic button that types into `text`. What is spoken is appended after the text already in
/// the field. Tap to start (press haptic), tap again to stop (tap haptic). The icon animates while
/// listening. Denied permission offers a shortcut to Settings.
struct VoiceInputButton: View {
    @Binding var text: String
    var size: CGFloat = 44

    @State private var dictation = Dictation()
    @State private var prefix = ""
    @State private var showDenied = false
    @Environment(\.surfaceTone) private var tone
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if dictation.isListening {
                Haptics.tap()
                dictation.stop()
            } else {
                Haptics.press()
                prefix = text.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { await dictation.start() }
            }
        } label: {
            Image(systemName: dictation.isListening ? "waveform" : "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(dictation.isListening ? tone.onAccent : tone.ink)
                .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .background(Circle().fill(dictation.isListening ? tone.accent : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dictation.isListening ? "Stop dictation" : "Dictate")
        .onChange(of: dictation.transcript) { _, spoken in
            guard !spoken.isEmpty else { return }
            text = prefix.isEmpty ? spoken : prefix + " " + spoken
        }
        .onChange(of: dictation.status) { _, status in
            switch status {
            case .denied: Haptics.error(); showDenied = true
            case .failed: Haptics.error()
            default: break
            }
        }
        .onDisappear { dictation.stop() }
        .alert("Allow microphone and speech", isPresented: $showDenied) {
            Button("Open Settings") {
                Haptics.tap()
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Not now", role: .cancel) { Haptics.tap() }
        } message: {
            Text("FORM needs the microphone and speech recognition to type what you say.")
        }
    }
}
