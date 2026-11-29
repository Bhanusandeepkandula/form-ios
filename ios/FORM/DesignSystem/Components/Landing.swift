import SwiftUI
import FormCore

// Landing-page building blocks shared by every tab (DESIGN.md §6).
// Short words, SF Symbols, one number per tile. Decisions come from data, never filler.

/// An SF Symbol at a fixed size, no background. The only icon container in the app.
struct SymbolTile: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    var tint: Color? = nil
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.62, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint ?? tone.accent)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Section title with an optional trailing link ("See all").
struct SectionHeader: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    var action: String? = nil
    var perform: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).textStyle(.sectionTitle).foregroundStyle(tone.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let action, let perform {
                Button {
                    Haptics.tap()
                    perform()
                } label: {
                    HStack(spacing: 2) {
                        Text(action)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .textStyle(.subheadline)
                    // Accent text on the canvas falls to 4.4:1 on Berry; the canvas link uses ink.
                    .foregroundStyle(tone == .panel ? tone.accent : tone.ink)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// One number with a symbol and a two-word label. Sits in a two-column grid.
struct StatTile: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let value: String
    var unit: String? = nil
    let label: String
    var tint: Color? = nil
    /// Optional 0...1 progress shown as a thin bar under the number.
    var progress: Double? = nil
    /// Optional provenance tag (Measured, Estimate, Missing…) beside the symbol.
    var provenance: Provenance? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .top) {
                SymbolTile(symbol: symbol, tint: tint, size: 30)
                Spacer(minLength: 0)
                if let provenance { ProvenanceTag(provenance: provenance) }
            }
            Numeral(value: value, unit: unit, style: .numeralMedium)
                .contentTransition(.numericText())
            Text(label).textStyle(.footnote).foregroundStyle(tone.ink2).lineLimit(1)
            if let progress {
                GeometryReader { geo in
                    Capsule().fill(tone.track)
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint ?? tone.accent)
                                .frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                }
                .frame(height: 4)
                .animation(Motion.fill, value: progress)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(Palette.surface))
        .tone(.panel)
        .accessibilityElement(children: .combine)
    }
}

/// Two-column grid of tiles.
struct TileGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dts
    @ViewBuilder var content: Content
    var body: some View {
        // One column at accessibility sizes so one-line tile labels never truncate.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: dts.isAccessibilitySize ? 1 : 2),
                  spacing: Space.s) { content }
    }
}

/// A quick action: symbol over a one-word label, on glass.
struct QuickAction: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let perform: @MainActor () -> Void

    init(_ title: String, symbol: String, perform: @escaping @MainActor () -> Void) {
        self.id = title
        self.title = title
        self.symbol = symbol
        self.perform = perform
    }
}

/// Horizontal row of quick actions on the blue canvas.
struct QuickActionRow: View {
    let actions: [QuickAction]

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(actions) { action in
                Button {
                    Haptics.tap()
                    action.perform()
                } label: {
                    VStack(spacing: Space.xs) {
                        Image(systemName: action.symbol)
                            .font(.title3.weight(.semibold))
                            .symbolRenderingMode(.hierarchical)
                            .frame(height: 24)
                        Text(action.title).textStyle(.caption).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Palette.onCanvas)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .modifier(GlassTile())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("action.\(action.id.lowercased())")
            }
        }
    }
}

/// Liquid Glass on iOS 26, a translucent track before that.
private struct GlassTile: ViewModifier {
    func body(content: Content) -> some View {
        content.glassBackground(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
    }
}

/// A data-driven decision: what the numbers say and the one thing to do about it.
/// Headline is a short sentence. Evidence is the number behind it.
struct InsightCard: View {
    @Environment(\.surfaceTone) private var tone

    enum Kind: Sendable { case good, watch, info }

