import SwiftUI

/// Flat pastel insight card. Always light-mode ink text, in light and dark (DESIGN.md §2).
struct PastelCard<Content: View>: View {
    private let pastel: Pastel
    private let content: Content

    init(_ pastel: Pastel, @ViewBuilder content: () -> Content) {
        self.pastel = pastel
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) { content }
            .padding(Space.l - Space.xxs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(pastel.color))
            .tone(.panel)
            .environment(\.colorScheme, .light)
            .accessibilityElement(children: .contain)
    }
}

extension View {
    /// A short celebration when `reached` turns true: a pastel banner at the top for a few
    /// seconds, a medium haptic and a VoiceOver announcement. Fades under Reduce Motion.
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
                            Image("Scenes/celebrate")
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
                    .onTapGesture { isShowing = false }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .accessibilityIdentifier("goal.celebration")
                }
            }
            .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: isShowing)
            .onChange(of: reached) { old, new in
                guard !old, new else { return }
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
            .sensoryFeedback(.impact(weight: .medium), trigger: tick)
    }
}

/// Grouped settings: a tinted container holding a title and a white card whose
/// rows are separated by dashed hairlines. Write rows as direct siblings.
struct GroupedPanel<Content: View>: View {
    private let title: String?
    private let content: Content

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
            .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.surface))
        }
        .padding(Space.xxs + 2)
        .background(RoundedRectangle(cornerRadius: Radius.card - 2, style: .continuous).fill(Palette.elevated))
        .tone(.panel)
    }
}

/// A row for `GroupedPanel`: glyph, title, trailing accessory. Wrap it in a Button or
/// NavigationLink yourself.
struct SettingsRow<Accessory: View>: View {
    private let symbol: String
    private let title: String
    private let accessory: Accessory
    @Environment(\.surfaceTone) private var tone

    init(symbol: String, title: String, @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol
        self.title = title
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tone.ink)
                .frame(width: 28)
                .accessibilityHidden(true)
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

/// Soft glows for the canvas only (never under body text on panels).
struct GlowBackground: View {
    enum Style { case streak, dusk }

    private let style: Style

    init(_ style: Style) { self.style = style }

    var body: some View {
        Group {
            switch style {
            case .streak:
                ZStack {
                    RadialGradient(colors: [Palette.volt.opacity(0.55), .clear], center: .top, startRadius: 0, endRadius: 380)
                    RadialGradient(colors: [Palette.glowWarm.opacity(0.45), .clear], center: .bottomLeading, startRadius: 0, endRadius: 340)
                }
            case .dusk:
                LinearGradient(colors: [Color.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                content.glassEffect(.regular.tint(tone.ink.opacity(0.08)).interactive(), in: shape)
            }
        } else {
            solid(content)
        }
    }

    private func solid(_ content: Content) -> some View {
        content.background(shape.fill(tone.ink.opacity(reduceTransparency ? 0.24 : 0.16)))
    }
}
