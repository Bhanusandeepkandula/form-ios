import SwiftUI
import WidgetKit
import ActivityKit

// Lock Screen and Dynamic Island for the workout and meal prep Live Activities. Timers use
// system countdowns, so nothing updates the activity every second.

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.training)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(state.isFinished ? "Workout done" : (state.exerciseName ?? context.attributes.workoutName))
                            .font(.headline).lineLimit(1)
                    } icon: {
                        Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(WidgetPalette.volt)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutClockLabel(state: state)
                        .font(.subheadline.monospacedDigit())
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let rest = state.restInterval(at: .now) {
                        RestTimerRow(interval: rest)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(state.setLabel ?? "\(state.completedSets) of \(state.totalSets) sets done")
                                .font(.subheadline).foregroundStyle(.secondary)
                            ProgressView(value: state.setProgress).tint(WidgetPalette.volt)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "figure.strengthtraining.traditional")
                    .foregroundStyle(WidgetPalette.volt)
                    .accessibilityLabel("Workout")
            } compactTrailing: {
                if let rest = state.restInterval(at: .now) {
                    Text(timerInterval: rest, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 48)
                        .foregroundStyle(WidgetPalette.volt)
                } else {
                    Text("\(state.completedSets)/\(state.totalSets)").monospacedDigit()
                        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
                }
            } minimal: {
                if let rest = state.restInterval(at: .now) {
                    Text(timerInterval: rest, countsDown: true)
                        .monospacedDigit()
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.volt)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(WidgetPalette.volt)
                        .accessibilityLabel("Workout")
                }
            }
            .widgetURL(FormLink.training)
            .keylineTint(WidgetPalette.volt)
        }
    }
}

/// Elapsed workout time: a live count-up, or the frozen time while paused.
struct WorkoutClockLabel: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if state.isPaused || state.isFinished {
            Text(Self.format(state.pausedElapsedSeconds ?? 0))
        } else {
            Text(state.elapsedReference, style: .timer)
                .multilineTextAlignment(.trailing)
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let d = Duration.seconds(max(0, seconds))
        return d.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.workoutName).font(.footnote).foregroundStyle(.white.opacity(0.8))
                    Text(state.isFinished ? "Workout done" : (state.exerciseName ?? "Between exercises"))
                        .font(.headline).foregroundStyle(.white).lineLimit(1)
                    if !state.isFinished, let label = state.setLabel {
                        Text(label).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    if let rest = state.restInterval(at: .now) {
                        Text("Rest").font(.caption).foregroundStyle(.white.opacity(0.8))
                        Text(timerInterval: rest, countsDown: true)
                            .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                            .foregroundStyle(WidgetPalette.volt)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90, alignment: .trailing)
                    } else {
                        Text(state.isPaused ? "Paused" : "Time").font(.caption).foregroundStyle(.white.opacity(0.8))
                        WorkoutClockLabel(state: state)
                            .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(maxWidth: 110, alignment: .trailing)
                    }
                }
            }
            if let rest = state.restInterval(at: .now) {
                ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WidgetPalette.volt)
            } else if !state.isFinished {
                ProgressView(value: state.setProgress)
                    .tint(WidgetPalette.volt)
                    .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
            }
            if isStale {
                Text("Open FORM to update").font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(16)
    }
}

struct RestTimerRow: View {
    let interval: ClosedRange<Date>

    var body: some View {
        HStack(spacing: 10) {
            Text("Rest").font(.subheadline).foregroundStyle(.secondary)
            ProgressView(timerInterval: interval, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(WidgetPalette.volt)
            Text(timerInterval: interval, countsDown: true)
                .font(.subheadline.monospacedDigit())
                .frame(maxWidth: 56, alignment: .trailing)
        }
    }
}

struct MealPrepLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MealPrepActivityAttributes.self) { context in
            MealPrepLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.mealPrep)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text("Step \(state.stepNumber) of \(state.stepCount)").font(.subheadline.monospacedDigit())
                    } icon: {
                        Image(systemName: "frying.pan").foregroundStyle(WidgetPalette.volt)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let timer = state.timerInterval(at: .now) {
                        Text(timerInterval: timer, countsDown: true)
                            .font(.subheadline.monospacedDigit())
                            .frame(maxWidth: 64, alignment: .trailing)
                            .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(state.isFinished ? "Prep done" : state.stepTitle)
                        .font(.headline).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "frying.pan")
                    .foregroundStyle(WidgetPalette.volt)
                    .accessibilityLabel("Meal prep")
            } compactTrailing: {
                if let timer = state.timerInterval(at: .now) {
                    Text(timerInterval: timer, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 48)
                        .foregroundStyle(WidgetPalette.volt)
                } else {
                    Text("\(state.stepNumber)/\(state.stepCount)").monospacedDigit()
                        .accessibilityLabel("Step \(state.stepNumber) of \(state.stepCount)")
                }
            } minimal: {
                Image(systemName: "frying.pan").foregroundStyle(WidgetPalette.volt)
                    .accessibilityLabel("Meal prep")
            }
            .widgetURL(FormLink.mealPrep)
            .keylineTint(WidgetPalette.volt)
        }
    }
}

struct MealPrepLockScreenView: View {
    let attributes: MealPrepActivityAttributes
    let state: MealPrepActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.sessionName).font(.footnote).foregroundStyle(.white.opacity(0.8))
                    Text(state.isFinished ? "Prep done" : state.stepTitle)
                        .font(.headline).foregroundStyle(.white).lineLimit(2)
                    if !state.isFinished {
                        Text("Step \(state.stepNumber) of \(state.stepCount)")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer(minLength: 8)
                if let timer = state.timerInterval(at: .now), !state.isFinished {
                    Text(timerInterval: timer, countsDown: true)
                        .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                        .foregroundStyle(WidgetPalette.volt)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90, alignment: .trailing)
                }
            }
            if let timer = state.timerInterval(at: .now), !state.isFinished {
                ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WidgetPalette.volt)
            }
            if isStale {
                Text("Open FORM to update").font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(16)
    }
}
