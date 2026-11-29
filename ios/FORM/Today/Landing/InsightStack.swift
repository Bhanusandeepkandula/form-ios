import SwiftUI
import FormCore

/// The top-ranked insight, and a quiet "2 more insights" link that opens the rest on a sheet.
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
                    Text(moreTitle)
                        .textStyle(.callout).fontWeight(.semibold)
                        .foregroundStyle(Palette.onCanvas.opacity(0.85))
                        .frame(minHeight: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityInputLabels([Text("More insights"), Text("More")])
                .accessibilityIdentifier("insights.more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .sheet(isPresented: $showAll, onDismiss: { runPending() }) {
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

    private var moreTitle: String {
        items.count == 2 ? "1 more insight" : "\(items.count - 1) more insights"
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
