import SwiftUI

/// You > Appearance > App icon. An icon builder: a large live preview, then step 1 picks the
/// sticker and step 2 the background. "Set as app icon" applies the matching pre-built icon
/// (every pair ships, scripts/make_app_icons.py). Every icon is free. Picking one only changes
/// the home screen icon, never the theme. The system shows its own alert.
struct AppIconsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sticker: IconSticker
    @State private var background: IconBackground
    @State private var applying = false

    init() {
        let current = AppIconStore.shared.current
        _sticker = State(initialValue: current.sticker)
        _background = State(initialValue: current.background)
    }

    /// Preview sizes (pt).
    private let heroSize: CGFloat = 140
    private let tileSize: CGFloat = 64

    private var draft: AppIconChoice { AppIconChoice(sticker: sticker, background: background) }

    var body: some View {
        let current = AppIconStore.shared.current
        ScreenScroll(funFact: .you) {
            header(current)
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                stickerStep
                backgroundStep
                PrimaryButton(title: draft == current ? "Your app icon" : "Set as app icon",
                              systemImage: draft == current ? "checkmark" : nil,
                              isEnabled: draft != current && !applying, haptic: false) {
                    apply()
                }
                .accessibilityIdentifier("appIcons.apply")
            }
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .accessibilityIdentifier("appIcons.screen")
    }

    private func apply() {
        let icon = draft
        applying = true
        Haptics.press()
        Task {
            if await AppIconStore.shared.select(icon) { Haptics.success() } else { Haptics.error() }
            applying = false
        }
    }

    private func header(_ current: AppIconChoice) -> some View {
        VStack(spacing: Space.m) {
            AppIconPreview(icon: draft, size: heroSize)
                .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: draft)
            VStack(spacing: Space.xxs) {
                Text(background.id)
                    .textStyle(.largeTitle)
                    .foregroundStyle(Palette.onCanvas)
                Text(sticker.title)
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
        .accessibilityLabel(draft == current ? "Preview, \(draft.name), your app icon" : "Preview, \(draft.name)")
    }

    private func columns(_ regular: Int) -> [GridItem] {
        let count = typeSize.isAccessibilitySize ? 2 : (typeSize > .xLarge ? regular - 1 : regular)
        return Array(repeating: GridItem(.flexible(), spacing: Space.s), count: count)
    }

    private func stepTitle(_ text: String) -> some View {
        Text(text)
            .textStyle(.headline)
            .foregroundStyle(Palette.onCanvas)
            .accessibilityAddTraits(.isHeader)
    }

    private var stickerStep: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            stepTitle("1. Sticker")
            ForEach(IconSticker.Group.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(group.title)
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.onCanvasSecondary)
                        .accessibilityAddTraits(.isHeader)
                    stickerGrid(IconSticker.all.filter { $0.group == group })
                }
            }
        }
    }

    private func stickerGrid(_ stickers: [IconSticker]) -> some View {
        LazyVGrid(columns: columns(5), spacing: Space.s) {
            ForEach(stickers) { item in
                pick(isSelected: item == sticker, label: item.title) {
                    sticker = item
                } content: {
                    Image(item.image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(-tileSize * 0.12)  // the art sits inside a full icon canvas
                        .frame(width: tileSize, height: tileSize)
                        .background(RoundedRectangle(cornerRadius: tileSize * 0.225, style: .continuous)
                            .fill(Palette.onCanvas.opacity(0.12)))
                }
                .accessibilityIdentifier("appIcons.sticker.\(item.prefix.isEmpty ? "Strength" : item.prefix)")
            }
        }
    }

    private var backgroundStep: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            stepTitle("2. Background")
            ForEach(IconBackground.Kind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(kind.title)
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.onCanvasSecondary)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns(5), spacing: Space.s) {
                        ForEach(IconBackground.all.filter { $0.kind == kind }) { item in
                            pick(isSelected: item == background, label: "\(item.id) background") {
                                background = item
                            } content: {
                                IconBackgroundFill(background: item)
                                    .frame(width: tileSize, height: tileSize)
                                    .clipShape(RoundedRectangle(cornerRadius: tileSize * 0.225, style: .continuous))
                            }
                            .accessibilityIdentifier("appIcons.background.\(item.id)")
                        }
                    }
                }
            }
        }
    }

    /// A selectable tile with a check badge when selected.
    private func pick<Content: View>(isSelected: Bool, label: String, action: @escaping () -> Void,
                                     @ViewBuilder content: () -> Content) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            content()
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
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// An icon background drawn live: the gradient and the Classic icons' soft top glow.
struct IconBackgroundFill: View {
    let background: IconBackground

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            LinearGradient(colors: background.stops.map { Color(hex: $0) },
                           startPoint: background.diagonal ? .topLeading : .top,
                           endPoint: background.diagonal ? .bottomTrailing : .bottom)
                .overlay(alignment: .top) {
                    Ellipse()
                        .fill(.white.opacity(0.27))
                        .frame(width: side * 0.7, height: side * 0.68)
                        .offset(y: -side * 0.34)
                        .blur(radius: side * 0.12)
                }
        }
        .accessibilityHidden(true)
    }
}

/// A live icon: the sticker on its background, with the home screen's continuous corners
/// (22.5 % of the side). Matches the shipped icon closely, not pixel for pixel.
struct AppIconPreview: View {
    let icon: AppIconChoice
    let size: CGFloat

    var body: some View {
        ZStack {
            IconBackgroundFill(background: icon.background)
            Image(icon.sticker.image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .shadow(color: .black.opacity(0.3), radius: size * 0.02, y: size * 0.023)
        }
        .frame(width: size, height: size)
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
                AppIconPreview(icon: current, size: 36)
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
