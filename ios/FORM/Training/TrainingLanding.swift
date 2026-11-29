import SwiftUI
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
        HStack(spacing: Space.xs) {
            ForEach(sessions) { session in
                Button {
                    // A rest day opens nothing, so it plays nothing.
                    guard session.focus != .rest else { return }
                    Haptics.tap()
                    open(session)
                } label: {
                    DayCapsule(session: session, isToday: session.weekday == today, isDone: completedIDs.contains(session.id),
                               isPast: session.weekday < today)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if session.focus != .rest {
                        Button("Open", systemImage: "arrow.up.forward.app") {
                            Haptics.tap()
                            open(session)
                        }
                    }
                    if canMarkMissed(session) {
                        Button("Mark as missed", systemImage: "forward") {
                            Haptics.tap()
                            markMissed(session)
                        }
                    }
                    if canUndo(session) {
                        Button("Undo missed", systemImage: "arrow.uturn.backward") {
                            Haptics.warning()
                            undo(session)
                        }
                    }
                }
                .accessibilityAction(named: "Mark as missed") { if canMarkMissed(session) { markMissed(session) } }
                .accessibilityIdentifier("training.day.\(session.weekday.rawValue)")
            }
        }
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
