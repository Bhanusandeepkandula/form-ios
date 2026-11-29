import SwiftUI
import UIKit
import FormCore

/// The screen while a night runs, on the night surface: a dim clock with a slow breathing glow,
/// the alarm window and the time tracked. "Hold to end" needs a 1.5 second press with a progress
/// ring, so a sleepy tap never ends the night. The screen dims after a few seconds (a tap brings
/// it back). It stays on only while the phone charges; on battery the phone locks itself as
/// usual and tracking carries on. When the alarm rings, one Stop alarm button ends the night.
struct NightModeView: View {
    /// Ends the night (hold to end or stop alarm). The Sleep page saves it and opens the report.
    let onEnd: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false
    @State private var touched = Date.now
    @State private var charging = false
    @State private var holdProgress: CGFloat = 0
    @State private var breathe = false
    @State private var isEnding = false

    private var tracker: NightTracker { .shared }
    private static let holdSeconds = 1.5

    var body: some View {
        ZStack {
            Palette.canvasNight.ignoresSafeArea()
            Color.black.opacity(dimmed ? 0.6 : 0.3).ignoresSafeArea()
            glow
            VStack(spacing: Space.l) {
                status
                Spacer(minLength: Space.l)
                clock
                Spacer(minLength: Space.l)
                if tracker.phase == .ringing { ringing } else { holdToEnd }
            }
            .padding(.horizontal, Space.gutter)
            .padding(.vertical, Space.l)
            .opacity(dimmed ? 0.35 : 1)
        }
        .tone(.night)
        .contentShape(Rectangle())
        .onTapGesture { wake() }
        .animation(.easeInOut(duration: 1.2), value: dimmed)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: touched) {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, tracker.phase != .ringing else { return }
            dimmed = true
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            updateCharging()
            if !reduceMotion { breathe = true }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            UIDevice.current.isBatteryMonitoringEnabled = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            updateCharging()
        }
        .onChange(of: tracker.phase) { _, phase in
            if phase == .ringing { wake() }
        }
        .accessibilityIdentifier("night.screen")
    }

    // MARK: Parts

    private var glow: some View {
        Circle()
            .fill(RadialGradient(colors: [Palette.nightAccent.opacity(0.35), .clear], center: .center,
                                 startRadius: 0, endRadius: 200))
            .frame(width: 400, height: 400)
            .scaleEffect(breathe ? 1 : 0.8)
            .opacity(breathe ? 0.9 : 0.55)
            .animation(reduceMotion ? nil : .easeInOut(duration: 5).repeatForever(autoreverses: true), value: breathe)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var status: some View {
        VStack(spacing: Space.xxs) {
            Label(statusText, systemImage: tracker.session?.microphone == false ? "figure.walk.motion" : "waveform")
                .textStyle(.footnote)
                .foregroundStyle(Palette.onNightSecondary)
            Text(batteryText)
                .textStyle(.footnote)
                .foregroundStyle(Palette.onNightSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var clock: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: Space.s) {
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .textStyle(.numeralHero)
                    .foregroundStyle(Palette.onNight)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let night = tracker.session {
                    Label(windowText(night), systemImage: night.wakeWindow == nil ? "alarm" : "alarm.fill")
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.onNight)
                    Text("Tracking for \(SleepAnalysis.durationText(max(0, context.date.timeIntervalSince(night.start))))")
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.onNightSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
        }
    }

    private var holdToEnd: some View {
        VStack(spacing: Space.s) {
            ZStack {
                Circle().stroke(Palette.nightTrack, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: holdProgress)
                    .stroke(Palette.nightAccent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "stop.fill")
                    .font(.title2)
                    .foregroundStyle(Palette.onNight)
            }
            .frame(width: 88, height: 88)
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: Self.holdSeconds, maximumDistance: 40) {
                end()
            } onPressingChanged: { pressing in
                if pressing {
                    wake()
                    withAnimation(.linear(duration: Self.holdSeconds)) { holdProgress = 1 }
                } else if !isEnding {
                    withAnimation(.easeOut(duration: 0.2)) { holdProgress = 0 }
                }
            }
            Text("Hold to end")
                .textStyle(.headline)
                .foregroundStyle(Palette.onNight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("End night")
        .accessibilityHint("Touch and hold to stop tracking and see your night.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { end() }
        .accessibilityIdentifier("night.end")
    }

    private var ringing: some View {
        VStack(spacing: Space.m) {
            Text(tracker.session?.wokeBy == .smart ? "Woken in a lighter moment" : "Your wake window is over")
                .textStyle(.subheadline)
                .foregroundStyle(Palette.onNightSecondary)
            PrimaryButton(title: "Stop alarm", systemImage: "alarm.fill", haptic: false) { end() }
                .accessibilityIdentifier("night.stopAlarm")
        }
    }

    // MARK: Actions

    private func end() {
        guard !isEnding else { return }
        isEnding = true
        holdProgress = 1
        Haptics.press()
        onEnd()
    }

    /// Brightens the screen and restarts the dim countdown.
    private func wake() {
        dimmed = false
        touched = .now
    }

    /// The screen stays on only while charging, so a night on battery never drains it.
    private func updateCharging() {
        let state = UIDevice.current.batteryState
        charging = state == .charging || state == .full
        UIApplication.shared.isIdleTimerDisabled = charging
    }

    // MARK: Text

    private var statusText: String {
        guard let night = tracker.session else { return "Starting" }
        if !night.microphone { return "Movement only. Keep FORM open, as tracking pauses when the phone locks." }
        return night.soundDetection ? "Listening for sounds on this iPhone" : "Measuring how loud the room is"
    }

    private var batteryText: String {
        if charging { return "Charging. The screen stays on, dimmed." }
        return tracker.session?.microphone == false
            ? "Not charging. Plug in so the screen stays on."
            : "Not charging. The screen locks by itself and tracking keeps going."
    }

    private func windowText(_ night: NightSession) -> String {
        guard let window = night.wakeWindow else { return "No alarm" }
        return "Alarm \(NightSetupSheet.range(window))"
    }
}
