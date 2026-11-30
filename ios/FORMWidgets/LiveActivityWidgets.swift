import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

// Lock Screen and Dynamic Island for workout, meal prep, walk, bedtime and night tracking. The Lock Screen
// uses the theme canvas with Space Grotesk numerals; the island is always black, so it uses
// white and the theme's on-dark accent. Bedtime uses the theme's night palette. Timers are
// system timers (`Text(timerInterval:)`), so nothing updates an activity every second.

/// Colours for one presentation: the Lock Screen (theme canvas) or the island (black).
struct ActivityStyle {
    let ink: Color
    let ink2: Color
    let accent: Color
    let onAccent: Color
    let track: Color

    static var lockScreen: ActivityStyle {
        let t = WidgetTheme.current
        return ActivityStyle(ink: t.onCanvas, ink2: t.colors.onCanvas2, accent: t.accent, onAccent: t.onAccent,
                             track: t.onCanvas.opacity(0.2))
    }

    static var island: ActivityStyle {
        let t = WidgetTheme.current
        return ActivityStyle(ink: .white, ink2: .white.opacity(0.72), accent: t.accentOnDark, onAccent: t.onAccentOnDark,
                             track: .white.opacity(0.2))
    }

    static var night: ActivityStyle {
        let c = ThemeID.current.colors
        return ActivityStyle(ink: c.onNight, ink2: .white.opacity(0.72), accent: c.nightAccent, onAccent: Color(hex: 0x0B0A1F),
                             track: .white.opacity(0.18))
    }
}

// MARK: - Workout

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale, style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.training)
        } dynamicIsland: { context in
            let state = context.state
            let rest = state.restInterval(at: .now)
            let style = ActivityStyle.island
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: state.isFinished ? "checkmark" : state.symbol, style: style)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutTimerValue(state: state, rest: rest, style: style, size: 28)
                }
                DynamicIslandExpandedRegion(.center) {
                    ActivityTitle(title: state.isFinished ? "Workout done" : (state.exerciseName ?? context.attributes.workoutName),
                                  subtitle: state.isFinished ? nil : state.setText, style: style)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutProgress(state: state, rest: rest, style: style).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: state.symbol).foregroundStyle(style.accent).accessibilityLabel("Workout")
            } compactTrailing: {
                if let rest {
                    Text(timerInterval: rest, countsDown: true)
                        .font(WidgetFont.numeral(15, relativeTo: .body))
                        .frame(maxWidth: 44)
                        .foregroundStyle(style.accent)
                        .accessibilityLabel("Rest")
                } else if state.isPaused {
                    Image(systemName: "pause.fill").foregroundStyle(style.accent).accessibilityLabel("Paused")
                } else {
                    Text(state.shortSetText).font(WidgetFont.numeral(15, relativeTo: .body)).foregroundStyle(style.ink)
                        .accessibilityLabel(state.setText ?? "\(state.completedSets) of \(state.totalSets) sets done")
                }
            } minimal: {
                if let rest {
                    ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(style.accent)
                        .accessibilityLabel("Rest")
                } else {
                    ActivityRing(progress: state.setProgress, style: style)
                        .accessibilityLabel("\(state.completedSets) of \(state.totalSets) sets done")
                }
            }
            .widgetURL(FormLink.training)
            .keylineTint(style.accent)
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
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let d = Duration.seconds(max(0, seconds))
        return d.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Rest countdown in the accent while resting, else the workout clock.
struct WorkoutTimerValue: View {
    let state: WorkoutActivityAttributes.ContentState
    let rest: ClosedRange<Date>?
    let style: ActivityStyle
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let rest {
                Text(timerInterval: rest, countsDown: true).foregroundStyle(style.accent)
            } else {
                WorkoutClockLabel(state: state).foregroundStyle(style.ink)
            }
        }
        .font(WidgetFont.numeral(size, relativeTo: .title))
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: size * 3, alignment: .trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

