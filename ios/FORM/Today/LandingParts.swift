import SwiftUI
import FormCore

// Small pieces every tab landing shares after the declutter pass: one insight with the rest on
// a sheet, a short list that opens to show everything, a one-line safety notice with an info
// button, and a display numeral for heroes. Few words, numbers first.

extension TextStyle {
    /// The biggest hero numeral (water percent, today's kcal, body weight). Scales with Dynamic Type.
    static var numeralDisplay: TextStyle {
        TextStyle(textStyle: .largeTitle, weight: .bold, design: .rounded, displaySize: 76, monospacedDigits: true)
    }
}

// MARK: - Insights

/// One insight card's content, so a landing can show the first and keep the rest on a sheet.
struct InsightItem: Identifiable {
    let id: String
    var kind: InsightCard.Kind
    var symbol: String
    var headline: String
    var evidence: String? = nil
    var series: [Double] = []
    var actionTitle: String? = nil
    var action: (@MainActor () -> Void)? = nil
    /// Accessibility identifier for the card (UI tests).
    var identifier: String? = nil
}

extension InsightItem {
    init(_ insight: DailyInsight, actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil) {
        let kind: InsightCard.Kind = switch insight.kind {
        case .good: .good
        case .watch: .watch
        case .info: .info
        }
        self.init(id: insight.topic.rawValue, kind: kind, symbol: insight.symbol, headline: insight.headline,
                  evidence: insight.evidence, series: insight.series, actionTitle: actionTitle, action: action)
    }
}

/// The top-ranked insight, and a quiet "2 more" link that opens the rest on a sheet.
/// Shows `emptyHeadline` (honest empty state) when there is nothing yet.
struct InsightStack: View {
    let items: [InsightItem]
    var emptyHeadline: String? = nil
    var emptySymbol = "chart.bar.xaxis"

    @State private var showAll = false
    /// An action chosen on the sheet runs once the sheet has gone, so it can present its own.
    @State private var pending: (@MainActor () -> Void)?

    var body: some View {
        VStack(alignment: .trailing, spacing: Space.xxs) {
            if let top = items.first {
                InsightStack.card(top, perform: top.action)
            } else if let emptyHeadline {
                InsightCard(kind: .info, symbol: emptySymbol, headline: emptyHeadline)
            }
            if items.count > 1 {
                Button { showAll = true } label: {
                    HStack(spacing: Space.xxs) {
                        Image(systemName: "sparkles").symbolRenderingMode(.hierarchical)
                        Text("\(items.count - 1) more")
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .textStyle(.callout).fontWeight(.semibold)
                    .foregroundStyle(Palette.onCanvas.opacity(0.85))
                    .frame(minHeight: Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More insights, \(items.count - 1)")
                .accessibilityIdentifier("insights.more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .sheet(isPresented: $showAll, onDismiss: runPending) {
            SheetStack {
                ScrollView {
                    VStack(spacing: Space.s) {
                        ForEach(items) { item in
                            InsightStack.card(item, perform: item.action.map { deferred($0) })
                        }
                    }
                    .padding(.horizontal, Space.gutter)
                    .padding(.vertical, Space.m)
                }
                .scrollIndicators(.hidden)
                .background(Palette.canvas)
                .navigationTitle("Insights")
            }
            .canvasSheet()
        }
    }

    /// Closes the sheet first; the action runs in `runPending` once it has gone.
    private func deferred(_ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        { pending = action; showAll = false }
    }

    private func runPending() {
        guard let action = pending else { return }
        pending = nil
        action()
    }

    @ViewBuilder
    static func card(_ item: InsightItem, perform: (@MainActor () -> Void)?) -> some View {
        let card = InsightCard(kind: item.kind, symbol: item.symbol, headline: item.headline, evidence: item.evidence,
                               series: item.series, actionTitle: perform == nil ? nil : item.actionTitle, action: perform)
        if let identifier = item.identifier {
            card.accessibilityIdentifier(identifier)
        } else {
            card
        }
    }
}

// MARK: - Short list

/// A titled list on one white panel: the first `limit` rows, then "See all" opens the rest in place.
struct ShortList<Item: Identifiable, Row: View>: View {
    let title: String
    let items: [Item]
    var limit = 3
    var emptyTitle: String? = nil
    @ViewBuilder let row: (Item) -> Row

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let preview = LandingTrim.preview(items, limit: limit, expanded: expanded)
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: title, action: items.count > limit ? (expanded ? "Less" : "See all") : nil) {
                withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { expanded.toggle() }
            }
            VStack(spacing: 0) {
                if preview.visible.isEmpty, let emptyTitle {
                    Text(emptyTitle).textStyle(.headline).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
                }
                ForEach(Array(preview.visible.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().overlay(Palette.hairline) }
                    row(item)
                }
            }
            .landingPanel()
        }
    }
}

extension View {
    /// White rounded panel for landing content (no title).
    func landingPanel(padding: CGFloat = Space.m) -> some View {
        tone(.panel)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
    }
}

/// A plain list row: symbol, title, a trailing number and a chevron.
struct LandingLinkRow: View {
    @Environment(\.surfaceTone) private var tone
    let symbol: String
    let title: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: symbol, size: 32)
            Text(title).textStyle(.headline).foregroundStyle(tone.ink).lineLimit(1)
            Spacer(minLength: Space.s)
            if let value {
                Text(value).textStyle(.callout).foregroundStyle(tone.ink2).monospacedDigit().lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.choiceRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Safety

/// A safety notice kept to one short line on the canvas; the info button shows the full text.
struct SafetyLine: View {
    let symbol: String
    let text: String
    let detail: String
    var isAttention = false

    @State private var showDetail = false

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isAttention ? Palette.attentionOnCanvas : Palette.volt)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.callout).fontWeight(.semibold)
                .foregroundStyle(Palette.onCanvas)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { showDetail = true } label: {
                Image(systemName: "info.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.onCanvas.opacity(0.85))
                    .frame(width: Size.minTouch, height: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More about this")
        }
        .padding(.leading, Space.s)
        .background(Capsule().fill(isAttention ? Palette.attentionOnCanvas.opacity(0.18) : Palette.canvasTrack.opacity(0.6)))
        .alert(text, isPresented: $showDetail) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(detail)
        }
        .accessibilityElement(children: .contain)
    }
}
