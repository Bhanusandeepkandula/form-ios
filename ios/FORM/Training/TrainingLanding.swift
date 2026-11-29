import SwiftUI
import Charts
import FormCore

// Pieces of the Training landing: the week strip and the weekly sessions chart.

/// Seven day capsules, Monday first. Done is a filled accent capsule with a check, today is
/// outlined in the accent, rest shows a moon, a missed day is crossed out. Tap opens the day,
/// long-press offers missed and undo.
struct WeekStrip: View {
    @Environment(\.surfaceTone) private var tone
    let sessions: [PlannedSession]
    let today: TrainingWeekday
    let completedIDs: Set<String>
    let canMarkMissed: @MainActor (PlannedSession) -> Bool
    let canUndo: @MainActor (PlannedSession) -> Bool
    let open: @MainActor (PlannedSession) -> Void
    let markMissed: @MainActor (PlannedSession) -> Void
    let undo: @MainActor (PlannedSession) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(sessions) { session in
                Button {
                    if session.focus != .rest { open(session) }
                } label: {
                    DayCapsule(session: session, isToday: session.weekday == today, isDone: completedIDs.contains(session.id),
                               isPast: session.weekday < today)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if session.focus != .rest {
                        Button("Open", systemImage: "arrow.up.forward.app") { open(session) }
                    }
                    if canMarkMissed(session) {
                        Button("Mark as missed", systemImage: "forward") { markMissed(session) }
                    }
                    if canUndo(session) {
                        Button("Undo missed", systemImage: "arrow.uturn.backward") { undo(session) }
                    }
                }
                .accessibilityAction(named: "Mark as missed") { if canMarkMissed(session) { markMissed(session) } }
                .accessibilityIdentifier("training.day.\(session.weekday.rawValue)")
            }
        }
        .sensoryFeedback(.success, trigger: completedIDs.count)
    }
}

private struct DayCapsule: View {
    @Environment(\.surfaceTone) private var tone
    let session: PlannedSession
    let isToday: Bool
    let isDone: Bool
    let isPast: Bool

    private var isMissed: Bool { session.status == .missed }
    private var isRest: Bool { session.focus == .rest }

    private var symbol: String {
        if isDone { return "checkmark" }
        if isMissed { return "xmark" }
        if isRest { return "moon.fill" }
        return session.focus.symbol
    }

    private var fill: Color {
        if isDone { return tone.accent }
        return tone.track
    }

    private var symbolColor: Color {
        if isDone { return tone.onAccent }
        if isToday { return tone.accent }
        if isRest || isMissed || isPast { return tone.ink3 }
        return tone.ink2
    }

    var body: some View {
        VStack(spacing: Space.xxs) {
            Text(String(session.weekday.short.prefix(1)))
                .textStyle(.caption)
                .foregroundStyle(isToday ? tone.accent : tone.ink3)
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(symbolColor)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(fill))
                .overlay {
                    if isToday && !isDone {
                        Capsule().strokeBorder(tone.accent, lineWidth: 2)
                    }
                }
                .opacity(isMissed ? 0.6 : 1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.weekday.title), \(session.title)")
        .accessibilityValue(status)
    }

    private var status: String {
        if isDone { return "Done" }
        if isMissed { return "Missed" }
        if isRest { return "Rest" }
        var parts: [String] = []
        if isToday { parts.append("Today") }
        if session.minutes > 0 { parts.append("\(session.minutes) minutes") }
        if session.status == .moved, let from = session.movedFrom { parts.append("moved from \(from.title)") }
        return parts.joined(separator: ", ")
    }
}

/// Finished sessions per week for the last six weeks, with this week's plan as a dashed rule.
struct WeeklySessionsChart: View {
    @Environment(\.surfaceTone) private var tone
    let weeks: [TrainingWeekTotal]
    let planned: Int
    @State private var selection: Date?

    private var selected: TrainingWeekTotal? {
        guard let selection else { return nil }
        return weeks.min { abs($0.weekStart.timeIntervalSince(selection)) < abs($1.weekStart.timeIntervalSince(selection)) }
    }

    private var summary: String {
        let counts = weeks.map(\.sessions)
        let range = "\(counts.min() ?? 0) to \(counts.max() ?? 0)"
        return "Last \(weeks.count) weeks, \(range) sessions a week. This week \(weeks.last?.sessions ?? 0) of \(planned) planned."
    }

    var body: some View {
        Chart {
            ForEach(weeks) { w in
                BarMark(x: .value("Week", w.weekStart, unit: .weekOfYear), y: .value("Sessions", w.sessions), width: .ratio(0.5))
                    .foregroundStyle(w.weekStart == weeks.last?.weekStart ? tone.accent : tone.ink3.opacity(0.45))
                    .cornerRadius(6)
                    .opacity(selected == nil || selected?.weekStart == w.weekStart ? 1 : 0.4)
                    .accessibilityLabel("Week of \(w.weekStart.formatted(.dateTime.day().month(.abbreviated)))")
                    .accessibilityValue("\(w.sessions) sessions")
            }
            if planned > 0 {
                RuleMark(y: .value("Plan", planned))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .foregroundStyle(tone.ink)
                    .annotation(position: .top, alignment: .leading) {
                        Label("Plan \(planned)", systemImage: "target")
                            .textStyle(.caption).foregroundStyle(tone.ink2)
                    }
                    .accessibilityHidden(true)
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.weekStart, unit: .weekOfYear))
                    .foregroundStyle(tone.hairline)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(selected.sessions)")
                            .textStyle(.caption)
                            .foregroundStyle(tone.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(tone.accent))
                    }
            }
        }
        .chartYScale(domain: 0...(max(planned, weeks.map(\.sessions).max() ?? 0, 1) + 1))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(tone.hairline)
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .weekOfYear, count: 1)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(.dateTime.day().month(.narrow)))
                    }
                }
            }
        }
        .chartXSelection(value: $selection)
        .sensoryFeedback(.selection, trigger: selection)
        .frame(height: 160)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(summary)
        .accessibilityIdentifier("training.weekChart")
    }
}

/// The capsule inside the hero card ("Start", "Resume").
struct HeroActionLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .textStyle(.headline)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Palette.volt)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTouch)
            .background(Capsule().fill(Palette.onVolt))
    }
}
