import SwiftUI

/// Photos-style tinted glass (You > Appearance > Tinted glass buttons): Liquid Glass tinted with
/// an accent, a 0.5 pt light rim and a soft shadow. Before iOS 26, ultra thin material under an
/// accent overlay. Reduce Transparency draws the solid accent (the measured accent and on-accent
/// pair); Increase Contrast deepens the tint and the rim.
struct TintedGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let strong = contrast == .increased
        let opacity = strong ? 0.85 : 0.55
        Group {
            if reduceTransparency {
                content.background(shape.fill(tint))
            } else if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(tint.opacity(opacity)).interactive(), in: shape)
            } else {
                // Before iOS 26: material under the accent overlay.
                content
                    .background(shape.fill(tint.opacity(opacity)))
                    .background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay(shape.strokeBorder(.white.opacity(strong ? 0.6 : 0.3), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

extension View {
    func tintedGlass<S: InsettableShape>(_ shape: S, tint: Color) -> some View {
        modifier(TintedGlass(shape: shape, tint: tint))
    }

    /// A glass control (round icon button, pill) on any surface: `glassBackground` with the
    /// surface ink, or, with tinted glass on, the surface accent glass with its on-accent label.
    /// Leave the label's own foreground unset so this one applies.
    func controlGlass<S: InsettableShape>(_ shape: S) -> some View {
        modifier(ControlGlass(shape: shape))
    }
}

private struct ControlGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.surfaceTone) private var tone

    func body(content: Content) -> some View {
        if ThemeStore.shared.tintedGlass {
            content.foregroundStyle(tone.onAccent).tintedGlass(shape, tint: tone.accent)
        } else {
            content.foregroundStyle(tone.ink).glassBackground(shape)
        }
    }
}
