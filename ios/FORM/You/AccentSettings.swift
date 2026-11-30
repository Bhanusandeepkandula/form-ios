import SwiftUI

/// You > Appearance: the accent colour picker, the tinted glass toggle and a live preview of a
/// sample button and the floating bar. All three read `ThemeStore`, so they repaint on a change.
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
                Text("Action buttons and the tab bar take your accent in clear glass.")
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

/// A sample primary button on the canvas and a small copy of the floating bar, drawn with the
/// same tokens and glass as the real ones.
private struct AppearancePreview: View {
    private let tabs = ["today", "overview", "recipes", "you"]

    var body: some View {
        let tinted = ThemeStore.shared.tintedGlass
        VStack(spacing: Space.m) {
            PrimaryButton(title: "Log water", systemImage: "plus", haptic: false) {}
                .allowsHitTesting(false)
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    let selected = index == 0
                    Image("TabIcons/\(tab)")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(tinted ? (selected ? Palette.onVolt : Palette.onPanelAccent)
                                                : (selected ? Palette.panelAccent : Color.primary))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if selected { Capsule().fill(tinted ? Palette.volt : Color.primary.opacity(0.1)) }
                        }
                }
            }
            .padding(4)
            .modifier(PreviewBarSurface(tinted: tinted))
        }
        .padding(Space.m)
        .tone(.canvas)
        .background { ThemeCanvasBackground() }
        .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tinted ? "Preview: tinted glass buttons and tab bar in \(ThemeStore.shared.accent.displayName)"
                                   : "Preview: buttons and tab bar in \(ThemeStore.shared.accent.displayName)")
    }
}

private struct PreviewBarSurface: ViewModifier {
    let tinted: Bool

    func body(content: Content) -> some View {
        if tinted {
            content.tintedGlass(Capsule(), tint: Palette.panelAccent)
        } else {
            content.background(.thinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        }
    }
}
