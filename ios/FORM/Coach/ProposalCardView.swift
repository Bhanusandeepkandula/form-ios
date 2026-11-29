import SwiftUI
import FormCore

/// Inline proposal, compact: what changes in one line, Accept or Not now, and when it expires.
/// The full field-by-field diff, reason and warnings open in a sheet. Nothing changes until
/// the person accepts and the server confirms the proposal is still current.
struct ProposalCardView: View {
    let record: ProposalRecord
    var onAccept: (@MainActor () -> Void)? = nil
    var onReject: (@MainActor () -> Void)? = nil

    @State private var showDetails = false

    private var status: ProposalRecord.Status { record.effectiveStatus() }
    private var proposal: Proposal { record.proposal }
    private var title: String { proposal.summary.isEmpty ? proposal.kindTitle : proposal.summary }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                Haptics.tap()
                showDetails = true
            } label: {
                HStack(alignment: .top, spacing: Space.s) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(title)
                            .textStyle(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        if let change = proposal.changes.first {
                            ProposalChangeLine(change: change, more: proposal.changes.count - 1)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the details")
            .accessibilityIdentifier("coach.proposal.details")

            if let warning = proposal.warnings.first {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .textStyle(.footnote)
                    .foregroundStyle(Palette.attention)
                    .lineLimit(2)
            }

            if status == .pending, let onAccept, let onReject {
                if let note = record.note {
                    Text(note).textStyle(.footnote).foregroundStyle(Palette.attention)
                }
                HStack(spacing: Space.xs) {
                    ProposalAcceptButton(action: onAccept)
                    Button("Not now") {
                        Haptics.tap()
                        onReject()
                    }
                        .textStyle(.callout)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, Space.s)
                        .frame(minHeight: Size.minTouch)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("coach.proposal.reject")
                    Spacer(minLength: 0)
                    if let expires = proposal.expiresAt {
                        Text("Expires \(expires.formatted(.relative(presentation: .named)))")
                            .textStyle(.footnote)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            } else {
                ProposalStatusLine(status: status, note: record.note)
            }
        }
        .padding(Space.l - Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A lilac card on the chat's white sheet: ink text in light and dark, like every pastel.
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Pastel.lilac.color))
        .tone(.panel)
        .environment(\.colorScheme, .light)
        .sheet(isPresented: $showDetails) {
            ProposalDetailSheet(record: record, onAccept: onAccept, onReject: onReject)
                .formSheet(detents: [.medium, .large])
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.proposal")
    }
}

/// Accent capsule, the one primary action on a proposal (on a pastel, so the panel accent).
private struct ProposalAcceptButton: View {
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            Haptics.press()
            action()
        } label: {
            Text("Accept")
                .textStyle(.headline)
                .foregroundStyle(Palette.onPanelAccent)
                .padding(.horizontal, Space.l)
                .frame(minHeight: Size.minTouch)
                .background(Capsule().fill(Palette.panelAccent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.proposal.accept")
    }
}

/// "Calories 2,200 → 2,000 kcal" on one line, with "+2" when more fields change.
struct ProposalChangeLine: View {
    let change: ProposalChange
    var more = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            Text(change.label).foregroundStyle(.secondary)
            if let from = change.from {
                Text(ProposalFormat.value(from, field: change.field)).foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            Text(ProposalFormat.value(change.to, field: change.field))
                .foregroundStyle(.primary)
            if more > 0 {
                Text("+\(more)").foregroundStyle(.tertiary)
            }
        }
        .textStyle(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let to = ProposalFormat.value(change.to, field: change.field)
        var text = change.from.map { "\(change.label), from \(ProposalFormat.value($0, field: change.field)) to \(to)" }
            ?? "\(change.label), \(to)"
        if more > 0 { text += ", and \(more) more" }
        return text
    }
}

/// Everything about one proposal: reason, every change, warnings, confidence and status.
private struct ProposalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let record: ProposalRecord
    let onAccept: (@MainActor () -> Void)?
    let onReject: (@MainActor () -> Void)?

    private var status: ProposalRecord.Status { record.effectiveStatus() }
    private var proposal: Proposal { record.proposal }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(proposal.summary.isEmpty ? proposal.kindTitle : proposal.summary)
                        .textStyle(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let reason = proposal.reason, !reason.isEmpty {
                        Text(reason)
                            .textStyle(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !proposal.changes.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(proposal.changes.enumerated()), id: \.offset) { index, change in
                                if index > 0 { Divider().overlay(Palette.hairline) }
                                ProposalDiffRow(change: change)
                            }
                        }
                        .padding(.horizontal, Space.m)
                        .padding(.vertical, Space.xxs)
                        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
                    }
                    ForEach(proposal.warnings, id: \.self) { warning in
                        Notice(text: warning, isAttention: true)
                    }
                    Text(metaLine).textStyle(.footnote).foregroundStyle(.secondary)
                    ProposalStatusLine(status: status, note: record.note)
                }
                .padding(Space.gutter)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .tone(.panel)
            .navigationTitle("Suggestion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Haptics.press()
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if status == .pending, let onAccept, let onReject {
                    HStack(spacing: Space.s) {
                        PrimaryButton(title: "Accept") { onAccept(); dismiss() }
                        SecondaryButton(title: "Not now") { onReject(); dismiss() }
                    }
                    .tone(.panel)
                    .padding(.horizontal, Space.gutter)
                    .padding(.vertical, Space.xs)
                    .background(Palette.elevated)
                }
            }
        }
        .accessibilityIdentifier("coach.proposal.sheet")
    }

    private var metaLine: String {
        var parts = [proposal.kindTitle]
        if let confidence = proposal.confidenceTitle { parts.append(confidence) }
        if status == .pending, let expires = proposal.expiresAt {
            parts.append("expires \(expires.formatted(.relative(presentation: .named)))")
        }
        return parts.joined(separator: ", ")
    }
}

