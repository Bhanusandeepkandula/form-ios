import CoreHaptics
import UIKit

/// Touch feedback for the whole app. Call it first thing inside a control's action.
///
/// UIKit generators play straight away, inside the action. A `.sensoryFeedback` modifier only
/// plays when its view updates, so it is silent when the same tap dismisses a sheet, pushes a
/// screen or switches a tab, which is why most taps had no haptic before. Keep `.sensoryFeedback`
/// only for value changes on views that stay on screen (selection, steppers, sliders).
/// The system Haptics switch (Settings, Sounds & Haptics) still applies.
@MainActor
enum Haptics {
    /// Any button, row, icon or chip press.
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.9) }

    /// A deliberate action: Add, Start, End, Save, Send, confirm.
    static func press() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.95) }

    /// Picking one of several: tabs, segments, pickers, page dots, chart bars, toggles.
    static func selection() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7) }

    /// Something was logged, saved or completed (goal reached, workout saved).
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    /// About to lose something: delete, discard, end without saving.
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }

    /// Tension building under a drag: `level` 0...1 sets the strength, from a faint tick to firm.
    static func tension(_ level: Double) {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: CGFloat(min(max(0.3 + level * 0.7, 0.3), 1)))
    }

    /// A drag passed its break point and snapped through.
    static func snap() { snapGenerator.impactOccurred(intensity: 1); snapGenerator.prepare() }

    /// Warm up the snap just before a threshold so it lands with no delay (Apple's guidance:
    /// prepare shortly before the moment, fire as the threshold is crossed).
    static func prepareSnap() { snapGenerator.prepare() }

    private static let snapGenerator = UIImpactFeedbackGenerator(style: .heavy)

    /// The action failed (network error, invalid input).
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}


/// A continuous vibration whose strength follows a drag (Core Haptics), instead of separate
/// ticks: it starts soft when a slow pull begins, grows smoothly with the pull, keeps going while
/// the finger holds, and stops on release. A fast swipe never starts it and gets one firm snap.
/// Phones without Core Haptics (or with system haptics off) stay silent.
@MainActor
final class TensionHaptic {
    /// One engine for the whole app: every tracker page, Today and each sheet has its own
    /// TensionHaptic, and a CHHapticEngine is costly to create, so they share it instead of each starting their own.
    private static var sharedEngine: CHHapticEngine?
    private static let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine? {
        get { Self.sharedEngine }
        set { Self.sharedEngine = newValue }
    }
    private var player: CHHapticAdvancedPatternPlayer?
    /// Kept until the click has played: an unretained player can be released before it fires.
    private var clickPlayer: CHHapticPatternPlayer?

    /// Above this finger speed (points a second) a drag counts as a fast swipe.
    static let fastSpeed: Double = 650

    init() {}

