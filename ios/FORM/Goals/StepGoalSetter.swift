import SwiftUI
import FormCore

/// Daily steps goal, full screen (the Steps page "Daily goal" chip): 1,000 to 30,000 in steps of
/// 500, a selection tick per step and a stronger one every 5,000. Saved on Done or back.
struct StepGoalSetter: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(StepGoal.storageKey) private var stored: Double = DailyInsights.defaultStepGoal

    @State private var value: Double = StepGoal.current

    var body: some View {
        GoalSetterScreen(title: "Daily steps",
                         image: "Objects/sneaker",
                         value: Format.number(value),
                         unit: "steps",
                         spokenValue: "\(Format.number(value)) steps",
                         note: StepGoal.note(for: value),
                         canDecrease: value > StepGoal.range.lowerBound,
                         canIncrease: value < StepGoal.range.upperBound,
                         idPrefix: "steps.goal",
                         change: change,
                         commit: { stored = value }) {
            EmptyView()
        } extra: {
            EmptyView()
        }
        .accessibilityIdentifier("steps.goal")
    }

    private func change(_ up: Bool) {
        let next = StepGoal.stepped(value, up: up)
        guard next != value else { return }
        if StepGoal.isRound(next) { Haptics.press() } else { Haptics.selection() }
        withAnimation(Motion.resolve(Motion.number, reduceMotion: reduceMotion)) { value = next }
    }
}
