import SwiftUI
import FormCore

/// The page pattern: one cobalt hero, then a sheet that rises over it (DESIGN.md §1, §5.1).
struct HeroPage<Hero: View, Content: View>: View {
    @ViewBuilder var hero: Hero
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.gutter)
                    .padding(.top, Space.s)
                    .padding(.bottom, Space.xl + Space.l)
                VStack(alignment: .leading, spacing: Space.l) { content }
                    .padding(.horizontal, Space.gutter)
                    .padding(.top, Space.l)
                    .padding(.bottom, Space.xxl)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
                            .fill(Palette.sheet)
                            .shadow(color: Palette.ink.opacity(0.10), radius: 16, y: -8)
                            .ignoresSafeArea(edges: .bottom)
                    )
                    .padding(.top, -Space.l)
            }
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) {
            VStack(spacing: 0) { Palette.heroGradient.frame(height: 560); Palette.sheet }
                .ignoresSafeArea()
        }
    }
}

/// A titled section on a sheet. Not a card — sections never nest.
struct SheetSection<Accessory: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.title).foregroundStyle(Palette.ink)
                    if let subtitle { Text(subtitle).textStyle(.callout).foregroundStyle(Palette.inkSecondary) }
                }
                Spacer()
                accessory
            }
            content
        }
    }
}

extension SheetSection where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, subtitle: subtitle, accessory: { EmptyView() }, content: content)
    }
}

/// MEASURED / ESTIMATE / PLANNED / PROJECTION / MISSING chip (DESIGN.md §5.11).
struct ProvenanceTag: View {
    let provenance: Provenance
    var onHero = false

    var body: some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .textStyle(.label)
            .foregroundStyle(onHero ? Palette.onHeroSecondary : Palette.inkSecondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(onHero ? Palette.onHero.opacity(0.12) : Palette.sheetRaised))
            .accessibilityLabel(title.lowercased())
    }

    private var title: String {
        switch provenance {
        case .measured: "measured"
        case .estimated: "estimate"
        case .planned: "planned"
        case .projected: "projection"
        case .missing: "missing"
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

/// Numeral + unit + label + provenance (DESIGN.md §5.6). Missing shows an em dash, never 0.
struct BigStat: View {
    let label: String
    let value: Double?
    var decimals = 0
    var unit: String? = nil
    var provenance: Provenance = .measured
    var onHero = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value.map { Format.number($0, decimals: decimals) } ?? "—",
                    unit: value == nil ? nil : unit,
                    style: .numeralMedium,
                    color: onHero ? Palette.onHero : Palette.ink)
            Text(label).textStyle(.caption).foregroundStyle(onHero ? Palette.onHeroSecondary : Palette.inkSecondary)
            ProvenanceTag(provenance: value == nil ? .missing : provenance, onHero: onHero)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum ContentState<Value> { case loading, empty, failed, offline, loaded(Value) }

/// Every async section renders through this (DESIGN.md §5.10).
struct ContentStateView<Value, Content: View>: View {
    let state: ContentState<Value>
    var emptyTitle = "nothing here yet."
    var emptyMessage = ""
    var emptyAction: (title: String, action: @MainActor () -> Void)? = nil
    var retry: (@MainActor () -> Void)? = nil
    @ViewBuilder var content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading:
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(Palette.sheetRaised).frame(width: [220, 160, 260][i], height: 14)
                }
            }
            .phaseAnimator([0.45, 1]) { view, phase in view.opacity(phase) } animation: { _ in .easeInOut(duration: 0.8) }
            .accessibilityLabel("loading")
        case .empty:
            ContentUnavailableView {
                Text(emptyTitle).textStyle(.headline)
            } description: {
                Text(emptyMessage).textStyle(.callout)
            } actions: {
                if let emptyAction { Button(emptyAction.title, action: emptyAction.action).buttonStyle(.primary) }
            }
        case .failed:
            ContentUnavailableView {
                Label("couldn't load.", systemImage: "exclamationmark.triangle")
            } actions: {
                if let retry { Button("try again", action: retry) }
            }
        case .offline:
            ContentUnavailableView("you're offline.", systemImage: "wifi.slash",
                                   description: Text("your logs are saved on this iPhone and will sync later."))
        case .loaded(let value):
            content(value)
        }
    }
}
