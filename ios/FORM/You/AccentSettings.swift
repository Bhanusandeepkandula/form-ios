import SwiftUI

/// You > Appearance: the accent colour picker, the tinted glass and Today summary toggles and a
/// live preview of a sample button. The accent, glass and preview read
/// `ThemeStore`, so they repaint on a change.
struct AccentSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            AppearancePreview()
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Accent colour").textStyle(.body).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                AccentSwatchPicker()
            }
            TintedGlassToggle()
            TodaySummaryToggle()
            TextureToggle()
        }
        .padding(.vertical, Space.m)
        .accessibilityIdentifier("you.accent")
    }
}

/// "Theme default" (the theme's own panel accent) and the ten curated accents.
private struct AccentSwatchPicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let selection = ThemeStore.shared.accent
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs),
                            count: typeSize.isAccessibilitySize ? 4 : 6)
        LazyVGrid(columns: columns, spacing: Space.s) {
            ForEach(AccentChoice.allCases) { choice in
                swatch(choice, isSelected: choice == selection)
            }
        }
        Text(selection.displayName)
            .textStyle(.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .accessibilityHidden(true)
    }

    private func swatch(_ choice: AccentChoice, isSelected: Bool) -> some View {
        let theme = ThemeStore.shared.theme.colors
        let fill = choice.colors?.accent ?? theme.accent
        let mark = choice.colors?.onAccent ?? theme.onAccent
        return Button {
            Haptics.selection()
            ThemeStore.shared.selectAccent(choice)
        } label: {
            Circle()
                .fill(fill)
                .overlay { Circle().strokeBorder(Palette.hairline, lineWidth: 1) }
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(mark)
                    } else if choice == .theme {
                        Image(systemName: "paintpalette").font(.footnote).foregroundStyle(mark)
                    }
                }
                .padding(3)
                .overlay { if isSelected { Circle().strokeBorder(Palette.ink, lineWidth: 2) } }
                .frame(width: Size.minTouch, height: Size.minTouch)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("you.accent.\(choice.rawValue)")
    }
}

private struct TintedGlassToggle: View {
    var body: some View {
        Toggle(isOn: Binding(get: { ThemeStore.shared.tintedGlass }, set: { on in
            Haptics.selection()
            ThemeStore.shared.setTintedGlass(on)
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tinted glass buttons").textStyle(.body).foregroundStyle(Palette.ink)
                Text("Action buttons take your accent in clear glass. The tab bar stays frosted.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.panelAccent)
        .frame(minHeight: 52)
        .accessibilityIdentifier("you.tintedGlass")
    }
}

/// The one-line day summary under Today's title. Off by default.
private struct TodaySummaryToggle: View {
    @AppStorage(TodaySummary.storageKey) private var enabled = false

    var body: some View {
        Toggle(isOn: Binding(get: { enabled }, set: { on in
            Haptics.selection()
            enabled = on
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today summary line").textStyle(.body).foregroundStyle(Palette.ink)
                Text("A line under Today's title with what you walked, burned and slept.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.panelAccent)
        .frame(minHeight: 52)
        .accessibilityIdentifier("you.todaySummary")
    }
}

/// The halftone and grain texture on the canvas. On by default.
private struct TextureToggle: View {
    @AppStorage(CanvasTexture.storageKey) private var enabled = true

    var body: some View {
        Toggle(isOn: Binding(get: { enabled }, set: { on in
            Haptics.selection()
            enabled = on
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Paper texture").textStyle(.body).foregroundStyle(Palette.ink)
                Text("A fine printed dot and grain over the background.")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.panelAccent)
        .frame(minHeight: 52)
        .accessibilityIdentifier("you.texture")
    }
}

/// A sample primary button on the canvas, drawn with the
/// same tokens and glass as the real ones.
private struct AppearancePreview: View {
    var body: some View {
        let tinted = ThemeStore.shared.tintedGlass
        VStack(spacing: Space.m) {
            PrimaryButton(title: "Log water", systemImage: "plus", haptic: false) {}
                .allowsHitTesting(false)
        }
        .padding(Space.m)
        .tone(.canvas)
        .background { ThemeCanvasBackground() }
        .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tinted ? "Preview: tinted glass button in \(ThemeStore.shared.accent.displayName)"
                                   : "Preview: button in \(ThemeStore.shared.accent.displayName)")
    }
}
