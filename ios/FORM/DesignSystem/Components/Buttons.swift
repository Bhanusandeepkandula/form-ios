import SwiftUI

/// The colour a filled action takes: the surface accent, or the attention colour for End, Stop
/// and Delete. Both resolve per surface, so text on the fill always passes contrast.
enum ActionEmphasis: Sendable {
    case accent, stop

    @MainActor
    func fill(_ tone: SurfaceTone) -> Color { self == .stop ? tone.attention : tone.accent }

    /// `onAccent` / `onPanelAccent` for the accent; ink or white, whichever reads better, on attention.
    @MainActor
    func text(_ tone: SurfaceTone, in environment: EnvironmentValues) -> Color {
        guard self == .stop else { return tone.onAccent }
        let fill = tone.attention.resolve(in: environment)
        let luminance = 0.2126 * Double(fill.linearRed) + 0.7152 * Double(fill.linearGreen) + 0.0722 * Double(fill.linearBlue)
        // Contrast against white vs ink (#0B0A1F, relative luminance about 0.0035).
        return 1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.0535 ? .white : Color(hex: 0x0B0A1F)
    }
}

extension View {
    /// Tinted Liquid Glass on iOS 26+, bordered-prominent before. Set the tint with `.tint`.
    @ViewBuilder
    func prominentGlassButtonStyle() -> some View {
        if #available(iOS 26.0, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    /// Clear Liquid Glass on iOS 26+, bordered before.
    @ViewBuilder
    func glassButtonStyle() -> some View {
        if #available(iOS 26.0, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

/// Primary action: tinted glass in the surface accent (`.stop` uses the attention colour), with
/// the system press animation and a press haptic (`Haptics.press`). Pass `haptic: false` when the
/// action finishes at once and plays its own result haptic (success), so one tap plays one haptic.
struct PrimaryButton: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.self) private var environment
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var emphasis: ActionEmphasis = .accent
    var isEnabled = true
    var haptic = true
    let action: @MainActor () -> Void

    var body: some View {
        if ThemeStore.shared.tintedGlass {
            // Photos-style tinted glass: same fill and on-colour pair, drawn by `TintedGlass`.
            Button(action: tap) {
                label(minHeight: Size.pill)
                    .tintedGlass(Capsule(), tint: emphasis.fill(tone))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.45)
            .disabled(!isEnabled)
        } else {
            Button(action: tap) { label(minHeight: Size.pill - 14) }
                .prominentGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .tint(emphasis.fill(tone))
                .controlSize(.large)
                .disabled(!isEnabled)
        }
    }

    private func tap() {
        if haptic { Haptics.press() }
        action()
    }

    private func label(minHeight: CGFloat) -> some View {
        Group {
            if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
        }
        .textStyle(.headline)
        .foregroundStyle(emphasis.text(tone, in: environment))
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }
}

/// Neutral action. Clear glass on iOS 26+, bordered before, with a tap haptic. Pass
/// `haptic: false` when the action plays its own (for example `Haptics.warning()` for Undo).
struct SecondaryButton: View {
    @Environment(\.surfaceTone) private var tone
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var haptic = true
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            if haptic { Haptics.tap() }
            action()
        } label: {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
            .textStyle(.headline)
            .foregroundStyle(tone.ink)
            .frame(maxWidth: .infinity, minHeight: 30)
        }
        .glassButtonStyle()
        .buttonBorderShape(.capsule)
        .tint(tone.accent)
        .controlSize(.large)
    }
}

/// Circular icon control (back, close, trends), 48pt. Plain, unenclosed symbols, the glass is the enclosure.
struct GlassIconButton: View {
    @Environment(\.surfaceTone) private var tone
    let systemImage: String
    let accessibilityLabel: LocalizedStringKey
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            if ThemeStore.shared.tintedGlass {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .frame(width: Size.glassControl, height: Size.glassControl)
                    .controlGlass(Circle())
                    .contentShape(Circle())
            } else {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tone.ink)
                    .frame(width: 32, height: 32)
            }
        }
        .modifier(GlassIconButtonStyle(tinted: ThemeStore.shared.tintedGlass))
        .tint(tone.accent)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Plain when the label draws its own tinted glass, the system glass button otherwise.
private struct GlassIconButtonStyle: ViewModifier {
    let tinted: Bool

    func body(content: Content) -> some View {
        if tinted {
            content.buttonStyle(.plain)
        } else {
            content.glassButtonStyle().buttonBorderShape(.circle)
        }
    }
}

extension View {
    /// Pins controls to the bottom edge: a native safe-area bar on iOS 26+ (with its scroll-edge
    /// blur), a safe-area inset before.
    @ViewBuilder
    func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom) { bar().padding(.horizontal, Space.gutter).padding(.bottom, Space.xs) }
        } else {
            safeAreaInset(edge: .bottom) {
                ToneBackground { bar().padding(.horizontal, Space.gutter).padding(.bottom, Space.xs) }
            }
        }
    }

    /// iOS 26 navigation subtitle (e.g. today's date under the large title).
    @ViewBuilder
    func formNavigationSubtitle(_ text: String) -> some View {
        if #available(iOS 26.0, *) { navigationSubtitle(text) } else { self }
    }
}

/// Paints the surrounding surface behind a pre-iOS 26 bottom bar (white on sheets, the canvas on canvas).
private struct ToneBackground<Content: View>: View {
    @Environment(\.surfaceTone) private var tone
    @ViewBuilder var content: Content

    var body: some View { content.background(tone.background) }
}
