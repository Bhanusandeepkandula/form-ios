import SwiftUI
import FormCore

/// Screen body under a native large title: summary first, then panels (DESIGN.md §1).
struct ScreenScroll<Summary: View, Content: View>: View {
    @ViewBuilder var summary: Summary
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                summary
                content
            }
            .padding(.horizontal, Space.gutter)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(Palette.canvas)
    }
}

/// A titled panel. Panels never nest.
struct Panel<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            VStack(alignment: .leading, spacing: Space.s) { content }
                .padding(Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        }
    }
}

/// Measured / Estimate / Planned / Projection / Missing (DESIGN.md §5.9).
struct ProvenanceTag: View {
    let provenance: Provenance

    var body: some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .textStyle(.caption)
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Palette.elevated))
            .fixedSize()
            .accessibilityLabel(title)
    }

    private var title: String {
        switch provenance {
        case .measured: "Measured"
        case .estimated: "Estimate"
        case .planned: "Planned"
        case .projected: "Projection"
        case .missing: "Missing"
        }
    }

    private var symbol: String {
        switch provenance {
        case .measured: "checkmark.seal"
        case .estimated: "wand.and.stars"
        case .planned: "calendar"
        case .projected: "chart.line.uptrend.xyaxis"
        case .missing: "minus"
        }
    }
}

/// Number + unit + label + provenance. Missing shows an em dash, never 0.
struct BigStat: View {
    let label: String
    let value: Double?
    var decimals = 0
    var unit: String? = nil
    var provenance: Provenance = .measured

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value.map { Format.number($0, decimals: decimals) } ?? "—",
                    unit: value == nil ? nil : unit, style: .numeralMedium)
            Text(label).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            ProvenanceTag(provenance: value == nil ? .missing : provenance)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Calm notice for safety and coaching messages.
struct Notice: View {
    let text: String
    var systemImage = "info.circle"
    var isAttention = false

    var body: some View {
        Label {
            Text(text).textStyle(.callout).foregroundStyle(Palette.ink)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(isAttention ? Palette.attention : Palette.inkSecondary)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
            .fill(isAttention ? Palette.attention.opacity(0.14) : Palette.elevated))
    }
}

enum ContentState<Value> { case loading, empty, failed, offline, loaded(Value) }

/// Every async section renders through this.
struct ContentStateView<Value, Content: View>: View {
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
                    Capsule().fill(Palette.elevated).frame(width: [220, 160, 260][i], height: 14)
                }
            }
            .phaseAnimator([0.45, 1]) { view, phase in view.opacity(phase) } animation: { _ in .easeInOut(duration: 0.8) }
            .accessibilityLabel("Loading")
        case .empty:
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(emptyTitle).textStyle(.headline).foregroundStyle(Palette.ink)
                if !emptyMessage.isEmpty {
                    Text(emptyMessage).textStyle(.callout).foregroundStyle(Palette.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .failed:
            ContentUnavailableView {
                Label("Couldn't load", systemImage: "exclamationmark.triangle")
            } actions: {
                if let retry { Button("Try Again", action: retry) }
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
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.isDemo {
            Label("Sample data", systemImage: "eyeglasses")
                .textStyle(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Palette.elevated))
                .accessibilityIdentifier("demo.banner")
        }
    }
}
