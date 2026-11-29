import SwiftUI
import FormCore

/// Inline proposal: a field-by-field diff with Accept and Reject. Nothing changes until the
/// user accepts and the server confirms the proposal is still current.
struct ProposalCardView: View {
    let record: ProposalRecord
    var onAccept: (@MainActor () -> Void)? = nil
    var onReject: (@MainActor () -> Void)? = nil

    private var status: ProposalRecord.Status { record.effectiveStatus() }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(record.proposal.summary.isEmpty ? record.proposal.kindTitle : record.proposal.summary)
                .textStyle(.headline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let reason = record.proposal.reason, !reason.isEmpty {
                Text(reason)
                    .textStyle(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !record.proposal.changes.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(record.proposal.changes.enumerated()), id: \.offset) { index, change in
                        if index > 0 { Divider().overlay(Palette.hairline) }
                        ProposalDiffRow(change: change)
                    }
                }
            }

            ForEach(record.proposal.warnings, id: \.self) { warning in
                Notice(text: warning, isAttention: true)
            }

            Text(metaLine)
                .textStyle(.footnote)
                .foregroundStyle(.secondary)

            ProposalStatusLine(status: status, note: record.note)

            if status == .pending, let onAccept, let onReject {
                HStack(spacing: Space.s) {
                    PrimaryButton(title: "Accept", action: onAccept)
                        .accessibilityIdentifier("coach.proposal.accept")
                    SecondaryButton(title: "Reject", action: onReject)
                        .accessibilityIdentifier("coach.proposal.reject")
                }
            }
        }
        .tone(.panel)
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).fill(Palette.surface))
        .sensoryFeedback(.success, trigger: status == .accepted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coach.proposal")
    }

    private var metaLine: String {
        var parts = [record.proposal.kindTitle]
        if let confidence = record.proposal.confidenceTitle { parts.append(confidence) }
        if status == .pending, let expires = record.proposal.expiresAt {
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
                .textStyle(TextStyle(textStyle: .body, weight: .semibold, design: .rounded, monospacedDigits: true))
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
            line("xmark.circle", "Rejected", tone.ink2)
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
        guard let value, !value.isNull else { return "—" }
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
