import SwiftUI
import FormCore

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
