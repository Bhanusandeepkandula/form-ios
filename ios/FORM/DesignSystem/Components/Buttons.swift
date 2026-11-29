import SwiftUI

/// Volt capsule, ink text, 56pt (DESIGN.md §5.8). Never white text on volt.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.headline)
            .foregroundStyle(Palette.onVolt)
            .frame(maxWidth: .infinity, minHeight: Size.primaryButton)
            .background(Capsule().fill(Palette.volt))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.tap, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Quiet capsule. Uses Liquid Glass on iOS 26+, a raised well before that.
struct SecondaryButton: View {
    let title: LocalizedStringKey
    var systemImage: String? = nil
    var onHero = false
    let action: @MainActor () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { label.padding(.horizontal, Space.xs) }
                .buttonStyle(.glass)
                .tint(onHero ? Palette.onHero : Palette.ink)
                .frame(minHeight: Size.minTouch)
        } else {
            Button(action: action) {
                label
                    .foregroundStyle(onHero ? Palette.onHero : Palette.ink)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: Size.minTouch)
                    .background(Capsule().fill(onHero ? Palette.onHero.opacity(0.16) : Palette.sheetRaised))
            }
            .buttonStyle(.plain)
        }
    }

    private var label: some View {
        Group {
            if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
        }
        .textStyle(.callout)
    }
}

/// `+ add` pill at the top-right of a sheet — the logging entry point.
struct AddPill: View {
    var title: LocalizedStringKey = "add"
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .textStyle(.callout)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.m)
                .frame(minHeight: 36)
                .background(Capsule().fill(Palette.sheetRaised))
                .frame(minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}