struct ProposalDiffRow: View {
    @Environment(\.surfaceTone) private var tone
    let change: ProposalChange

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(change.label)
                .textStyle(.callout)
                .foregroundStyle(tone.ink2)
            Spacer(minLength: Space.s)
            if let from = change.from {
                Text(ProposalFormat.value(from, field: change.field))
                    .textStyle(.callout)
                    .strikethrough(true, color: tone.ink3)
                    .foregroundStyle(tone.ink3)
                Image(systemName: "arrow.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tone.ink3)
                    .accessibilityHidden(true)
            }
            Text(ProposalFormat.value(change.to, field: change.field))
                .textStyle(.headline)
                .monospacedDigit()
                .foregroundStyle(tone.ink)
            if ProposalFormat.isEstimate(change.field) {
                ProvenanceTag(provenance: .estimated)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .frame(minHeight: Size.minTouch)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let to = ProposalFormat.value(change.to, field: change.field)
        let estimate = ProposalFormat.isEstimate(change.field) ? ", estimate" : ""
        if let from = change.from {
            return "\(change.label), from \(ProposalFormat.value(from, field: change.field)) to \(to)\(estimate)"
        }
        return "\(change.label), \(to)\(estimate)"
    }
}

struct ProposalStatusLine: View {
    @Environment(\.surfaceTone) private var tone
    let status: ProposalRecord.Status
    let note: String?

    var body: some View {
        switch status {
        case .pending:
            if let note { Text(note).textStyle(.footnote).foregroundStyle(tone.attention) }
        case .working:
            HStack(spacing: Space.xs) {
                ProgressView()
                Text("Checking it's still current").textStyle(.footnote).foregroundStyle(tone.ink2)
            }
        case .accepted:
            line("checkmark.circle.fill", "Accepted", tone.accent)
        case .rejected:
            line("xmark.circle", "Declined", tone.ink2)
        case .expired:
            line("clock", "Expired", tone.ink2)
        case .failed:
            line("exclamationmark.triangle.fill", "Couldn't apply", tone.attention)
        }
    }

    private func line(_ symbol: String, _ title: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol)
                .textStyle(.callout)
                .foregroundStyle(color)
            if let note {
                Text(note).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Human-readable values for proposal fields, with units. Missing is a dash.
enum ProposalFormat {
    static func value(_ value: JSONValue?, field: String) -> String {
        guard let value, !value.isNull else { return Format.missing }
        switch field {
        case "weight_kg": return number(value, unit: "kg", decimals: 1)
        case "height_cm", "waist_cm": return number(value, unit: "cm", decimals: 1)
        case "protein_g": return number(value, unit: "g")
        case "calories": return number(value, unit: "kcal")
        case "weekly_budget_usd": return value.doubleValue.map { "$\(Format.number($0))" } ?? value.displayText
        case "milestone_percent": return number(value, unit: "%", decimals: 1)
        case "duration_minutes": return number(value, unit: "min")
        case "bedtime_minutes", "wake_minutes", "bedtime", "wake_time":
            guard let minutes = ProposalApplier.minutes(from: value) else { return value.displayText }
            return clock(minutes)
        case "activity":
            return value.stringValue.flatMap(ActivityLevel.init(rawValue:))?.title ?? value.displayText
        case "diet":
            return value.stringValue.flatMap(Profile.Diet.init(rawValue:))?.title ?? value.displayText
        default:
            if let low = value["low"]?.doubleValue, let high = value["high"]?.doubleValue { return Format.range(low, high) }
            if let object = value.objectValue {
                let name = object["name"]?.stringValue ?? object["title"]?.stringValue ?? object["recipe"]?.stringValue
                let kcal = object["kcal"]?.doubleValue ?? object["energy_kcal"]?.doubleValue
                if let name { return kcal.map { "\(name), \(Format.number($0)) kcal" } ?? name }
            }
            return value.displayText
        }
    }

    /// Targets and energy figures are estimates; say so next to the number.
    static func isEstimate(_ field: String) -> Bool {
        ["calories", "protein_g", "carbs_g", "fat_g", "tdee", "bmr", "kcal"].contains(field)
    }

    private static func number(_ value: JSONValue, unit: String, decimals: Int = 0) -> String {
        if let low = value["low"]?.doubleValue, let high = value["high"]?.doubleValue {
            return "\(Format.range(low, high, decimals: decimals)) \(unit)"
        }
        guard let n = value.doubleValue else { return value.displayText }
        let shown = n.rounded() == n ? Format.number(n) : Format.number(n, decimals: decimals)
        return unit == "%" ? "\(shown)%" : "\(shown) \(unit)"
    }

    static func clock(_ minutes: Int) -> String {
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        guard let date = Calendar.current.date(from: components) else { return "\(minutes / 60):\(minutes % 60)" }
        return date.formatted(date: .omitted, time: .shortened)
    }
}
