import SwiftUI

/// Theme and app icon. The choice is applied when onboarding finishes.
struct ThemeStep: View {
    @Bindable var store: OnboardingStore

    var body: some View {
        OnboardingScaffold(store: store, scene: "onboard-theme", title: "Pick your colour",
                           subtitle: "The app icon changes to match. Switch any time in You.") {
            VStack(spacing: Space.l) {
                ThemeCanvasPreview(theme: store.theme)
                ThemeIconPicker(selection: $store.theme)
            }
        }
    }
}

/// Six themes with their app icon previews. Shared by onboarding and the You appearance sheet.
struct ThemeIconPicker: View {
    @Environment(\.surfaceTone) private var tone
    @Binding var selection: ThemeID

    var body: some View {
        VStack(spacing: Space.m) {
            LogoPicker()
            grid
        }
    }

    private var grid: some View {
        let _ = ThemeStore.shared.logoRevision
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: Space.s)], spacing: Space.m) {
            ForEach(ThemeID.allCases) { theme in
                let isSelected = theme == selection
                Button {
                    Haptics.selection()
                    selection = theme
                } label: {
                    VStack(spacing: Space.xs) {
                        Image(theme.previewImageName)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                            .padding(Space.xxs)
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                                    .strokeBorder(isSelected ? tone.accent : .clear, lineWidth: 3)
                            }
                        Text(theme.displayName)
                            .textStyle(.subheadline)
                            .foregroundStyle(isSelected ? tone.ink : tone.ink2)
                    }
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.displayName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("theme.\(theme.rawValue)")
            }
        }
    }
}

/// Which sticker the app icon carries (Strength or Small steps). The theme sets its colour.
private struct LogoPicker: View {
    @Environment(\.surfaceTone) private var tone

    var body: some View {
        let current = AppLogo.current
        let _ = ThemeStore.shared.logoRevision
        HStack(spacing: Space.s) {
            ForEach(AppLogo.allCases) { logo in
                let isSelected = logo == current
                Button {
                    Haptics.selection()
                    Task { await ThemeStore.shared.selectLogo(logo) }
                } label: {
                    HStack(spacing: Space.xs) {
                        Image(ThemeStore.shared.theme.previewImageName(logo: logo))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                        Text(logo.title)
                            .textStyle(.subheadline)
                            .foregroundStyle(isSelected ? tone.ink : tone.ink2)
                    }
                    .padding(Space.xs)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                    .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous)
                        .strokeBorder(isSelected ? tone.accent : tone.hairline, lineWidth: isSelected ? 2.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(logo.title) icon")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("logo.\(logo.rawValue)")
            }
        }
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
        .background(colors.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : Motion.step, value: theme)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the \(theme.displayName) theme")
    }
}
