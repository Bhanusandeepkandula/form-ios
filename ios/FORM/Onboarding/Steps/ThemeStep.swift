import SwiftUI

/// Theme (and, on this first run only, the matching Classic app icon). Applied when onboarding finishes.
struct ThemeStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-theme", title: "Pick your colour",
                           subtitle: "Change the colours or the app icon any time in You.") {
            VStack(spacing: Space.l) {
                ThemeCanvasPreview(theme: store.theme)
                ThemeSwatchPicker(selection: $store.theme)
            }
        }
    }
}

/// Theme swatches: each tile is the theme's canvas gradient with its accent dot, and the name.
/// Shared by onboarding (on the canvas) and You > Appearance (in a panel). Never shows icons.
struct ThemeSwatchPicker: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selection: ThemeID

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s),
                            count: typeSize.isAccessibilitySize ? 2 : (typeSize > .large ? 3 : 4))
        LazyVGrid(columns: columns, spacing: Space.m) {
            ForEach(ThemeID.allCases) { theme in
                swatch(theme, isSelected: theme == selection)
            }
        }
    }

    private func swatch(_ theme: ThemeID, isSelected: Bool) -> some View {
        let colors = theme.colors
        let shape = RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
        return Button {
            Haptics.selection()
            selection = theme
        } label: {
            VStack(spacing: Space.xs) {
                shape
                    .fill(LinearGradient(colors: [colors.canvas, colors.canvasEnd], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .bottomTrailing) {
                        Capsule().fill(colors.accent).frame(width: 22, height: 10).padding(Space.xs)
                    }
                    .overlay { shape.strokeBorder(tone.hairline, lineWidth: 1) }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.body)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(tone.onAccent, tone.accent)
                                .padding(Space.xxs)
                        }
                    }
                    .frame(height: 56)
                    .padding(Space.xxs)
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.well + Space.xxs, style: .continuous)
                            .strokeBorder(isSelected ? tone.accent : .clear, lineWidth: 2.5)
                    }
                Text(theme.displayName)
                    .textStyle(.subheadline)
                    .foregroundStyle(isSelected ? tone.ink : tone.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.displayName) theme")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("theme.\(theme.rawValue)")
    }
}

/// A tiny Today page in the chosen theme: canvas, capsule bars and a white sheet.
struct ThemeCanvasPreview: View {
    let theme: ThemeID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let bars: [Double] = [0.35, 0.6, 0.45, 0.8, 0.55, 0.7, 1]

    var body: some View {
        let colors = theme.colors
        VStack(spacing: Space.s) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(bars.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == bars.count - 1 ? colors.accent : colors.onCanvas.opacity(0.5))
                        .frame(height: 96 * bars[i])
                }
            }
            .frame(height: 96, alignment: .bottom)
            .padding(.horizontal, Space.l)
            .padding(.top, Space.l)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("7,214").textStyle(.numeralLarge).foregroundStyle(Palette.ink)
                Text("Steps · Today").textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
            .background(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
                .fill(Palette.surface))
        }
        .frame(maxWidth: 280)
        .background(LinearGradient(colors: [colors.canvas, colors.canvasEnd], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : Motion.step, value: theme)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the \(theme.displayName) theme")
    }
}
