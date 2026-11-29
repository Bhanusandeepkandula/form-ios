import SwiftUI
import FormCore

/// The bottles the person can pick for the Water page, all free. Each is a photoreal glass render
/// in `Assets.xcassets/Bottles` (design/bottles/README.md): `-glass` (drawn over the water),
/// `-mask` (the inner water volume) and `-thumb` (the picker tile). Saved under `storageKey`.
enum WaterBottleStyle: String, CaseIterable, Identifiable, Sendable {
    case squareBottle, slimGlass, glassBottle, tumbler, sport, flask, carafe, kidCup

    static let storageKey = "water.bottle"

    /// Width over height of the shared hero canvas (660 x 1320 px) behind `-glass` and `-mask`.
    static let canvasAspect: CGFloat = 0.5

    var id: String { rawValue }

    var title: String {
        switch self {
        case .squareBottle: "Square bottle"
        case .slimGlass: "Slim glass"
        case .glassBottle: "Tall glass bottle"
        case .tumbler: "Handle tumbler"
        case .sport: "Sport bottle"
        case .flask: "Flask"
        case .carafe: "Round carafe"
        case .kidCup: "Kid cup"
        }
    }

    var capacityMl: Double {
        switch self {
        case .squareBottle: 750
        case .slimGlass: 300
        case .glassBottle: 750
        case .tumbler: 1_200
        case .sport: 600
        case .flask: 500
        case .carafe: 1_000
        case .kidCup: 250
        }
    }

    var glassImage: String { "Bottles/\(rawValue)-glass" }
    var maskImage: String { "Bottles/\(rawValue)-mask" }
    var thumbImage: String { "Bottles/\(rawValue)-thumb" }

    /// Where the water lives on the hero canvas, as fractions (origin top-left): `top` is the
    /// fill line at 100 %, `bottom` the inner floor at 0 %, `minX...maxX` the widest inner extent.
    struct Span: Sendable {
        let top: CGFloat
        let bottom: CGFloat
        let minX: CGFloat
        let maxX: CGFloat
    }

    /// The water span table in design/bottles/README.md.
    var span: Span {
        switch self {
        case .squareBottle: Span(top: 0.1606, bottom: 0.9417, minX: 0.0606, maxX: 0.9394)
        case .slimGlass: Span(top: 0.0871, bottom: 0.8841, minX: 0.0682, maxX: 0.9318)
        case .glassBottle: Span(top: 0.1258, bottom: 0.9477, minX: 0.2076, maxX: 0.7924)
        case .tumbler: Span(top: 0.2758, bottom: 0.9053, minX: 0.0742, maxX: 0.7030)
        case .sport: Span(top: 0.2152, bottom: 0.9515, minX: 0.1864, maxX: 0.7788)
        case .flask: Span(top: 0.2902, bottom: 0.9492, minX: 0.2061, maxX: 0.7939)
        case .carafe: Span(top: 0.2720, bottom: 0.8750, minX: 0.0576, maxX: 0.9424)
        case .kidCup: Span(top: 0.4250, bottom: 0.7424, minX: 0.2682, maxX: 0.7318)
        }
    }
}

// MARK: - My bottles

/// "My bottles", full screen: the chosen bottle large on the night tone with today's water and
/// its name, a dashed rule, then every bottle as a tile on the canvas with its capacity. A tap
/// picks it at once (selection haptic) and the Water page follows with a spring.
struct WaterBottlesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WaterBottleStyle.storageKey) private var selection: WaterBottleStyle = .squareBottle
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml
    /// Today's fill, shown in the large bottle.
    let fraction: Double

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 3)

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header.tone(.night)
                grid.tone(.canvas)
            }
        }
        .scrollIndicators(.hidden)
        .background {
            // Night above, canvas below, so both overscrolls match the content.
            VStack(spacing: 0) {
                Palette.canvasNight
                Palette.canvas
            }
            .ignoresSafeArea()
        }
        .accessibilityIdentifier("water.bottles")
    }

    private var header: some View {
        VStack(spacing: Space.l) {
            ZStack {
                Text("My bottles").textStyle(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("water.bottles.close")
                    Spacer()
                }
            }
            // A ZStack, so the outgoing and incoming bottles cross-fade in one place.
            ZStack {
                WaterBottle(style: selection, fraction: fraction)
                    .id(selection)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            .containerRelativeFrame(.vertical) { height, _ in height * 0.4 }
            VStack(spacing: Space.xxs) {
                Text(selection.title)
                    .textStyle(.largeTitle)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                Text(unit.total(selection.capacityMl)).textStyle(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current bottle, \(selection.title), \(unit.spoken(selection.capacityMl))")
            .accessibilityIdentifier("water.bottles.current")
            DashedHairline()
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xs)
        .background(Palette.canvasNight)
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: Space.s) {
            ForEach(WaterBottleStyle.allCases) { style in
                Button { pick(style) } label: { tile(style) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(style.title), \(unit.spoken(style.capacityMl))")
                    .accessibilityAddTraits(style == selection ? .isSelected : [])
                    .accessibilityIdentifier("water.bottle.\(style.rawValue)")
            }
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.xl)
        .background(alignment: .top) {
            // The night tone melts into the canvas above the first row, never behind a tile.
            VStack(spacing: 0) {
                LinearGradient(colors: [Palette.canvasNight, Palette.canvas], startPoint: .top, endPoint: .bottom)
                    .frame(height: Space.xl)
                Palette.canvas
            }
        }
    }

    private func tile(_ style: WaterBottleStyle) -> some View {
        let selected = style == selection
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        return VStack(spacing: Space.xs) {
            Image(style.thumbImage)
                .resizable()
                .scaledToFit()
                .frame(height: 112)
                .overlay {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title.weight(.semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Palette.canvas, Palette.onCanvas)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(unit.total(style.capacityMl)).textStyle(.footnote)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.m)
        .background(shape.fill(Palette.canvasWell))
        .overlay(shape.strokeBorder(selected ? Palette.onCanvas : .clear, lineWidth: 2))
        .contentShape(shape)
    }

    private func pick(_ style: WaterBottleStyle) {
        guard style != selection else { return }
        Haptics.selection()
        withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { selection = style }
    }
}
