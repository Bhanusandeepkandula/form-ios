import SwiftUI
import FormCore

/// The bottles the person can pick for the Water page. Each is drawn from SwiftUI paths in a unit
/// square mapped onto its frame (FORM's own shapes). Saved under `WaterBottleStyle.storageKey`.
enum WaterBottleStyle: String, CaseIterable, Identifiable, Sendable {
    case squareBottle, slimGlass, glassBottle, tumbler, sport, flask, carafe, kidCup

    static let storageKey = "water.bottle"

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

    /// Width over height of the whole drawing.
    var aspect: CGFloat {
        switch self {
        case .squareBottle: 0.5
        case .slimGlass: 0.5
        case .glassBottle: 0.36
        case .tumbler: 0.72
        case .sport: 0.44
        case .flask: 0.42
        case .carafe: 0.66
        case .kidCup: 0.8
        }
    }

    /// The water's vertical extent inside the drawing (unit coordinates): empty at the bottom, full at the top.
    var waterSpan: ClosedRange<CGFloat> {
        switch self {
        case .squareBottle: 0.12...0.99
        case .slimGlass: 0.06...0.92
        case .glassBottle: 0.14...0.98
        case .tumbler: 0.16...0.98
        case .sport: 0.24...0.98
        case .flask: 0.2...0.98
        case .carafe: 0.12...0.98
        case .kidCup: 0.32...0.98
        }
    }

    /// The body's horizontal extent, for the glass highlight and the quarter ticks.
    var bodySpanX: ClosedRange<CGFloat> {
        switch self {
        case .squareBottle: 0.02...0.98
        case .slimGlass: 0.1...0.9
        case .glassBottle: 0.04...0.96
        case .tumbler: 0.1...0.66
        case .sport: 0.08...0.92
        case .flask: 0.06...0.94
        case .carafe: 0.08...0.92
        case .kidCup: 0.22...0.78
        }
    }

    enum Part { case body, cap, handle }