    /// Called on every drag update with the pull from 0 (start) to 1 (break point) and the
    /// finger's speed in points a second. A fast swipe never starts the vibration: it gets the
    /// single snap when it lands. Only a slow, deliberate pull vibrates continuously.
    func update(_ pull: Double, speed: Double = 0) {
        let level = Float(min(max(pull, 0), 1))
        if level > 0.6 || speed > Self.fastSpeed { Haptics.prepareSnap() }
        if player == nil {
            guard level > 0.08, speed < Self.fastSpeed else { return }
            start()
        } else if speed > Self.fastSpeed * 1.4 {
            // The pull turned into a fling: hand over to the single snap.
            try? player?.stop(atTime: CHHapticTimeImmediate)
            player = nil
            return
        }
        // A tension you can feel building, like a spring being stretched:
        // - strength eases in (soft at first) then climbs steeply near the break point;
        // - a gentle pulse runs through it, from a slow 4 per second to a tight 14 per second,
        //   so it feels alive and urgent as it nears the snap;
        // - it stays soft and round (low sharpness) until the last stretch, where it tightens,
        //   so the crisp snap that follows stands out.
        let eased = Double(level) * Double(level) * (3 - 2 * Double(level)) // smoothstep
        let base = 0.3 + 0.7 * pow(eased, 1.1)
        let rate = 4 + 10 * Double(level)
        let pulse = 0.88 + 0.12 * sin(2 * .pi * rate * Date.timeIntervalSinceReferenceDate)
        let tightening = max(0, Double(level) - 0.7) / 0.3
        let intensity = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: Float(min(1, base * pulse)), relativeTime: 0)
        let sharpness = CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: Float(0.05 + 0.2 * Double(level) + 0.35 * tightening), relativeTime: 0)
        try? player?.sendParameters([intensity, sharpness], atTime: CHHapticTimeImmediate)
    }

    /// Ends the vibration. `flick` is true when the gesture was a flick that never built up.
    func stop(flick: Bool = false) {
        let wasRunning = player != nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        if flick && !wasRunning { snap(soft: true) }
    }

    /// The page-change snap: one crisp click, then fine crisp ticks that thin out and fade over
    /// `settle` seconds while the new page slides into place, like a detent wheel coming to rest.
    func snapWithTicks(settle: Double = 0.36, soft: Bool = false) {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        do {
            try prepareEngine()
            // Soft (a fast flick): one gentle, round tap with no ticks after it.
            var events = [CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: soft ? 0.5 : 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: soft ? 0.25 : 0.85),
            ], relativeTime: 0)]
            // Ticks spread out as the page slows, each a little softer.
            // Start close behind the click and much lighter, so they read as one click settling,
            // never as a second click.
            var t = 0.045
            var gap = 0.024
            var strength: Float = 0.32
            while !soft && t < settle {
                events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: strength),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7),
                ], relativeTime: t))
                t += gap
                gap *= 1.22
                strength *= 0.82
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            guard let made = try engine?.makePlayer(with: pattern) else { throw CocoaError(.featureUnsupported) }
            clickPlayer = made
            try made.start(atTime: CHHapticTimeImmediate)
        } catch {
            Haptics.snap()
        }
    }

    /// The snap at a break point: one crisp Core Haptics click (full intensity, high sharpness),
    /// played on the same engine so it follows the rumble with no gap. Falls back to UIKit.
    func snap(soft: Bool = false) {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        do {
            try prepareEngine()
            let click = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: soft ? 0.5 : 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: soft ? 0.25 : 0.85),
            ], relativeTime: 0)
            let pattern = try CHHapticPattern(events: [click], parameters: [])
            guard let made = try engine?.makePlayer(with: pattern) else { throw CocoaError(.featureUnsupported) }
            clickPlayer = made
            try made.start(atTime: CHHapticTimeImmediate)
        } catch {
            Haptics.snap()
        }
    }

    private func prepareEngine() throws {
        guard Self.supportsHaptics else { throw CocoaError(.featureUnsupported) }
        // A reset (media server restart) invalidates the engine and its players: make a new one.
        if Self.needsRecreate {
            Self.needsRecreate = false
            engine = nil
            player = nil
            clickPlayer = nil
        }
        if engine == nil {
            let e = try CHHapticEngine()
            // Shuts itself down when idle; `start()` below brings it back (also after a
            // background trip or an audio interruption stopped it).
            e.isAutoShutdownEnabled = true
            e.resetHandler = Self.makeResetHandler()
            engine = e
        }
        try engine?.start()
    }

    /// Set from the engine's reset handler; the next prepare recreates the engine.
    private static var needsRecreate = false

    /// Formed in nonisolated code: Core Haptics calls it on its own queue, so it must not be
    /// main-actor isolated. It only hops to the main actor to flag the reset.
    nonisolated private static func makeResetHandler() -> @Sendable () -> Void {
        { Task { @MainActor in TensionHaptic.needsRecreate = true } }
    }

    private func start() {
        guard Self.supportsHaptics else { return }
        do {
            try prepareEngine()
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2),
            ], relativeTime: 0, duration: 30)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            player = try engine?.makeAdvancedPlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
        } catch {
            player = nil
        }
    }
}