private struct WorkoutProgress: View {
    let state: WorkoutActivityAttributes.ContentState
    let rest: ClosedRange<Date>?
    let style: ActivityStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let rest {
                ProgressView(timerInterval: rest, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(style.accent)
            } else {
                ActivityProgressBar(progress: state.isFinished ? 1 : state.setProgress, style: style)
            }
            Text("\(state.completedSets) of \(state.totalSets) sets")
                .font(WidgetFont.label(13))
                .foregroundStyle(style.ink2)
                .monospacedDigit()
        }
    }
}

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    let style: ActivityStyle

    var body: some View {
        let rest = state.restInterval(at: .now)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ActivitySymbol(symbol: state.isFinished ? "checkmark" : state.symbol, style: style)
                ActivityTitle(title: state.isFinished ? "Workout done" : (state.exerciseName ?? attributes.workoutName),
                              subtitle: rest != nil ? "Rest" : (state.isPaused ? "Paused" : state.setText), style: style)
                Spacer(minLength: 8)
                WorkoutTimerValue(state: state, rest: rest, style: style)
            }
            WorkoutProgress(state: state, rest: rest, style: style)
            if isStale { StaleNote(style: style) }
        }
        .padding(16)
    }
}

// MARK: - Meal prep

struct MealPrepLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MealPrepActivityAttributes.self) { context in
            MealPrepLockScreenView(state: context.state, isStale: context.isStale, style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.mealPrep)
        } dynamicIsland: { context in
            let state = context.state
            let timer = state.timerInterval(at: .now)
            let style = ActivityStyle.island
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: state.isFinished ? "checkmark" : "frying.pan", style: style)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let timer {
                        Text(timerInterval: timer, countsDown: true)
                            .font(WidgetFont.numeral(28, relativeTo: .title))
                            .foregroundStyle(style.accent)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    ActivityTitle(title: state.isFinished ? "Prep done" : state.stepTitle,
                                  subtitle: state.isFinished ? nil : "Step \(state.stepNumber) of \(state.stepCount)", style: style)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    MealPrepProgress(state: state, timer: timer, style: style).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "frying.pan").foregroundStyle(style.accent).accessibilityLabel("Meal prep")
            } compactTrailing: {
                if let timer {
                    Text(timerInterval: timer, countsDown: true)
                        .font(WidgetFont.numeral(15, relativeTo: .body))
                        .frame(maxWidth: 44)
                        .foregroundStyle(style.accent)
                } else {
                    Text("\(state.stepNumber)/\(state.stepCount)").font(WidgetFont.numeral(15, relativeTo: .body)).foregroundStyle(style.ink)
                        .accessibilityLabel("Step \(state.stepNumber) of \(state.stepCount)")
                }
            } minimal: {
                if let timer {
                    ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.circular)
                        .tint(style.accent)
                        .accessibilityLabel("Prep timer")
                } else {
                    ActivityRing(progress: state.stepProgress, style: style)
                        .accessibilityLabel("Step \(state.stepNumber) of \(state.stepCount)")
                }
            }
            .widgetURL(FormLink.mealPrep)
            .keylineTint(style.accent)
        }
    }
}

private struct MealPrepProgress: View {
    let state: MealPrepActivityAttributes.ContentState
    let timer: ClosedRange<Date>?
    let style: ActivityStyle

    var body: some View {
        if let timer {
            ProgressView(timerInterval: timer, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(style.accent)
        } else {
            ActivityProgressBar(progress: state.stepProgress, style: style)
        }
    }
}

struct MealPrepLockScreenView: View {
    let state: MealPrepActivityAttributes.ContentState
    let isStale: Bool
    let style: ActivityStyle

    var body: some View {
        let timer = state.timerInterval(at: .now)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ActivitySymbol(symbol: state.isFinished ? "checkmark" : "frying.pan", style: style)
                ActivityTitle(title: state.isFinished ? "Prep done" : state.stepTitle,
                              subtitle: state.isFinished ? nil : "Step \(state.stepNumber) of \(state.stepCount)", style: style)
                Spacer(minLength: 8)
                if let timer {
                    Text(timerInterval: timer, countsDown: true)
                        .font(WidgetFont.numeral(40, relativeTo: .title))
                        .foregroundStyle(style.ink)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120, alignment: .trailing)
                        .minimumScaleFactor(0.6)
                }
            }
            MealPrepProgress(state: state, timer: timer, style: style)
            if isStale { StaleNote(style: style) }
        }
        .padding(16)
    }
}

// MARK: - Walk

