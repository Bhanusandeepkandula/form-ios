import SwiftUI
import FormCore

/// A month of days, each a small ring filled by how many goals were met. Swipe or use the
/// chevrons to change month; tap a day to open it.
struct HistoryCalendar: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let data: HistoryData
    let goals: HistoryGoals
    let onSelect: @MainActor (Date) -> Void

    @State private var month = HistoryStats.startOfMonth(.now, calendar: .current)

    private var calendar: Calendar { data.calendar }
    private var today: Date { calendar.startOfDay(for: .now) }
    private var thisMonth: Date { HistoryStats.startOfMonth(.now, calendar: calendar) }
    private var firstMonth: Date { HistoryStats.startOfMonth(data.earliest ?? .now, calendar: calendar) }
    private var canGoBack: Bool { month > firstMonth }
    private var canGoForward: Bool { month < thisMonth }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            Grid(horizontalSpacing: 0, verticalSpacing: Space.xxs) {
                GridRow {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol).textStyle(.caption).foregroundStyle(tone.ink3)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                let cells = HistoryStats.monthGrid(for: month, calendar: calendar)
                ForEach(0..<(cells.count / 7), id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            cell(cells[row * 7 + column])
                        }
                    }
                }
            }
            .id(month)
            .transition(.opacity)
            legend
        }
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > abs(value.translation.height), abs(dx) > 40 else { return }
            step(dx < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history.calendar")
    }

    private var header: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year()))
                .textStyle(.headline).foregroundStyle(tone.ink)
                .contentTransition(.numericText())
            Spacer()
            monthButton("chevron.left", label: "Previous month", enabled: canGoBack, id: "history.calendar.prev") { step(-1) }
            monthButton("chevron.right", label: "Next month", enabled: canGoForward, id: "history.calendar.next") { step(1) }
        }
    }

    private func monthButton(_ symbol: String, label: String, enabled: Bool, id: String,
                             action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(width: Size.minTouch, height: Size.minTouch)
                .foregroundStyle(enabled ? tone.accent : tone.ink3.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var legend: some View {
        HStack(spacing: Space.s) {
            ForEach([0.0, 0.5, 1.0], id: \.self) { fraction in
                DayRing(fraction: fraction, complete: fraction == 1, size: 14, lineWidth: 2.5)
            }
            Text("Goals met").textStyle(.caption).foregroundStyle(tone.ink2)
            Spacer()
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ date: Date?) -> some View {
        if let date {
            let isFuture = date > today
            let completion = HistoryStats.completion(data.record(for: date), goals: goals)
            let isToday = calendar.isDate(date, inSameDayAs: today)
            Button {
                Haptics.tap()
                onSelect(date)
            } label: {
                ZStack {
                    if !isFuture {
                        DayRing(fraction: completion.hasData ? completion.fraction : 0, complete: completion.isComplete,
                                size: 36, lineWidth: 3)
                    }
                    Text(date.formatted(.dateTime.day()))
                        .textStyle(isToday ? .headline : .caption)
                        .foregroundStyle(completion.isComplete ? tone.onAccent : (isFuture ? tone.ink3.opacity(0.5) : tone.ink))
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isFuture)
            .accessibilityLabel((isToday ? "Today, " : "") + date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .accessibilityValue(completion.hasData
                                ? "\(completion.met.count) of \(completion.possible.count) goals"
                                : "Nothing logged")
            .accessibilityIdentifier("history.day.\(Self.dayKey(date, calendar: calendar))")
        } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: Size.minTouch).accessibilityHidden(true)
        }
    }

    private func step(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: month),
              next >= firstMonth, next <= thisMonth else { return }
        Haptics.selection()
        withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { month = next }
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// One day's ring: a track, an accent arc for the share of goals met, filled when all were met.
struct DayRing: View {
    @Environment(\.surfaceTone) private var tone
    let fraction: Double
    var complete = false
    var size: CGFloat = 36
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            if complete {
                Circle().fill(tone.accent)
            } else {
                Circle().stroke(tone.track, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(tone.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
