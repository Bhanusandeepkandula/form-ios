import SwiftUI

/// Flat pastel insight card. Always light-mode ink text, in light and dark (DESIGN.md §2).
struct PastelCard<Content: View>: View {
    @Environment(\.cardRadius) private var radius
    private let fill: Color
    private let content: Content
    private var art: AnyView?
    private var isNight = false

    init(_ pastel: Pastel, @ViewBuilder content: () -> Content) {
        self.fill = pastel.color
        self.content = content()
    }

    /// A stronger fill for the one hero card of a screen (ink text stays readable on it).
    init(fill: Color, @ViewBuilder content: () -> Content) {
        self.fill = fill
        self.content = content()
    }

    /// Bright sunshine yellow, the "do this now" card colour.
    static var sunshine: Color { Color(hex: 0xF9F65E) }

    /// A dark card (the night walk card): light ink on its dark fill, dark scheme inside.
    func night(_ on: Bool = true) -> Self {
        var card = self
        card.isNight = on
        return card
    }

    /// A picture drawn across the whole card, edge to edge, behind the content.
    func art(_ view: some View) -> Self {
        var card = self
        card.art = AnyView(view)
        return card
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        VStack(alignment: .leading, spacing: Space.xs) { content }
            .padding(Space.l - Space.xxs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(fill)
                    art
                }
                .clipShape(shape)
            }
            .tone(isNight ? .night : .panel)
            .environment(\.colorScheme, isNight ? .dark : .light)
            .accessibilityElement(children: .contain)
    }
}

extension View {
    /// A short celebration when `reached` turns true: a pastel banner at the top for a few
    /// seconds, the success haptic and a VoiceOver announcement. Fades under Reduce Motion.
    func goalCelebration(reached: Bool, title: String) -> some View {
        modifier(GoalCelebration(reached: reached, title: title))
    }
}

private struct GoalCelebration: ViewModifier {
    let reached: Bool
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick = 0
    @State private var isShowing = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isShowing {
                    PastelCard(.lemon) {
                        HStack(spacing: Space.s) {
                            Image("Objects/trophy")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 44, height: 44)
                                .accessibilityHidden(true)
                            Text(title).textStyle(.headline)
                            Spacer(minLength: 0)
                        }
                    }
                    .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
                    .padding(.horizontal, Space.gutter)
                    .padding(.top, Space.xs)
                    .onTapGesture {
                        Haptics.tap()
                        isShowing = false
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .accessibilityIdentifier("goal.celebration")
                }
            }
            .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: isShowing)
            .onChange(of: reached) { old, new in
                guard !old, new else { return }
                Haptics.success()
                isShowing = true
                tick += 1
                AccessibilityNotification.Announcement(title).post()
            }
            .task(id: tick) {
                guard tick > 0 else { return }
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled else { return }
                isShowing = false
            }
    }
}

/// Grouped settings: a tinted container holding a title and a white card whose
/// rows are separated by dashed hairlines. Write rows as direct siblings.
struct GroupedPanel<Content: View>: View {
    private let title: String?
    private let content: Content

    @Environment(\.cardRadius) private var radius

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let title {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, Space.s)
                    .padding(.top, Space.xs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { DashedHairline() }
                        row
                    }
                }
            }
            .padding(.horizontal, Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius - 2 - (Space.xxs + 2), style: .continuous).fill(Palette.surface))
        }
        .padding(Space.xxs + 2)
        .background(RoundedRectangle(cornerRadius: radius - 2, style: .continuous).fill(Palette.elevated))
        .tone(.panel)
    }
}

/// A row for `GroupedPanel`: glyph, title, trailing accessory. Wrap it in a Button or
/// NavigationLink yourself.
/// An iOS Settings style icon: a white symbol on a small rounded square of its own colour.
struct IconChip: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(tint))
            .accessibilityHidden(true)
    }
}

struct SettingsRow<Accessory: View>: View {
    private let symbol: String
    private let title: String
    private let tint: Color?
    private let accessory: Accessory
    @Environment(\.surfaceTone) private var tone

    /// `tint` draws the symbol as an iOS Settings style icon on a square of that colour.
    init(symbol: String, title: String, tint: Color? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.title = title
        self.tint = tint
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: Space.s) {
            if let tint {
                IconChip(symbol: symbol, tint: tint)
            } else {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(tone.ink)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            }
            Text(title).textStyle(.body).foregroundStyle(tone.ink)
            Spacer(minLength: Space.s)
            accessory
                .textStyle(.callout)
                .foregroundStyle(tone.ink2)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Accessory == EmptyView {
    init(symbol: String, title: String) {
        self.init(symbol: symbol, title: title) { EmptyView() }
    }
}

/// 1pt dashed rule (4 on, 4 off). Solid at Increase Contrast.
struct DashedHairline: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.colorSchemeContrast) private var contrast

    init() {}