    let kind: Kind
    let symbol: String
    let headline: String
    var evidence: String? = nil
    /// Small series (oldest first) drawn as a sparkline beside the evidence.
    var series: [Double] = []
    var actionTitle: String? = nil
    var action: (@MainActor () -> Void)? = nil

    // Pastel cards always render in light mode, so these resolve to their light values.
    private var tint: Color {
        switch kind {
        case .good: Palette.success
        case .watch: Palette.attention
        case .info: Palette.panelAccent
        }
    }

    private var pastel: Pastel {
        switch kind {
        case .good: .mint
        case .watch: .peach
        case .info: .sky
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                SymbolTile(symbol: symbol, tint: tint, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).textStyle(.headline).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let evidence {
                        Text(evidence).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                Spacer(minLength: 0)
                if series.count > 1 {
                    Sparkline(values: series, tint: tint).frame(width: 64, height: 28)
                }
            }
            if let actionTitle, let action {
                Button {
                    Haptics.tap()
                    action()
                } label: {
                    Text(actionTitle).textStyle(.headline)
                        .foregroundStyle(Palette.onPanelAccent)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .prominentGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .tint(Palette.panelAccent)
            }
        }
        .padding(Space.m + Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(pastel.color))
        .tone(.panel)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
    }
}

/// Minimal line for a short series. No axes; the evidence text carries the numbers.
struct Sparkline: View {
    let values: [Double]
    var tint: Color = Palette.panelAccent

    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = max(hi - lo, 0.0001)
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))
            let points = values.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat((v - lo) / span)))
            }
            ZStack(alignment: .topLeading) {
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    for pt in points.dropFirst() { p.addLine(to: pt) }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(tint).frame(width: 6, height: 6).position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Concentric progress rings for the tab hero (energy, protein, movement…).
struct RingStack: View {
    struct Ring: Identifiable {
        let id: String
        let progress: Double
        let color: Color
    }

    let rings: [Ring]
    var lineWidth: CGFloat = 14
    var gap: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                let inset = CGFloat(index) * (lineWidth + gap)
                Circle().stroke(ring.color.opacity(0.22), lineWidth: lineWidth)
                    .padding(inset + lineWidth / 2)
                Circle()
                    .trim(from: 0, to: shown ? min(max(ring.progress, 0), 1) : 0)
                    .stroke(ring.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(inset + lineWidth / 2)
            }
        }
        .onAppear {
            withAnimation(Motion.resolve(Motion.fill.delay(0.1), reduceMotion: reduceMotion)) { shown = true }
        }
        .accessibilityHidden(true)
    }
}

/// One row of the ring legend: colour dot, label, value of target.
struct RingLegendRow: View {
    let color: Color
    let label: String
    let value: String
    var target: String? = nil

    var body: some View {
        HStack(spacing: Space.xs) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).textStyle(.caption).foregroundStyle(Palette.onCanvasSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(value).textStyle(.numeralMedium).foregroundStyle(Palette.onCanvas)
                        .contentTransition(.numericText())
                    if let target {
                        Text("/ \(target)").textStyle(.footnote).foregroundStyle(Palette.onCanvasSecondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Wide card with a large SF Symbol and a one-line call to action (next workout, next meal).
struct HeroCard<Trailing: View>: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Palette.volt
    var onTint: Color = Palette.onVolt
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(width: 56, height: 56)
                .background(Circle().fill(onTint.opacity(0.1)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.headline).lineLimit(2)
                if let subtitle { Text(subtitle).textStyle(.footnote).lineLimit(1) }
            }
            Spacer(minLength: 0)
            trailing
        }
        .foregroundStyle(onTint)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(tint))
        .accessibilityElement(children: .combine)
    }
}

extension HeroCard where Trailing == EmptyView {
    init(symbol: String, title: String, subtitle: String? = nil, tint: Color = Palette.volt, onTint: Color = Palette.onVolt) {
        self.init(symbol: symbol, title: title, subtitle: subtitle, tint: tint, onTint: onTint) { EmptyView() }
    }
}