    /// A part of the bottle in `r`, or nil when this bottle has none.
    func path(_ part: Part, in r: CGRect) -> Path? {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, radius: CGFloat) -> Path {
            Path(roundedRect: CGRect(origin: p(x0, y0), size: CGSize(width: (x1 - x0) * r.width, height: (y1 - y0) * r.height)),
                 cornerRadius: radius * r.width, style: .continuous)
        }
        switch (self, part) {
        // Square bottle: a flat slab with small corners and a short centred screw cap.
        case (.squareBottle, .body): return rect(0.02, 0.1, 0.98, 1, radius: 0.06)
        case (.squareBottle, .cap): return rect(0.32, 0, 0.68, 0.1, radius: 0.04)

        // Slim glass: tapers to a thick base, no lid.
        case (.slimGlass, .body):
            var path = Path()
            path.move(to: p(0.04, 0.04))
            path.addLine(to: p(0.96, 0.04))
            path.addLine(to: p(0.86, 0.94))
            path.addQuadCurve(to: p(0.78, 0.99), control: p(0.85, 0.99))
            path.addLine(to: p(0.22, 0.99))
            path.addQuadCurve(to: p(0.14, 0.94), control: p(0.15, 0.99))
            path.closeSubpath()
            return path

        // Tall glass bottle: long neck, soft shoulders, a cork-like cap.
        case (.glassBottle, .body):
            var path = Path()
            path.move(to: p(0.34, 0.12))
            path.addLine(to: p(0.66, 0.12))
            path.addLine(to: p(0.66, 0.28))
            path.addCurve(to: p(0.96, 0.44), control1: p(0.66, 0.36), control2: p(0.96, 0.36))
            path.addLine(to: p(0.96, 0.92))
            path.addQuadCurve(to: p(0.84, 0.99), control: p(0.96, 0.99))
            path.addLine(to: p(0.16, 0.99))
            path.addQuadCurve(to: p(0.04, 0.92), control: p(0.04, 0.99))
            path.addLine(to: p(0.04, 0.44))
            path.addCurve(to: p(0.34, 0.28), control1: p(0.04, 0.36), control2: p(0.34, 0.36))
            path.closeSubpath()
            return path
        case (.glassBottle, .cap): return rect(0.3, 0, 0.7, 0.12, radius: 0.06)

        // Handle tumbler: a cup tapering to a narrow base, a flat lid with a straw, a side handle.
        case (.tumbler, .body):
            var path = Path()
            path.move(to: p(0.06, 0.15))
            path.addLine(to: p(0.70, 0.15))
            path.addLine(to: p(0.62, 0.95))
            path.addQuadCurve(to: p(0.56, 0.99), control: p(0.615, 0.99))
            path.addLine(to: p(0.20, 0.99))
            path.addQuadCurve(to: p(0.14, 0.95), control: p(0.145, 0.99))
            path.closeSubpath()
            return path
        case (.tumbler, .cap):
            var path = rect(0.03, 0.07, 0.73, 0.15, radius: 0.04)
            path.addPath(rect(0.47, 0, 0.53, 0.07, radius: 0.02))
            return path
        case (.tumbler, .handle):
            var path = Path()
            path.move(to: p(0.69, 0.24))
            path.addCurve(to: p(0.94, 0.34), control1: p(0.86, 0.22), control2: p(0.94, 0.26))
            path.addLine(to: p(0.94, 0.54))
            path.addCurve(to: p(0.65, 0.64), control1: p(0.94, 0.62), control2: p(0.80, 0.64))
            return path

        // Sport bottle: rounded body, a flip cap with a spout, a carry loop.
        case (.sport, .body): return rect(0.08, 0.22, 0.92, 0.99, radius: 0.22)
        case (.sport, .cap):
            var path = rect(0.12, 0.12, 0.88, 0.22, radius: 0.05)
            path.addPath(rect(0.32, 0.02, 0.62, 0.12, radius: 0.1))
            return path
        case (.sport, .handle):
            var path = Path()
            path.move(to: p(0.88, 0.14))
            path.addQuadCurve(to: p(0.88, 0.32), control: p(1.0, 0.2))
            return path

        // Flask: insulated, rounded shoulders into a narrower neck and a tall cap.
        case (.flask, .body):
            var path = Path()
            path.move(to: p(0.22, 0.17))
            path.addLine(to: p(0.78, 0.17))
            path.addCurve(to: p(0.94, 0.30), control1: p(0.90, 0.19), control2: p(0.94, 0.24))
            path.addLine(to: p(0.94, 0.92))
            path.addQuadCurve(to: p(0.80, 0.99), control: p(0.94, 0.99))
            path.addLine(to: p(0.20, 0.99))
            path.addQuadCurve(to: p(0.06, 0.92), control: p(0.06, 0.99))
            path.addLine(to: p(0.06, 0.30))
            path.addCurve(to: p(0.22, 0.17), control1: p(0.06, 0.24), control2: p(0.10, 0.19))
            path.closeSubpath()
            return path
        case (.flask, .cap): return rect(0.22, 0, 0.78, 0.17, radius: 0.08)

        // Round carafe: a bulb with a slim neck and a flared lip.
        case (.carafe, .body):
            var path = Path()
            path.move(to: p(0.28, 0.08))
            path.addLine(to: p(0.72, 0.08))
            path.addQuadCurve(to: p(0.64, 0.14), control: p(0.64, 0.09))
            path.addLine(to: p(0.64, 0.36))
            path.addCurve(to: p(0.98, 0.70), control1: p(0.88, 0.42), control2: p(0.98, 0.54))
            path.addCurve(to: p(0.50, 0.99), control1: p(0.98, 0.88), control2: p(0.76, 0.99))
            path.addCurve(to: p(0.02, 0.70), control1: p(0.24, 0.99), control2: p(0.02, 0.88))
            path.addCurve(to: p(0.36, 0.36), control1: p(0.02, 0.54), control2: p(0.12, 0.42))
            path.addLine(to: p(0.36, 0.14))
            path.addQuadCurve(to: p(0.28, 0.08), control: p(0.36, 0.09))
            path.closeSubpath()
            return path
        case (.carafe, .cap): return rect(0.38, 0, 0.62, 0.08, radius: 0.04)

        // Kid cup: a short body, a domed lid with a spout, two handles.
        case (.kidCup, .body): return rect(0.22, 0.30, 0.78, 0.99, radius: 0.12)
        case (.kidCup, .cap):
            var path = Path()
            path.move(to: p(0.20, 0.31))
            path.addCurve(to: p(0.80, 0.31), control1: p(0.24, 0.18), control2: p(0.76, 0.18))
            path.closeSubpath()
            path.addPath(rect(0.42, 0.04, 0.58, 0.24, radius: 0.08))
            return path
        case (.kidCup, .handle):
            var path = Path()
            path.move(to: p(0.22, 0.44))
            path.addCurve(to: p(0.22, 0.74), control1: p(0.0, 0.44), control2: p(0.0, 0.74))
            path.move(to: p(0.78, 0.44))
            path.addCurve(to: p(0.78, 0.74), control1: p(1.0, 0.44), control2: p(1.0, 0.74))
            return path

        default: return nil
        }
    }
}