struct WalkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            WalkLockScreenView(attributes: context.attributes, state: context.state, style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.today)
        } dynamicIsland: { context in
            let state = context.state
            let goal = context.attributes.goalSteps
            let style = ActivityStyle.island
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WalkGoalRing(steps: state.steps, goal: goal, style: style).frame(width: 52, height: 52)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WalkClock(state: state).font(WidgetFont.numeral(28, relativeTo: .title)).foregroundStyle(style.ink)
                        .frame(maxWidth: 100, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    ActivityTitle(title: "\(WidgetFormat.number(Double(state.steps))) steps",
                                  subtitle: WidgetFormat.distance(meters: state.distanceMeters), style: style)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !state.isFinished { WalkButtons(state: state, style: style).padding(.top, 4) }
                }
            } compactLeading: {
                Image(systemName: state.isPaused ? "pause.fill" : "figure.walk")
                    .foregroundStyle(style.accent)
                    .accessibilityLabel(state.isPaused ? "Walk paused" : "Walking")
            } compactTrailing: {
                Text(WidgetFormat.compact(Double(state.steps)))
                    .font(WidgetFont.numeral(15, relativeTo: .body))
                    .foregroundStyle(style.ink)
                    .accessibilityLabel("\(state.steps) steps")
            } minimal: {
                WalkGoalRing(steps: state.steps, goal: goal, style: style, lineWidth: 3)
                    .accessibilityLabel("\(state.steps) of \(goal) steps")
            }
            .widgetURL(FormLink.today)
            .keylineTint(style.accent)
        }
    }
}

/// Elapsed walk time, frozen while paused.
private struct WalkClock: View {
    let state: WalkActivityAttributes.ContentState

    var body: some View {
        Text(timerInterval: state.timerStart...Date.distantFuture, pauseTime: state.pausedAt, countsDown: false, showsHours: true)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

private struct WalkGoalRing: View {
    let steps: Int
    let goal: Int
    let style: ActivityStyle
    var lineWidth: CGFloat = 6

    var body: some View {
        let progress = Double(steps) / Double(max(goal, 1))
        ZStack {
            Circle().stroke(style.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1)))
                .stroke(style.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if lineWidth > 4 {
                Image(systemName: progress >= 1 ? "checkmark" : "figure.walk")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(style.ink)
            }
        }
        .padding(lineWidth / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(steps) of \(goal) steps")
    }
}

private struct WalkButtons: View {
    let state: WalkActivityAttributes.ContentState
    let style: ActivityStyle

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: ToggleWalkPauseIntent()) {
                Label(state.isPaused ? "Resume" : "Pause", systemImage: state.isPaused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(style.track))
                    .foregroundStyle(style.ink)
            }
            .accessibilityIdentifier("activity.walk.pause")
            Button(intent: EndWalkIntent()) {
                Label("End", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(style.accent))
                    .foregroundStyle(style.onAccent)
            }
            .accessibilityIdentifier("activity.walk.end")
        }
        .font(WidgetFont.label(15, weight: .semibold, relativeTo: .subheadline))
        .buttonStyle(.plain)
    }
}

struct WalkLockScreenView: View {
    let attributes: WalkActivityAttributes
    let state: WalkActivityAttributes.ContentState
    let style: ActivityStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                WalkGoalRing(steps: state.steps, goal: attributes.goalSteps, style: style).frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 0) {
                    Text(WidgetFormat.number(Double(state.steps)))
                        .font(WidgetFont.numeral(44))
                        .kerning(-0.44)
                        .foregroundStyle(style.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(state.isFinished ? "Walk done" : "of \(WidgetFormat.number(Double(attributes.goalSteps))) steps")
                        .font(WidgetFont.label(13))
                        .foregroundStyle(style.ink2)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    WalkClock(state: state).font(WidgetFont.numeral(22, relativeTo: .title3)).foregroundStyle(style.ink)
                    Text(WidgetFormat.distance(meters: state.distanceMeters))
                        .font(WidgetFont.label(13))
                        .foregroundStyle(style.ink2)
                }
                .frame(maxWidth: 110, alignment: .trailing)
            }
            if !state.isFinished { WalkButtons(state: state, style: style) }
        }
        .padding(16)
    }
}

// MARK: - Bedtime

