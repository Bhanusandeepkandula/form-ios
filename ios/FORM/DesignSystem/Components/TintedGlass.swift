import SwiftUI
import UIKit

/// Photos-style tinted glass (You > Appearance > Tinted glass buttons): Liquid Glass tinted with
/// an accent, a 0.5 pt light rim and no shadow. Before iOS 26, ultra thin material under an
/// accent overlay. Glass stays translucent, so the page behind mixes into the tint; the accent is
/// pushed 30 percent more saturated first, so it still reads as the same vivid colour on a blue
/// canvas and on a white card. Reduce Transparency draws the solid accent (the measured accent
/// and on-accent pair); Increase Contrast deepens the tint and the rim.
struct TintedGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.surfaceTone) private var tone

    func body(content: Content) -> some View {
        let strong = contrast == .increased
        // On the coloured canvas the page behind is dark and saturated and pulls the tint off its
        // colour, so the tint is stronger there; on a white card a lighter tint already reads true.
        let opacity = strong ? 0.95 : (tone == .panel ? 0.88 : 0.96)
        let vivid = tint.saturated(by: Color.glassSaturation, in: colorScheme)
        Group {
            if reduceTransparency {
                content.background(shape.fill(tint))
            } else if #available(iOS 26.0, *) {
                content.glassEffect(.regular.tint(vivid.opacity(opacity)).interactive(), in: shape)
            } else {
                // Before iOS 26: material under the accent overlay.
                content
                    .background(shape.fill(vivid.opacity(opacity)))
                    .background(.ultraThinMaterial, in: shape)
            }
        }
        // No shadow: the accent colour carries the button; only plain glass buttons get a shadow.
        // Liquid Glass draws a soft shadow of its own outside its edge; clipping to the shape cuts it.
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(strong ? 0.6 : 0.3), lineWidth: 0.5))
    }
}

extension Color {
    /// How much more saturated every accent on glass is (1.3 is 30 percent).
    static let glassSaturation = 1.3

    /// The colour with its saturation multiplied by `factor` (capped at full) and its hue and
    /// brightness kept.
    func saturated(by factor: Double, in scheme: ColorScheme) -> Color {
        let resolved = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard resolved.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return self }
        return Color(hue: Double(hue), saturation: min(Double(saturation) * factor, 1), brightness: Double(brightness), opacity: Double(alpha))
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
            content.foregroundStyle(tone.onTintedAccent).tintedGlass(shape, tint: tone.tintedAccent)
        } else {
            content.foregroundStyle(tone.ink).glassBackground(shape)
        }
    }
}

/// A glass edge for a card: a fine rim that catches the light at the top left and fades round
/// the sides, like the edge of Liquid Glass. Stronger with Increase Contrast.
private struct GlassRim: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let strong = contrast == .increased
        content.overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(strong ? 0.95 : 0.75), .white.opacity(strong ? 0.4 : 0.18),
                                            .white.opacity(strong ? 0.3 : 0.06), .white.opacity(strong ? 0.6 : 0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: strong ? 1.6 : 1.2)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    func glassRim(cornerRadius: CGFloat = Radius.card) -> some View {
        modifier(GlassRim(cornerRadius: cornerRadius))
    }
}
