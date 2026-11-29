import SwiftUI

/// Primary action. Native Liquid Glass (tinted) on iOS 26+, bordered-prominent before.
struct PrimaryButton: View {
    @Environment(\.surfaceTone) private var tone
    let title: LocalizedStringKey
    var isEnabled = true
    let action: @MainActor () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { label }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(tone.accent)
                .controlSize(.large)
                .disabled(!isEnabled)
        } else {
            Button(action: action) { label }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(tone.accent)
                .controlSize(.large)
                .disabled(!isEnabled)
        }
    }

    private var label: some View {
        Text(title)
            .textStyle(.headline)
            .foregroundStyle(tone.onAccent)
            .frame(maxWidth: .infinity, minHeight: Size.pill - 14)
    }
}

/// Neutral action. Clear Liquid Glass on iOS 26+, bordered before.
struct SecondaryButton: View {
    @Environment(\.surfaceTone) private var tone
    let title: LocalizedStringKey
    var systemImage: String? = nil
    let action: @MainActor () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { label }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        } else {
            Button(action: action) { label }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }

    private var label: some View {
        Group {
            if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
        }
        .textStyle(.headline)
        .foregroundStyle(tone.ink)
        .frame(maxWidth: .infinity, minHeight: 30)
    }
}

/// Circular icon control (back, close, trends), 48pt. Plain, unenclosed symbols, the glass is the enclosure.
struct GlassIconButton: View {
    @Environment(\.surfaceTone) private var tone
    let systemImage: String
    let accessibilityLabel: LocalizedStringKey
    let action: @MainActor () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { icon }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(accessibilityLabel)
        } else {
            Button(action: action) { icon }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel(accessibilityLabel)
        }
    }

    private var icon: some View {
        Image(systemName: systemImage)
            .font(.body.weight(.semibold))
            .foregroundStyle(tone.ink)
            .frame(width: 32, height: 32)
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