struct BedtimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BedtimeActivityAttributes.self) { context in
            BedtimeLockScreenView(state: context.state, style: .night)
                .activityBackgroundTint(WidgetTheme.current.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.sleep)
        } dynamicIsland: { context in
            let state = context.state
            let style = ActivityStyle.night
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: state.isInBed ? "bed.double.fill" : "moon.zzz.fill", style: style)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    BedtimeCountdown(state: state).font(WidgetFont.numeral(28, relativeTo: .title)).foregroundStyle(style.accent)
                        .frame(maxWidth: 100, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    ActivityTitle(title: state.isInBed ? "Sleep well" : "Bedtime \(state.bedtime.formatted(date: .omitted, time: .shortened))",
                                  subtitle: "Wake \(state.wake.formatted(date: .omitted, time: .shortened))", style: style)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !state.isInBed { BedtimeButtons(style: style).padding(.top, 4) }
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(style.accent).accessibilityLabel("Bedtime")
            } compactTrailing: {
                BedtimeCountdown(state: state)
                    .font(WidgetFont.numeral(15, relativeTo: .body))
                    .frame(maxWidth: 52)
                    .foregroundStyle(style.accent)
            } minimal: {
                Image(systemName: "moon.zzz.fill").foregroundStyle(style.accent).accessibilityLabel("Bedtime")
            }
            .widgetURL(FormLink.sleep)
            .keylineTint(style.accent)
        }
    }
}

/// Counts down to bedtime; once it passes, says so instead of showing a negative clock.
private struct BedtimeCountdown: View {
    let state: BedtimeActivityAttributes.ContentState

    var body: some View {
        let now = Date.now
        if state.bedtime > now, !state.isInBed {
            Text(timerInterval: now...state.bedtime, countsDown: true)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        } else {
            Text(state.isInBed ? "Zzz" : "Now").lineLimit(1)
        }
    }
}

private struct BedtimeButtons: View {
    let style: ActivityStyle

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: SnoozeBedtimeIntent()) {
                Label("15 min", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(style.track))
                    .foregroundStyle(style.ink)
            }
            .accessibilityLabel("Snooze bedtime 15 minutes")
            .accessibilityIdentifier("activity.bedtime.snooze")
            Button(intent: InBedIntent()) {
                Label("I'm in bed", systemImage: "bed.double.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(style.accent))
                    .foregroundStyle(style.onAccent)
            }
            .accessibilityIdentifier("activity.bedtime.inBed")
        }
        .font(WidgetFont.label(15, weight: .semibold, relativeTo: .subheadline))
        .buttonStyle(.plain)
    }
}

struct BedtimeLockScreenView: View {
    let state: BedtimeActivityAttributes.ContentState
    let style: ActivityStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ActivitySymbol(symbol: state.isInBed ? "bed.double.fill" : "moon.zzz.fill", style: style)
                VStack(alignment: .leading, spacing: 0) {
                    if state.isInBed {
                        Text("Sleep well").font(WidgetFont.numeral(34, relativeTo: .title)).foregroundStyle(style.ink)
                    } else {
                        BedtimeCountdown(state: state).font(WidgetFont.numeral(44)).kerning(-0.44).foregroundStyle(style.ink)
                    }
                    Text(state.isInBed ? "Lights out, phone down" : "until bedtime\(state.snoozedMinutes > 0 ? ", +\(state.snoozedMinutes) min" : "")")
                        .font(WidgetFont.label(13))
                        .foregroundStyle(style.ink2)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Label(state.wake.formatted(date: .omitted, time: .shortened), systemImage: "alarm.fill")
                        .font(WidgetFont.numeral(17, relativeTo: .headline))
                        .foregroundStyle(style.accent)
                    Text("\(WidgetFormat.duration(minutes: state.sleepOpportunity / 60)) in bed")
                        .font(WidgetFont.label(12))
                        .foregroundStyle(style.ink2)
                }
            }
            if !state.isInBed { BedtimeButtons(style: style) }
        }
        .padding(16)
    }
}

// MARK: - Night

/// A night being tracked: elapsed time since Start night, and the smart alarm window.
struct NightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NightActivityAttributes.self) { context in
            NightLockScreenView(attributes: context.attributes, state: context.state, style: .night)
                .activityBackgroundTint(WidgetTheme.current.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.sleep)
        } dynamicIsland: { context in
            let state = context.state
            let style = ActivityStyle.night
            let symbol = state.isRinging ? "alarm.fill" : "moon.zzz.fill"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivitySymbol(symbol: symbol, style: style)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    NightElapsed(start: context.attributes.startedAt)
                        .font(WidgetFont.numeral(28, relativeTo: .title))
                        .foregroundStyle(style.ink)
                        .frame(maxWidth: 110, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    ActivityTitle(title: state.isRinging ? "Good morning" : "Tracking your night",
                                  subtitle: state.isRinging ? "Open FORM to stop the alarm" : state.wakeRange.map { "Wake \($0)" } ?? "No alarm", style: style)
                }
            } compactLeading: {
                Image(systemName: symbol)
                    .foregroundStyle(style.accent)
                    .accessibilityLabel(state.isRinging ? "Alarm ringing" : "Tracking your night")
            } compactTrailing: {
                NightElapsed(start: context.attributes.startedAt)
                    .font(WidgetFont.numeral(15, relativeTo: .body))
                    .frame(maxWidth: 60)
                    .foregroundStyle(style.ink)
            } minimal: {
                Image(systemName: symbol)
                    .foregroundStyle(style.accent)
                    .accessibilityLabel(state.isRinging ? "Alarm ringing" : "Tracking your night")
            }
            .widgetURL(FormLink.sleep)
            .keylineTint(style.accent)
        }
    }
}

