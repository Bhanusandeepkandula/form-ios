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
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 1) }

    /// A deliberate action: Add, Start, End, Save, Send, confirm.
    static func press() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }

    /// Picking one of several: tabs, segments, pickers, page dots, chart bars, toggles.
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }

    /// Something was logged, saved or completed (goal reached, workout saved).
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    /// About to lose something: delete, discard, end without saving.
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }

    /// Tension building under a drag: `level` 0...1 sets the strength, from a faint tick to firm.
    static func tension(_ level: Double) {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: CGFloat(min(max(0.3 + level * 0.7, 0.3), 1)))
    }

    /// A drag passed its break point and snapped through.
    static func snap() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1) }

    /// The action failed (network error, invalid input).
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
