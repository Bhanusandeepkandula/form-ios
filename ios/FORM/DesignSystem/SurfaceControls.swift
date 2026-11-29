import SwiftUI

/// System controls (segmented pickers, date pickers, menus, toggles) draw their labels for the
/// app's light or dark appearance, not for the coloured canvas behind them: on Cobalt, Ember,
/// Jade or Berry that put black labels on a saturated field. On a canvas that uses light text this
/// renders the control in the dark appearance so its labels read white; on panels (white sheets)
/// and light canvases it changes nothing.
private struct SurfaceControls: ViewModifier {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let lightText: Bool = switch tone {
        case .canvas: scheme == .dark || ThemeStore.shared.theme.colors.canvasUsesLightText
        case .night: true
        case .panel: scheme == .dark
        }
        content.environment(\.colorScheme, lightText ? .dark : .light)
    }
}

extension View {
    /// Put on every segmented `Picker`, `DatePicker`, `Toggle` and `Menu` that sits directly on a
    /// canvas or night surface, so its labels keep 4.5:1 contrast.
    func readableSystemControls() -> some View { modifier(SurfaceControls()) }
}
