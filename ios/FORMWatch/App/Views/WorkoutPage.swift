import SwiftUI
import FormCore

/// Page 4: today's session, or a rest day.
struct WorkoutPage: View {
    let snapshot: WatchSnapshot

    var body: some View {
        Group {
            if let workout = snapshot.workout {
                VStack(spacing: 6) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.title)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(WatchPalette.volt)
                        .accessibilityHidden(true)
                    Text(workout.name)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    if let minutes = workout.durationMinutes {
                        Label {
                            Text("\(minutes) min")
                        } icon: {
                            Image(systemName: "timer")
                        }
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(WatchPalette.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Today's workout")
                .accessibilityValue(workoutValue(workout))
            } else {
                WatchEmptyState(symbol: "bed.double.fill", title: "Rest day")
            }
        }
        .accessibilityIdentifier("watch.workout")
    }

    private func workoutValue(_ workout: SnapshotWorkout) -> String {
        guard let minutes = workout.durationMinutes else { return workout.name }
        return String(localized: "\(workout.name), \(minutes) minutes")
    }
}
