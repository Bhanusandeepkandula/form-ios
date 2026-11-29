import SwiftUI
import FormCore

/// Bedtime, before a tracked night: the smart alarm window, sound detection, clips (off by
/// default) and where to put the phone. Start plays press; the night screen opens once the sheet
/// is gone. Choices are remembered for the next night.
struct NightSetupSheet: View {
    let profile: Profile?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.surfaceTone) private var tone
    @AppStorage("night.alarmOn") private var alarmOn = true
    /// Minutes after midnight; -1 follows the wake time in your profile.
    @AppStorage("night.wakeBy") private var wakeBy = -1
    @AppStorage("night.windowLength") private var windowLength = 30
    @AppStorage("night.soundDetection") private var soundDetection = true
    @AppStorage("night.keepClips") private var keepClips = false
    @State private var isStarting = false

    private static let lengths = [15, 30, 45]
    /// Lines a footnote up with its GroupedPanel's title: the panel's inset plus the title's.
    private static let footnoteInset = Space.xxs + 2 + Space.s

    private var wakeMinutes: Int { wakeBy >= 0 ? wakeBy : (profile?.wakeMinutes ?? 7 * 60) }

    private var window: WakeWindow {
        WakeWindow.next(wakeBy: wakeMinutes, length: windowLength, after: .now, calendar: .current)
    }

    private var wakeTime: Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(wakeMinutes) * 60)
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            wakeBy = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    headline
                    alarmSection
                    soundSection
                    tip
                }
                .padding(Space.gutter)
            }
            .bottomBar {
                PrimaryButton(title: "Start night", systemImage: "moon.stars.fill", isEnabled: !isStarting) { start() }
                    .accessibilityIdentifier("night.start")
            }
            .navigationTitle("Start night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                    .disabled(isStarting)
                }
            }
        }
        // While the microphone and alarm prompts are up, a swipe down would open the night
        // screen before the night is running, where Hold to end can't end it.
        .interactiveDismissDisabled(isStarting)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: alarmOn ? Self.range(window) : "No alarm", style: .numeralLarge)
            Text(alarmOn ? "Smart alarm window" : "Wake up on your own")
                .textStyle(.subheadline)
                .foregroundStyle(tone.ink2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("night.window")
    }

    private var alarmSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            GroupedPanel("Smart alarm") {
                Toggle(isOn: $alarmOn.animation(Motion.tap)) {
                    Label("Smart alarm", systemImage: "alarm.fill").textStyle(.body)
                }
                .frame(minHeight: 52)
                .accessibilityIdentifier("night.alarm")
                if alarmOn {
                    DatePicker(selection: wakeTime, displayedComponents: .hourAndMinute) {
                        Label("Wake by", systemImage: "sunrise.fill").textStyle(.body)
                    }
                    .frame(minHeight: 52)
                    .accessibilityIdentifier("night.wakeBy")
                    Picker("Window", selection: $windowLength) {
                        ForEach(Self.lengths, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 52)
                    .accessibilityIdentifier("night.windowLength")
                }
            }
            Text(alarmOn ? Self.alarmNote : "No alarm tonight. FORM tracks until you hold to end.")
                .textStyle(.footnote)
                .foregroundStyle(tone.ink2)
                .padding(.horizontal, Self.footnoteInset)
        }
        .onChange(of: alarmOn) { Haptics.selection() }
        .onChange(of: windowLength) { Haptics.selection() }
    }

    private var soundSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            GroupedPanel("Sounds") {
                Toggle(isOn: $soundDetection.animation(Motion.tap)) {
                    Label("Sound detection", systemImage: "waveform").textStyle(.body)
                }
                .frame(minHeight: 52)
                .accessibilityIdentifier("night.sound")
                Toggle(isOn: $keepClips) {
                    Label("Keep clips of sounds", systemImage: "record.circle").textStyle(.body)
                }
                .frame(minHeight: 52)
                .disabled(!soundDetection)
                .accessibilityIdentifier("night.clips")
            }
            Text(Self.soundNote(detection: soundDetection, clips: soundDetection && keepClips))
                .textStyle(.footnote)
                .foregroundStyle(tone.ink2)
                .padding(.horizontal, Self.footnoteInset)
        }
        .onChange(of: soundDetection) { Haptics.selection() }
        .onChange(of: keepClips) { Haptics.selection() }
    }

    private var tip: some View {
        PastelCard(.sky) {
            Label {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Phone on the bed or nightstand").textStyle(.headline)
                    Text("Near your pillow it also feels you move. Plug it in so the battery lasts the night.")
                        .textStyle(.subheadline)
                }
            } icon: {
                Image(systemName: "bed.double.fill").accessibilityHidden(true)
            }
        }
    }

    private func start() {
        isStarting = true
        let setup = NightSetup(wakeWindow: alarmOn ? window : nil, soundDetection: soundDetection,
                               keepClips: soundDetection && keepClips)
        Task {
            await NightTracker.shared.start(setup)
            dismiss()
        }
    }

    /// "6:30–7:00".
    static func range(_ window: WakeWindow) -> String {
        "\(window.start.formatted(date: .omitted, time: .shortened))–\(window.end.formatted(date: .omitted, time: .shortened))"
    }

    private static var alarmNote: String {
        let closed = NightSystemAlarm.isSupported
            ? "If iOS closes FORM in the night, a system alarm still rings a minute after the window, once you allow it."
            : "If iOS closes FORM in the night, you get one notification sound a minute after the window instead."
        return "Wakes you at the first lighter moment in the window, or at its end. With FORM running it rings with the phone locked, at your media volume. \(closed)"
    }

    private static func soundNote(detection: Bool, clips: Bool) -> String {
        let base = detection
            ? "Spots snoring, sleep talk and coughs on this iPhone."
            : "Only how loud the room is."
        let keep = clips
            ? " Clips are about 10 seconds, stay on this iPhone and are deleted after 30 days."
            : " Audio is never saved."
        return base + " The microphone also keeps tracking going while the phone is locked." + keep
    }
}
