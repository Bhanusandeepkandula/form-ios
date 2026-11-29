import SwiftUI

/// Every suggestion this iPhone has seen, newest first, with what you decided.
struct ProposalHistoryView: View {
    @Environment(AIServices.self) private var ai

    var body: some View {
        List {
            if ai.coach.history.isEmpty {
                ContentUnavailableView("No suggestions yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Plan changes you accept or decline show here."))
                    .accessibilityIdentifier("history.empty")
            } else {
                ForEach(ai.coach.history) { record in
                    HistoryRow(record: record)
                }
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .task { await ai.refreshProposalHistory() }
        .refreshable { await ai.refreshProposalHistory() }
    }
}

private struct HistoryRow: View {
    let record: ProposalRecord

    private var status: ProposalRecord.Status { record.effectiveStatus() }

    private var statusTitle: String {
        switch status {
        case .pending: "Waiting for you"
        case .working: "Checking"
        case .accepted: "Accepted"
        case .rejected: record.isQueued ? "Declined, syncs later" : "Declined"
        case .expired: "Expired"
        case .failed: "Couldn't apply"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(record.proposal.summary.isEmpty ? record.proposal.kindTitle : record.proposal.summary)
                .font(.headline)
            ForEach(record.proposal.changes) { change in
                HStack(alignment: .firstTextBaseline) {
                    Text(change.label).foregroundStyle(.secondary)
                    Spacer()
                    if change.from != nil {
                        Text(ProposalFormat.value(change.from, field: change.field))
                            .strikethrough()
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("to")
                    }
                    Text(ProposalFormat.value(change.to, field: change.field)).fontWeight(.semibold)
                }
                .font(.subheadline)
            }
            Text("\(statusTitle), \((record.decidedAt ?? record.receivedAt).formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(status == .accepted ? Palette.panelAccent : .secondary)
            if let note = record.note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }
}