    var body: some View {
        let increased = contrast == .increased
        HairlineShape()
            .stroke(style: StrokeStyle(lineWidth: 1, dash: increased ? [] : [4, 4]))
            .foregroundStyle(increased ? tone.ink.opacity(0.3) : (tone == .panel ? Palette.inkTertiary.opacity(0.45) : tone.hairline))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

private struct HairlineShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// Soft blurred colour glows for the canvas only. Never on white panels or pastel cards.
struct GlowBackground: View {
    enum Style: CaseIterable, Sendable {
        case streak, dusk, coolMorning, sunset, mint, berry
    }

    /// `.subtle` keeps on-canvas body text at 4.5:1 or better on every theme.
    /// `.vivid` keeps 3:1 or better (large numerals, charts, no body text over the glow).
    enum Intensity: Sendable { case subtle, vivid }

    private let style: Style
    private let intensity: Intensity
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ style: Style, intensity: Intensity = .subtle) {
        self.style = style
        self.intensity = intensity
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if style == .dusk {
                    LinearGradient(colors: [Color.white.opacity(0.12 * scale), .clear],
                                   startPoint: .top, endPoint: .center)
                } else {
                    ForEach(Array(style.blobs.enumerated()), id: \.offset) { _, blob in
                        blobView(blob, in: geo.size)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Reduce Transparency: no blur and never the vivid tier (unblurred peaks are only
    /// text-safe at subtle opacities). Increase Contrast: half strength.
    private var scale: Double {
        var s = (intensity == .vivid && !reduceTransparency) ? 2.0 : 1.0
        if contrast == .increased { s *= 0.5 }
        return s
    }

    private func blobView(_ blob: GlowBlob, in size: CGSize) -> some View {
        let r = blob.radius * size.width
        return Circle()
            .fill(RadialGradient(colors: [blob.color.opacity(min(1, blob.opacity * scale)), blob.color.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: r))
            .frame(width: r * 2, height: r * 2)
            .position(x: blob.center.x * size.width, y: blob.center.y * size.height)
            .blur(radius: reduceTransparency ? 0 : blob.blur)
    }
}

/// One radial glow: colour at `opacity` in the centre, clear at `radius` (fraction of width).
private struct GlowBlob {
    let color: Color
    let opacity: Double
    let center: UnitPoint
    let radius: CGFloat
    let blur: CGFloat
}

private extension GlowBackground.Style {
    // Palette: ember 0xFF6A2B, volt 0xEEFF3A, sky 0x7DE3FF, pink 0xFF5FA2, mint 0x3DDC97, lilac 0xC7B8FF.
    var blobs: [GlowBlob] {
        switch self {
        case .streak:
            [GlowBlob(color: Color(hex: 0xFF6A2B), opacity: 0.40, center: UnitPoint(x: 0.05, y: 0.12), radius: 0.60, blur: 50),
             GlowBlob(color: Color(hex: 0xEEFF3A), opacity: 0.22, center: UnitPoint(x: 0.92, y: 0.02), radius: 0.45, blur: 40)]
        case .coolMorning:
            [GlowBlob(color: Color(hex: 0x7DE3FF), opacity: 0.34, center: UnitPoint(x: 0.88, y: 0.0), radius: 0.65, blur: 50),
             GlowBlob(color: .white, opacity: 0.16, center: UnitPoint(x: 0.12, y: 0.08), radius: 0.45, blur: 40)]
        case .sunset:
            [GlowBlob(color: Color(hex: 0xFF6A2B), opacity: 0.40, center: UnitPoint(x: 0.0, y: 1.0), radius: 0.65, blur: 50),
             GlowBlob(color: Color(hex: 0xFF5FA2), opacity: 0.36, center: UnitPoint(x: 1.0, y: 0.08), radius: 0.55, blur: 50)]
        case .mint:
            [GlowBlob(color: Color(hex: 0x3DDC97), opacity: 0.42, center: UnitPoint(x: 1.0, y: 0.92), radius: 0.65, blur: 50),
             GlowBlob(color: Color(hex: 0x7DE3FF), opacity: 0.30, center: UnitPoint(x: 0.08, y: 0.08), radius: 0.50, blur: 40)]
        case .berry:
            [GlowBlob(color: Color(hex: 0xFF5FA2), opacity: 0.36, center: UnitPoint(x: 0.08, y: 0.04), radius: 0.60, blur: 50),
             GlowBlob(color: Color(hex: 0xC7B8FF), opacity: 0.30, center: UnitPoint(x: 0.92, y: 0.88), radius: 0.55, blur: 50)]
        case .dusk:
            []
        }
    }
}

extension View {
    /// Round glass control background on the canvas: Liquid Glass on iOS 26+, a flat
    /// translucent fill before (and whenever Reduce Transparency is on).
    func glassBackground<S: Shape>(_ shape: S) -> some View {
        modifier(GlassBackground(shape: shape))
    }
}

private struct GlassBackground<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if reduceTransparency { solid(content) } else {
                content.glassEffect(.regular.tint(tone == .night ? tone.ink.opacity(0.08) : tone.well).interactive(), in: shape)
            }
        } else {
            solid(content)
        }
    }

    /// A lift in the text colour took text under 4.5:1: white on the Jade canvas in dark mode
    /// (and Ember and Berry with Reduce Transparency), and the attention text of End walk on a
    /// sheet. Canvas and panel use their well instead; the night canvas keeps the lift.
    private func solid(_ content: Content) -> some View {
        content.background(shape.fill(tone == .night ? tone.ink.opacity(reduceTransparency ? 0.24 : 0.16) : tone.well))
    }
}
