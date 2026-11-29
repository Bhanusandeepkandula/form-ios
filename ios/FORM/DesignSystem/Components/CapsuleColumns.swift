import SwiftUI
import FormCore

/// Seven compact capsules with faint tracks to the goal, for panels and cards. Past days are
/// muted, today is full ink on a canvas or the accent in a panel. The tracker hero uses
/// `CapsuleBarChart` instead.
struct CapsuleColumns: View {
    @Environment(\.surfaceTone) private var tone
    let days: [DatedValue]
    let goal: Double
    var unit: String = "steps"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var selected: Date?

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    column(day, index: index)
                }
            }
            .frame(height: 140)
            HStack(spacing: 10) {
                ForEach(days) { day in
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .textStyle(.caption)
                        .foregroundStyle(calendar.isDateInToday(day.date) ? tone.ink : tone.ink3)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .onAppear { appeared = true }
        .accessibilityElement(children: .contain)
    }

    private func column(_ day: DatedValue, index: Int) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let fraction = min(1, day.value / max(goal, 1))
        return GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(tone.unselected)
                Capsule().fill(isToday ? (tone == .panel ? tone.accent : tone.ink) : tone.muted)
                    .frame(height: max(geo.size.width, geo.size.height * fraction * (appeared ? 1 : 0)))
                    .animation(reduceMotion ? nil : Motion.fill.delay(Double(index) * Motion.barStagger), value: appeared)
                if selected == day.date {
                    Text(Format.compact(day.value))
                        .textStyle(.caption)
                        .foregroundStyle(tone.background)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(tone.ink))
                        .fixedSize()
                        .offset(y: -geo.size.height - 4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(Motion.tap) { selected = selected == day.date ? nil : day.date } }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement()
        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
        .accessibilityValue("\(Format.number(day.value)) \(unit), goal \(Format.number(goal))")
    }
}
