import SwiftUI

/// You > Appearance > App icon. A large preview of the current icon with its name, a dashed
/// divider, then Classic, Gradients and Subtle grids. Every icon is free. Picking one only
/// changes the home screen icon, never the theme. The system shows its own alert.
struct AppIconsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Preview sizes (pt). Tiles shrink to fit four across on the narrowest phones.
    private let heroSize: CGFloat = 140
    private let tileSize: CGFloat = 76

    var body: some View {
        let current = AppIconStore.shared.current
        ScreenScroll(funFact: .you) {
            header(current)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                ForEach(AppIconChoice.Kind.allCases, id: \.self) { kind in
                    section(kind, current: current)
                }
            }
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .accessibilityIdentifier("appIcons.screen")
    }

    private func header(_ current: AppIconChoice) -> some View {
        VStack(spacing: Space.m) {
            AppIconImage(name: current.previewImage, size: heroSize)
            VStack(spacing: Space.xxs) {
                Text(current.colour)
                    .textStyle(.largeTitle)
                    .foregroundStyle(Palette.onCanvas)
                Text(current.sticker.title)
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.onCanvasSecondary)
            }
            .multilineTextAlignment(.center)
            .contentTransition(.opacity)
            DashedHairline()
                .padding(.top, Space.s)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current icon, \(current.name)")
    }

    private func section(_ kind: AppIconChoice.Kind, current: AppIconChoice) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s),
                            count: typeSize.isAccessibilitySize ? 2 : (typeSize > .xLarge ? 3 : 4))
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(kind.title)
                .textStyle(.headline)
                .foregroundStyle(Palette.onCanvas)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: Space.m) {
                ForEach(AppIconChoice.all.filter { $0.kind == kind }) { icon in
                    tile(icon, isSelected: icon == current)
                }
            }
        }
    }

    private func tile(_ icon: AppIconChoice, isSelected: Bool) -> some View {
        Button {
            Haptics.selection()
            Task {
                if !(await AppIconStore.shared.select(icon)) { Haptics.error() }
            }
        } label: {
            AppIconImage(name: icon.previewImage, size: tileSize)
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Palette.onVolt, Palette.volt)
                            .background(Circle().fill(Palette.canvas).padding(-2))
                            .offset(x: Space.xxs, y: Space.xxs)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: isSelected)
        .accessibilityLabel(isSelected ? "\(icon.name) icon, selected" : "\(icon.name) icon")
        .accessibilityIdentifier("appIcon.\(icon.id)")
    }
}

/// An icon preview with the home screen's continuous corners (22.5 % of the side).
struct AppIconImage: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(maxWidth: size, maxHeight: size)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The "App icon" row in You > Appearance: current icon thumbnail, its name and a chevron.
struct AppIconLinkRow: View {
    var body: some View {
        let current = AppIconStore.shared.current
        NavigationLink {
            AppIconsView()
        } label: {
            HStack(spacing: Space.s) {
                AppIconImage(name: current.previewImage, size: 36)
                    .frame(width: 36, height: 36)
                Text("App icon").textStyle(.body).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.s)
                Text(current.name)
                    .textStyle(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App icon, \(current.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("you.appIcon")
    }
}
