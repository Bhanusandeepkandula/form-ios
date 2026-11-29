import SwiftUI
import FormCore

/// `OverviewView` opens articles as `OverviewTipArticle(tip:)` in a `.formSheetStyle()` sheet.
typealias OverviewTipArticle = ArticleView

extension OverviewTip {
    /// The pale card colour behind the art, shared by the Overview card and the article header.
    var pastel: Color { Color(hex: 0xE8ECF6) }
}

extension OverviewTip.Category {
    var symbol: String {
        switch self {
        case .walking: "figure.walk"
        case .habits: "leaf.fill"
        case .strength: "dumbbell.fill"
        case .recovery: "figure.cooldown"
        case .hydration: "drop.fill"
        case .nutrition: "fork.knife"
        case .sleep: "moon.zzz.fill"
        }
    }
}

/// A full article: the card's art on its pastel across the top third (the art lags and shrinks
/// a little as the page scrolls over it), then a white page with the title, a few intro lines,
/// the tips and the sources. The close button stays pinned top right.
struct ArticleView: View {
    let tip: OverviewTip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.surfaceTone) private var tone
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .headline) private var symbolWidth: CGFloat = 28
    @State private var closeOnPastel = true

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                page
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Palette.surface)
        .onScrollGeometryChange(for: Bool.self) { geo in
            let headerHeight = max(geo.containerSize.height / 3, 260)
            return geo.contentOffset.y + geo.contentInsets.top < headerHeight - Size.glassControl - Space.m
        } action: { _, onPastel in
            closeOnPastel = onPastel
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .accessibilityIdentifier("overview.article.\(tip.id)")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(tip.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            Label {
                Text(tip.category.title).foregroundStyle(Palette.ink)
            } icon: {
                // Text stays ink: the accent misses 4.5:1 on the pastel on some themes; the
                // symbol only needs 3:1, which every theme's light panel accent clears.
                Image(systemName: tip.category.symbol).foregroundStyle(Palette.panelAccent)
            }
            .textStyle(.headline)
            .accessibilityLabel("\(tip.category.title) article")
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xxl + Space.l)
        .padding(.bottom, Space.l)
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { height, _ in max(height / 3, 260) } // keep in step with closeOnPastel
        .visualEffect { [reduceMotion = self.reduceMotion] content, proxy in
            // Scrolled up: the art lags behind the page (which slides over it) and shrinks a
            // little. The pastel itself stays full-bleed.
            let y = reduceMotion ? 0 : min(proxy.frame(in: .scrollView(axis: .vertical)).minY, 0)
            let h = max(proxy.size.height, 1)
            return content
                .scaleEffect(max(1 + y / h * 0.12, 0.88))
                .offset(y: -y * 0.4)
        }
        // Reaches above the header so a pull down never shows a gap over the pastel.
        .background { tip.pastel.padding(.top, -400) }
        .environment(\.colorScheme, .light)
    }

    private var closeButton: some View {
        GlassIconButton(systemImage: "xmark", accessibilityLabel: "Close") { dismiss() }
            .tone(.panel)
            // Ink on light glass while it sits on the pastel, the page's own scheme below it.
            .environment(\.colorScheme, closeOnPastel ? .light : scheme)
            .padding(Space.m)
            .accessibilityIdentifier("overview.article.close")
    }

    // MARK: Page

    private var page: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(tip.title).textStyle(.title).foregroundStyle(tone.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(tip.intro, id: \.self) { line in
                    Text(line).textStyle(.body).foregroundStyle(tone.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: Space.l) {
                ForEach(tip.points) { point($0) }
            }
            .padding(.top, Space.xs)
            sources
        }
        .padding(.horizontal, Space.gutter)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .readableWidth()
        .background(Palette.surface)
    }

    private func point(_ point: OverviewTip.Point) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: point.symbol)
                .font(.headline)
                .imageScale(.large)
                .foregroundStyle(tone.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(point.title).textStyle(.headline).foregroundStyle(tone.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(point.body).textStyle(.body).foregroundStyle(tone.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            DashedHairline().padding(.bottom, Space.s)
            Text("Sources").textStyle(.headline).foregroundStyle(tone.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(tip.sources) { source in
                if let url = URL(string: source.url) {
                    Button {
                        Haptics.tap()
                        openURL(url)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title).textStyle(.footnote).foregroundStyle(tone.ink)
                                .multilineTextAlignment(.leading)
                                .underline()
                            Text("\(source.publisher), \(String(source.year))").textStyle(.footnote)
                                .foregroundStyle(tone.ink2)
                                .multilineTextAlignment(.leading)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityHint("Opens the source in Safari")
                }
            }
            Text("General information, not medical advice.")
                .textStyle(.footnote).foregroundStyle(tone.ink2)
                .padding(.top, Space.xs)
        }
    }
}