/// One part of a bottle as a Shape (empty when the bottle has no such part).
struct WaterBottlePart: Shape {
    let style: WaterBottleStyle
    let part: WaterBottleStyle.Part

    func path(in rect: CGRect) -> Path { style.path(part, in: rect) ?? Path() }
}

// MARK: - My bottles

/// "My bottles": the chosen bottle large at the top, then a grid of every bottle with its
/// capacity. Picking one saves it at once; the Water page redraws in that shape.
struct WaterBottlePicker: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WaterBottleStyle.storageKey) private var selection: WaterBottleStyle = .squareBottle
    @AppStorage(WaterUnit.storageKey) private var unit: WaterUnit = .ml

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("My bottles").textStyle(.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
                        .accessibilityIdentifier("sheet.close")
                }
                VStack(spacing: Space.s) {
                    WaterBottle(style: selection, fraction: 0.6)
                        .frame(height: 220)
                        .id(selection)
                    Text(selection.title).textStyle(.sectionTitle).multilineTextAlignment(.center)
                    Text(unit.total(selection.capacityMl)).textStyle(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Current bottle, \(selection.title), \(unit.spoken(selection.capacityMl))")
                DashedHairline()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Space.s)], spacing: Space.s) {
                    ForEach(WaterBottleStyle.allCases) { style in
                        Button {
                            Haptics.selection()
                            selection = style
                        } label: { tile(style) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(style.title), \(unit.spoken(style.capacityMl))")
                            .accessibilityAddTraits(style == selection ? .isSelected : [])
                            .accessibilityIdentifier("water.bottle.\(style.rawValue)")
                    }
                }
            }
            .padding(Space.gutter)
        }
        .accessibilityIdentifier("water.bottles")
    }

    private func tile(_ style: WaterBottleStyle) -> some View {
        let selected = style == selection
        return VStack(spacing: Space.xs) {
            WaterBottle(style: style, fraction: 0.6, waveAmplitude: 0)
                .frame(height: 84)
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Palette.onPanelAccent, Palette.panelAccent)
                            .offset(x: 14, y: -6)
                    }
                }
            Text(style.title).textStyle(.footnote).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center).lineLimit(2)
            Text(unit.total(style.capacityMl)).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.m)
        .padding(.horizontal, Space.xs)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.elevated))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                .strokeBorder(selected ? Palette.panelAccent : .clear, lineWidth: 2)
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
    }
}