/// Time since the night started, as a system timer. A timer `Text` takes all the width it is
/// offered, so its alignment is passed in rather than inherited.
private struct NightElapsed: View {
    let start: Date
    var alignment: TextAlignment = .trailing

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: true)
            .multilineTextAlignment(alignment)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityLabel("Time tracked")
    }
}

extension NightActivityAttributes.ContentState {
    /// "6:30 – 7:00 AM", short enough to never truncate; nil without a smart alarm.
    var wakeRange: String? {
        guard let start = windowStart, let end = windowEnd else { return nil }
        return (start..<end).formatted(.interval.hour().minute())
    }
}

/// Lock Screen: a title row (moon, "Tracking your night", start time), then the elapsed time as
/// the one big number on the left and the wake window on the right.
struct NightLockScreenView: View {
    let attributes: NightActivityAttributes
    let state: NightActivityAttributes.ContentState
    let style: ActivityStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ActivitySymbol(symbol: state.isRinging ? "alarm.fill" : "moon.zzz.fill", style: style, size: 28)
                Text(state.isRinging ? "Good morning" : "Tracking your night")
                    .font(WidgetFont.label(15, weight: .semibold, relativeTo: .subheadline))
                    .foregroundStyle(style.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("Since \(attributes.startedAt.formatted(date: .omitted, time: .shortened))")
                    .font(WidgetFont.label(13))
                    .foregroundStyle(style.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                if state.isRinging {
                    Text("Open FORM to stop the alarm")
                        .font(WidgetFont.label(17, weight: .semibold, relativeTo: .headline))
                        .foregroundStyle(style.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    NightElapsed(start: attributes.startedAt, alignment: .leading)
                        .font(WidgetFont.numeral(44))
                        .kerning(-0.44)
                        .foregroundStyle(style.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Label(state.wakeRange ?? "Off", systemImage: state.wakeRange == nil ? "alarm" : "alarm.fill")
                        .font(WidgetFont.numeral(17, relativeTo: .headline))
                        .foregroundStyle(state.wakeRange == nil ? style.ink2 : style.accent)
                    Text(state.wakeRange == nil ? "No alarm" : "Wake window")
                        .font(WidgetFont.label(12))
                        .foregroundStyle(style.ink2)
                }
                .lineLimit(1)
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
    }
}

// MARK: - Pieces

/// A symbol in a soft accent circle.
struct ActivitySymbol: View {
    let symbol: String
    let style: ActivityStyle
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(style.onAccent)
            .frame(width: size, height: size)
            .background(Circle().fill(style.accent))
            .accessibilityHidden(true)
    }
}

struct ActivityTitle: View {
    let title: String
    let subtitle: String?
    let style: ActivityStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(WidgetFont.label(17, weight: .semibold, relativeTo: .headline)).foregroundStyle(style.ink)
            if let subtitle {
                Text(subtitle).font(WidgetFont.label(13)).foregroundStyle(style.ink2).monospacedDigit()
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Accent capsule on a faint track.
struct ActivityProgressBar: View {
    let progress: Double
    let style: ActivityStyle

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(style.track)
                Capsule().fill(style.accent)
                    .frame(width: max(8, geo.size.width * CGFloat(min(max(progress, 0), 1))))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Small progress ring for the minimal island.
struct ActivityRing: View {
    let progress: Double
    let style: ActivityStyle

    var body: some View {
        ZStack {
            Circle().stroke(style.track, lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1)))
                .stroke(style.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(2)
    }
}

private struct StaleNote: View {
    let style: ActivityStyle

    var body: some View {
        Label("Open FORM to refresh", systemImage: "arrow.clockwise")
            .font(WidgetFont.label(12))
            .foregroundStyle(style.ink2)
    }
}
