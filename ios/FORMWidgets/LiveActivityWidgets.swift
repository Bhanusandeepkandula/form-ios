import SwiftUI
import WidgetKit
import ActivityKit

// Lock Screen and Dynamic Island for the workout and meal prep Live Activities. Cobalt canvas,
// volt for progress and timers, SF Symbols over words. Timers are system countdowns
// (`Text(timerInterval:countsDown:)`), so nothing updates the activity every second.

// MARK: - Workout

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetPalette.volt)
                .widgetURL(FormLink.training)
        } dynamicIsland: { context in
            let state = context.state
            let rest = state.restInterval(at: .now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: state.isFinished ? "checkmark.circle.fill" : state.symbol, size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.isFinished ? "Workout done" : (state.exerciseName ?? context.attributes.workoutName))
                            .font(.headline).lineLimit(1)
                        if !state.isFinished, let set = state.setText {
                            Label(set, systemImage: "repeat")
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutTimerValue(state: state, rest: rest, font: .system(.title3, design: .rounded, weight: .semibold))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let rest {
                            ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                                .tint(WidgetPalette.volt)
                        } else {
                            ActivityProgressBar(progress: state.setProgress)
                        }
                        SetsDoneLabel(state: state).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(WidgetPalette.volt)
                    .accessibilityLabel("Workout")
            } compactTrailing: {
                if let rest {
                    Text(timerInterval: rest, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                        .foregroundStyle(WidgetPalette.volt)
                        .accessibilityLabel("Rest")
                } else if state.isPaused {
                    Image(systemName: "pause.fill").foregroundStyle(WidgetPalette.volt)
                        .accessibilityLabel("Paused")
                } else {
                    Text(state.shortSetText).monospacedDigit()
                        .accessibilityLabel(state.setText ?? "\(state.completedSets) of \(state.totalSets) sets done")
                }
            } minimal: {
                if let rest {
                    ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(WidgetPalette.volt)
                        .accessibilityLabel("Rest")
                } else {
                    ActivityProgressRing(progress: state.setProgress)
                        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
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

/// Rest countdown in volt while resting, else the workout clock.
struct WorkoutTimerValue: View {
    let state: WorkoutActivityAttributes.ContentState
    let rest: ClosedRange<Date>?
    var font: Font = .system(.title2, design: .rounded, weight: .semibold)

    var body: some View {
        Group {
            if let rest {
                Text(timerInterval: rest, countsDown: true)
                    .foregroundStyle(WidgetPalette.volt)
            } else {
                WorkoutClockLabel(state: state).foregroundStyle(.white)
            }
        }
        .font(font.monospacedDigit())
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 96, alignment: .trailing)
        .lineLimit(1)
    }
}

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let rest = state.restInterval(at: .now)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ActivitySymbol(symbol: state.isFinished ? "checkmark.circle.fill" : state.symbol, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.isFinished ? "Workout done" : (state.exerciseName ?? attributes.workoutName))
                        .font(.headline).foregroundStyle(.white).lineLimit(1)
                    if !state.isFinished, let set = state.setText {
                        Label(set, systemImage: "repeat")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Image(systemName: rest != nil ? "timer" : (state.isPaused ? "pause.fill" : "stopwatch"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .accessibilityLabel(rest != nil ? "Rest" : (state.isPaused ? "Paused" : "Elapsed"))
                    WorkoutTimerValue(state: state, rest: rest)
                }
            }
            if let rest {
                ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WidgetPalette.volt)
            } else {
                ActivityProgressBar(progress: state.isFinished ? 1 : state.setProgress)
            }
            HStack {
                SetsDoneLabel(state: state)
                Spacer(minLength: 0)
                if isStale {
                    Label("Open FORM", systemImage: "arrow.clockwise")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.8))
        }
        .padding(16)
    }
}

private struct SetsDoneLabel: View {
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        Label {
            Text("\(state.completedSets)/\(state.totalSets) sets").monospacedDigit()
        } icon: {
            Image(systemName: "checkmark.circle.fill")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
    }
}

// MARK: - Meal prep

struct MealPrepLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MealPrepActivityAttributes.self) { context in
            MealPrepLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetPalette.volt)
                .widgetURL(FormLink.mealPrep)
        } dynamicIsland: { context in
            let state = context.state
            let timer = state.timerInterval(at: .now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: state.isFinished ? "checkmark.circle.fill" : "frying.pan", size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.isFinished ? "Prep done" : state.stepTitle).font(.headline).lineLimit(1)
                        if !state.isFinished {
                            Label("Step \(state.stepNumber) of \(state.stepCount)", systemImage: "list.number")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let timer {
                        Text(timerInterval: timer, countsDown: true)
                            .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                            .foregroundStyle(WidgetPalette.volt)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                            .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Group {
                        if let timer {
                            ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                                .tint(WidgetPalette.volt)
                        } else {
                            ActivityProgressBar(progress: state.stepProgress)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "frying.pan")
                    .foregroundStyle(WidgetPalette.volt)
                    .accessibilityLabel("Meal prep")
            } compactTrailing: {
                if let timer {
                    Text(timerInterval: timer, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                        .foregroundStyle(WidgetPalette.volt)
                } else {
                    Text("\(state.stepNumber)/\(state.stepCount)").monospacedDigit()
                        .accessibilityLabel("Step \(state.stepNumber) of \(state.stepCount)")
                }
            } minimal: {
                if let timer {
                    ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(WidgetPalette.volt)
                        .accessibilityLabel("Prep timer")
                } else {
                    ActivityProgressRing(progress: state.stepProgress)
                        .accessibilityLabel("Step \(state.stepNumber) of \(state.stepCount)")
                }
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
        let timer = state.timerInterval(at: .now)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ActivitySymbol(symbol: state.isFinished ? "checkmark.circle.fill" : "frying.pan", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.isFinished ? "Prep done" : state.stepTitle)
                        .font(.headline).foregroundStyle(.white).lineLimit(2)
                    if !state.isFinished {
                        Label("Step \(state.stepNumber) of \(state.stepCount)", systemImage: "list.number")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                    }
                }
                Spacer(minLength: 8)
                if let timer {
                    VStack(alignment: .trailing, spacing: 0) {
                        Image(systemName: "timer")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .accessibilityLabel("Timer")
                        Text(timerInterval: timer, countsDown: true)
                            .font(.system(.title2, design: .rounded, weight: .semibold).monospacedDigit())
                            .foregroundStyle(WidgetPalette.volt)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 96, alignment: .trailing)
                    }
                }
            }
            if let timer {
                ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(WidgetPalette.volt)
            } else {
                ActivityProgressBar(progress: state.stepProgress)
            }
            if isStale {
                Label("Open FORM", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(16)
    }
}

// MARK: - Pieces

/// A symbol in a volt-tinted circle.
struct ActivitySymbol: View {
    let symbol: String
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(WidgetPalette.volt)
            .frame(width: size, height: size)
            .background(Circle().fill(WidgetPalette.volt.opacity(0.18)))
            .accessibilityHidden(true)
    }
}

/// Volt capsule on the canvas track.
struct ActivityProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetPalette.canvasTrack)
                Capsule().fill(WidgetPalette.volt)
                    .frame(width: max(6, geo.size.width * CGFloat(min(max(progress, 0), 1))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Small progress ring for the minimal Dynamic Island.
struct ActivityProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(WidgetPalette.volt.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1)))
                .stroke(WidgetPalette.volt, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(2)
    }
}
