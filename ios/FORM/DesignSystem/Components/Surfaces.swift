import SwiftUI
import FormCore

/// Screen body under a native large title on the theme canvas: summary first, then panels.
/// Pull past the end for a fun fact (`funFact`, default `.general`).
/// Canvas controls must set their own tint: the ambient tint is panelAccent, which can match the canvas.
struct ScreenScroll<Summary: View, Content: View>: View {
    var funFact: FunFactTopic = .general
    @ViewBuilder var summary: Summary
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                summary
                content
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableWidth()
        }
        .bottomReachedHaptic()
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .funFactFooter(funFact)
        .tone(.canvas)
        .background { ThemeCanvasBackground() }
    }
}

/// A titled panel. Panels never nest.
struct Panel<Content: View>: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.cardRadius) private var cardRadius
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.sectionTitle).foregroundStyle(tone.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).textStyle(.footnote).foregroundStyle(tone.ink2)
                }
            }
            VStack(alignment: .leading, spacing: Space.s) { content }
                .tone(.panel)
                .padding(Space.m + Space.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: cardRadius, style: .continuous).fill(Palette.surface))
        }
    }
}

/// Measured / Estimate / Planned / Projection / Missing (DESIGN.md §5.9).
struct ProvenanceTag: View {
    @Environment(\.surfaceTone) private var tone
    let provenance: Provenance

    var body: some View {
        // On the canvas the track (3:1) left ink2 text under 2:1, so tags use the well and ink there.
        Text(provenance.tagTitle)
            .textStyle(.caption)
            .foregroundStyle(tone == .panel ? tone.ink2 : tone.ink)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(tone.well))
            .fixedSize()
            .accessibilityLabel(provenance.tagTitle)
    }
}

extension Provenance {
    /// The short tag word (Measured, Estimate...), shown and read out.
    var tagTitle: String {
        switch self {
        case .measured: "Measured"
        case .estimated: "Estimate"
        case .planned: "Planned"
        case .projected: "Projection"
        case .missing: "Missing"
        }
    }

}

/// Number + unit + label + provenance. Missing shows `Format.missing`, never 0.
struct BigStat: View {
    @Environment(\.surfaceTone) private var tone
    let label: String
    let value: Double?
    var decimals = 0
    var unit: String? = nil
    var provenance: Provenance = .measured

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value.map { Format.number($0, decimals: decimals) } ?? Format.missing,
                    unit: value == nil ? nil : unit, style: .numeralMedium)
            Text(label).textStyle(.caption).foregroundStyle(tone.ink2)
            ProvenanceTag(provenance: value == nil ? .missing : provenance)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Calm notice for safety and coaching messages.
struct Notice: View {
    @Environment(\.surfaceTone) private var tone
    let text: String
    var isAttention = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            if isAttention {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(tone.attention)
                    .accessibilityLabel("Warning")
            }
            Text(text).textStyle(.callout).foregroundStyle(tone.ink)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
            .fill(tone != .panel ? tone.well : (isAttention ? tone.attention.opacity(0.14) : tone.track)))
    }
}

enum ContentState<Value> { case loading, empty, failed, offline, loaded(Value) }

/// Every async section renders through this.
struct ContentStateView<Value, Content: View>: View {
    @Environment(\.surfaceTone) private var tone
    let state: ContentState<Value>
    var emptyTitle = "Nothing here yet"
    var emptyMessage = ""
    var retry: (@MainActor () -> Void)? = nil
    @ViewBuilder var content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading:
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(tone.track).frame(width: [220, 160, 260][i], height: 14)
                }
            }
            .phaseAnimator([0.45, 1]) { view, phase in view.opacity(phase) } animation: { _ in .easeInOut(duration: 0.8) }
            .accessibilityLabel("Loading")
        case .empty:
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(emptyTitle).textStyle(.headline).foregroundStyle(tone.ink)
                if !emptyMessage.isEmpty {
                    Text(emptyMessage).textStyle(.callout).foregroundStyle(tone.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .failed:
            ContentUnavailableView {
                Label("Couldn't load", systemImage: "exclamationmark.triangle")
            } actions: {
                if let retry {
                    Button("Try again") {
                        Haptics.tap()
                        retry()
                    }
                    // The ambient panelAccent tint is Cobalt on the Cobalt canvas.
                    .tint(tone == .panel ? tone.accent : tone.ink)
                }
            }
        case .offline:
            ContentUnavailableView("You're offline", systemImage: "wifi.slash",
                                   description: Text("Your logs are saved on this iPhone and will sync later."))
        case .loaded(let value):
            content(value)
        }
    }
}

/// Labels sample data wherever it appears.
struct DemoBanner: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.isDemo {
            Text("Sample data")
                .textStyle(.caption)
                .foregroundStyle(tone == .panel ? tone.ink2 : tone.ink)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(tone.well))
                .accessibilityIdentifier("demo.banner")
        }
    }
}

// MARK: - Canvas navigation bar

private struct CanvasNavigationBar: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let lightText = scheme == .dark || ThemeStore.shared.theme.colors.canvasUsesLightText
        content.toolbarColorScheme(lightText ? .dark : .light, for: .navigationBar)
    }
}

extension View {
    /// Navigation bar text that reads on the theme canvas (white on Cobalt, ink on Daylight).
    /// Use it on canvas screens instead of forcing a dark navigation bar.
    func canvasNavigationBar() -> some View { modifier(CanvasNavigationBar()) }

    /// A toolbar button on a `canvasNavigationBar()` screen. The ambient panelAccent tint would draw
    /// it Cobalt on Cobalt (1:1), so the bar item takes the canvas ink. Menus: put
    /// `.foregroundStyle(Palette.onCanvas)` on the label instead so their items keep panelAccent.
    func canvasBarButton() -> some View { tint(Palette.onCanvas) }
}
