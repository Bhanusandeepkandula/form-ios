import SwiftUI
import FormCore

/// Seven thick capsules with ghost tracks to the goal (DESIGN.md §5.3).
struct CapsuleColumns: View {
    let days: [DatedValue]
    let goal: Double
    var unit: String = "steps"
    var surface: Surface = .hero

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
            .frame(height: 150)
            HStack(spacing: 10) {
                ForEach(days) { day in
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .textStyle(.caption)
                        .foregroundStyle(secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .onAppear { appeared = true }
        .accessibilityElement(children: .contain)
    }

    private var secondary: Color { surface == .hero ? Palette.onHeroSecondary : Palette.inkTertiary }

    private func column(_ day: DatedValue, index: Int) -> some View {
        let isToday = calendar.isDateInToday(day.date)
        let fraction = min(1, day.value / max(goal, 1))
        let fill: Color = isToday ? Palette.volt : (surface == .hero ? Palette.onHero : Palette.heroCanvas)
        return GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(surface == .hero ? Palette.heroTrack : Palette.sheetRaised)
                Capsule().fill(fill)
                    .frame(height: max(geo.size.width, geo.size.height * fraction * (appeared ? 1 : 0)))
                    .animation(reduceMotion ? nil : Motion.fill.delay(Double(index) * 0.04), value: appeared)
                if selected == day.date {
                    Text(Format.compact(day.value))
                        .textStyle(.caption)
                        .foregroundStyle(Palette.onVolt)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(Palette.volt))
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
