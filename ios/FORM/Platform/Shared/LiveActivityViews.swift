import SwiftUI
import AppIntents

// The views inside FORM's Live Activities: every Dynamic Island region and each Lock Screen
// view. FORMWidgets puts them in `ActivityConfiguration`s. They live in Platform/Shared, which
// both targets compile, so a debug gallery in the app can draw the same views.
//
// The island follows islandcn's measured rules (github.com/opencoredev/islandcn): white text,
// secondary grey at 0.62, one hue per activity, a 22 pt mark in compact, label-led expanded views
// (an 18 pt glyph and a short label beside the sensor, the story underneath) and the system face
// at 15 / 17 / 34 pt. The Lock Screen keeps FORM's look: the theme canvas (or the night palette
// for sleep), Space Grotesk numerals and the theme's measured accent, laid out the same way.
// Timers are system timers, so nothing updates an activity every second.

// MARK: - Island tokens

/// Ink on the always-black island (islandcn `islandInk`).
enum IslandInk {
    static var primary: Color { .white }
    /// Subtitles, labels and units.
    static var secondary: Color { Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255, opacity: 0.62) }
    static var tertiary: Color { Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255, opacity: 0.36) }
    /// Unfilled part of rings and bars.
    static var track: Color { .white.opacity(0.16) }
    /// Neutral buttons.
    static var fill: Color { .white.opacity(0.14) }
}

/// One hue per activity on the island, each carrying a meaning.
enum IslandHue {
    /// Movement and arrival.
    static var walk: Color { Color(hex: 0x32D74B) }
    /// Timers: the workout clock and its rests.
    static var workout: Color { Color(hex: 0xFF9F0A) }
    /// The kitchen: warm, and apart from the workout's orange when both run.
    static var mealPrep: Color { Color(hex: 0xFFD60A) }
    /// Finished.
    static var done: Color { Color(hex: 0x32D74B) }
    /// The morning alarm.
    static var alarm: Color { Color(hex: 0xFF9F0A) }
    /// The theme's night accent, so bedtime and the night match the Sleep page.
    static var night: Color { ThemeID.current.colors.nightAccent }
}

/// The system face at islandcn's sizes. The island's height is fixed, so these don't scale.
enum IslandFont {
    /// Compact values: 15 pt semibold, tabular.
    static var compact: Font { .system(size: 15, weight: .semibold).monospacedDigit() }
    static var title: Font { .system(size: 17, weight: .semibold) }
    static var subtitle: Font { .system(size: 15) }
    /// The label beside the sensor.
    static var label: Font { .system(size: 15, weight: .medium) }
    static var caption: Font { .system(size: 13, weight: .medium).monospacedDigit() }
    /// The one big value: 34 pt bold, tabular.
    static var value: Font { .system(size: 34, weight: .bold).monospacedDigit() }
}

// MARK: - Lock Screen tokens

/// Colours for a Lock Screen activity: the theme canvas, or the night palette for sleep.
struct ActivityStyle {
    let ink: Color
    let ink2: Color
    let accent: Color
    let onAccent: Color
    let track: Color

    /// The theme canvas with the accent chosen in You > Appearance (measured on the canvas).
    static var lockScreen: ActivityStyle {
        let c = ThemeID.current.colors
        let a = AccentChoice.current.colors
        return ActivityStyle(ink: c.onCanvas, ink2: c.onCanvas2, accent: a?.accent ?? c.accent,
                             onAccent: a?.onAccent ?? c.onAccent, track: c.onCanvas.opacity(0.2))
    }

    static var night: ActivityStyle {
        let c = ThemeID.current.colors
        return ActivityStyle(ink: c.onNight, ink2: c.onNight2, accent: c.nightAccent, onAccent: Color(hex: 0x0B0A1F),
                             track: c.nightTrack)
    }
}

/// Space Grotesk on the Lock Screen, scaled with Dynamic Type.
enum ActivityFont {
    static func numeral(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        FormFont.font(.bold, size: size, relativeTo: style).monospacedDigit()
    }

    static func label(_ size: CGFloat = 13, weight: Font.Weight = .medium, relativeTo style: Font.TextStyle = .footnote) -> Font {
        FormFont.font(weight, size: size, relativeTo: style)
    }
}

enum ActivityFormat {
    static func steps(_ steps: Int) -> String { max(0, steps).formatted(.number.grouping(.automatic)) }

    /// At most six characters for the compact island: "4,210", "12.3k".
    static func compactSteps(_ steps: Int) -> String {
        steps >= 10_000 ? (Double(steps) / 1000).formatted(.number.precision(.fractionLength(1))) + "k" : Self.steps(steps)
    }

    /// Locale units: km or mi.
    static func distance(meters: Double) -> String {
        Measurement(value: max(0, meters), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// "7h 45m".
    static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// "6:30", the locale's short time without its day period, for the compact island.
    static func shortTime(_ date: Date) -> String {
        let text = date.formatted(.dateTime.hour().minute().attributedStyle)
        return text.runs
            .filter { $0.attributes[AttributeScopes.FoundationAttributes.DateFieldAttribute.self] != .amPM }
            .map { String(text[$0.range].characters) }
            .joined()
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Island pieces

/// The activity's mark: an SF Symbol drawn inside a `size` box (22 pt in compact, concentric with
/// the pill's end), in the activity's hue.
struct IslandGlyph: View {
    let symbol: String
    let hue: Color
    var size: CGFloat = 22
    /// Read by VoiceOver; nil hides the glyph.
    var label: String? = nil

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.78, weight: .semibold))
            .foregroundStyle(hue)
            .frame(width: size, height: size)
            .accessibilityHidden(label == nil)
            .accessibilityLabel(label ?? "")
    }
}

/// The row beside the sensor in a label-led view: an 18 pt glyph in the hue and a short grey
/// label (eight or nine characters), 26 pt tall (islandcn `SensorRow`).
struct IslandSensorRow: View {
    let symbol: String
    let label: String
    let hue: Color

    var body: some View {
        HStack(spacing: 7) {
            IslandGlyph(symbol: symbol, hue: hue, size: 18)
            Text(label)
                .font(IslandFont.label)
                .foregroundStyle(IslandInk.secondary)
                .lineLimit(1)
        }
        .frame(height: 26, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The trailing side of the sensor row: a caption or a small time, ending at the inset.
struct IslandSensorTrailing<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .lineLimit(1)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26, alignment: .trailing)
    }
}

/// A bar for a value the activity sends (steps against the goal), 5 pt by default.
struct IslandBar: View {
    let progress: Double
    let hue: Color
    var track: Color = IslandInk.track
    var height: CGFloat = 5

    var body: some View {
        ZStack {
            Capsule().fill(track)
            Fill(progress: progress).fill(hue)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// The filled part as a shape, so no GeometryReader: one in the island's bottom region
    /// stopped the widget extension when the system measured it.
    private struct Fill: Shape {
        let progress: Double

        func path(in rect: CGRect) -> Path {
            let p = min(max(progress, 0), 1)
            guard p > 0, rect.width.isFinite, rect.height.isFinite else { return Path() }
            let width = min(rect.width, max(rect.height, rect.width * p))
            return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height),
                        cornerRadius: rect.height / 2)
        }
    }
}

extension View {
    /// Pulls a row at the foot of the expanded island in from both ends, so the bottom corners'
    /// content clip leaves its round ends whole (islandcn `BottomBar`).
    func islandFoot() -> some View { padding(.horizontal, 10) }
}

/// A bar that moves by itself between two dates (a rest, a cooking step, the night).
struct IslandTimerBar: View {
    let interval: ClosedRange<Date>
    var countsDown = true
    let hue: Color

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: countsDown) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(hue)
            .accessibilityHidden(true)
    }
}

/// One mark per step (islandcn `StepProgress`): done steps in the hue, the current one a lighter
/// wash of it, the rest on the track. `.bar` for named stages, `.dots` for counted rounds.
struct IslandSteps: View {
    enum Look { case bar, dots }

    let total: Int
    /// Index of the step under way, from 0; `total` marks every step done.
    let current: Int
    let hue: Color
    var track: Color = IslandInk.track
    var look: Look = .bar
    var height: CGFloat = 5

    private func fill(_ index: Int) -> Color {
        index < current ? hue : index == current ? hue.opacity(0.5) : track
    }

    var body: some View {
        Group {
            switch look {
            case .bar:
                HStack(spacing: 4) {
                    ForEach(0..<max(total, 1), id: \.self) { i in Capsule().fill(fill(i)).frame(height: height) }
                }
            case .dots:
                HStack(spacing: 5) {
                    ForEach(0..<max(total, 1), id: \.self) { i in
                        Capsule().fill(fill(i)).frame(width: i == current ? 16 : 7, height: 7)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A small ring for the minimal island, about 20 pt of room.
struct IslandRing: View {
    let progress: Double
    let hue: Color
    var track: Color = IslandInk.track
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            if progress > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1)))
                    .stroke(hue, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(lineWidth / 2)
        .frame(width: 22, height: 22)
    }
}

/// A ring that moves by itself between two dates, for the minimal island.
struct IslandTimerRing: View {
    let interval: ClosedRange<Date>
    var countsDown = true
    let hue: Color

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: countsDown) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.circular)
            .tint(hue)
            .frame(width: 22, height: 22)
    }
}

// MARK: - Lock Screen pieces

/// The top row of a Lock Screen activity: the mark in the accent (no tile), a label, and a caption
/// or small time on the right.
struct ActivityLockHeader<Trailing: View>: View {
    let symbol: String
    let label: String
    let style: ActivityStyle
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(style.accent)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(label)
                .font(ActivityFont.label(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(style.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            // No fixedSize: a timer `Text` has no fixed ideal width, and the Lock Screen view then
            // drew blank. Plain captions keep their width through the layout priority.
            trailing
                .font(ActivityFont.label(13))
                .foregroundStyle(style.ink2)
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
        }
    }
}

/// Accent capsule on the theme's track, 8 pt.
struct ActivityLockBar: View {
    let progress: Double
    let style: ActivityStyle

    var body: some View {
        IslandBar(progress: progress, hue: style.accent, track: style.track, height: 8)
    }
}

struct ActivityStaleNote: View {
    let style: ActivityStyle

    var body: some View {
        Label("Open FORM to refresh", systemImage: "arrow.clockwise")
            .font(ActivityFont.label(12))
            .foregroundStyle(style.ink2)
    }
}

// MARK: - Workout

/// Orange, the timer hue: the workout clock and its rests. Readings: the exercise, the set and
/// the session's sets, with the rest countdown as the one big value while resting.
enum WorkoutActivityUI {
    typealias State = WorkoutActivityAttributes.ContentState

    static var hue: Color { IslandHue.workout }

    enum Phase: Equatable {
        case working, resting(ClosedRange<Date>), paused, finished
    }

    static func phase(_ state: State, at date: Date = .now) -> Phase {
        if state.isFinished { return .finished }
        if let rest = state.restInterval(at: date) { return .resting(rest) }
        return state.isPaused ? .paused : .working
    }

    static func symbol(_ state: State, _ phase: Phase) -> String {
        switch phase {
        case .working: state.symbol
        case .resting: "timer"
        case .paused: "pause.fill"
        case .finished: "checkmark.circle.fill"
        }
    }

    static func markHue(_ phase: Phase) -> Color { phase == .finished ? IslandHue.done : hue }

    static func label(_ phase: Phase) -> String {
        switch phase {
        case .working: "Workout"
        case .resting: "Rest"
        case .paused: "Paused"
        case .finished: "Done"
        }
    }

    static func setsDone(_ state: State) -> String { "\(state.completedSets) of \(state.totalSets) sets" }

    /// Elapsed workout time: a live count-up, or the frozen time while paused or done.
    struct Clock: View {
        let state: State

        var body: some View {
            if state.isPaused || state.isFinished {
                Text(Self.format(state.pausedElapsedSeconds ?? 0))
            } else {
                Text(state.elapsedReference, style: .timer)
            }
        }

        static func format(_ seconds: TimeInterval) -> String {
            Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
        }
    }

    struct CompactLeading: View {
        let state: State

        var body: some View {
            let p = phase(state)
            IslandGlyph(symbol: symbol(state, p), hue: markHue(p), label: label(p))
        }
    }

    /// The rest countdown, the set ("2/3"), the frozen clock, or "Done".
    struct CompactTrailing: View {
        let state: State

        var body: some View {
            Group {
                switch phase(state) {
                case .resting(let rest):
                    Text(timerInterval: rest, countsDown: true)
                        .foregroundStyle(hue)
                        .frame(maxWidth: 48)
                case .paused:
                    Clock(state: state)
                        .foregroundStyle(IslandInk.secondary)
                        .frame(maxWidth: 56)
                case .working:
                    Text(state.shortSetText)
                        .foregroundStyle(hue)
                        .contentTransition(.numericText())
                        .accessibilityLabel(state.setText ?? setsDone(state))
                case .finished:
                    Text("Done").foregroundStyle(IslandHue.done)
                }
            }
            .font(IslandFont.compact)
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
        }
    }

    struct Minimal: View {
        let state: State

        var body: some View {
            switch phase(state) {
            case .resting(let rest):
                IslandTimerRing(interval: rest, hue: hue).accessibilityLabel("Rest")
            case .paused:
                IslandGlyph(symbol: "pause.fill", hue: hue, size: 18, label: "Workout paused")
            case .finished:
                IslandGlyph(symbol: "checkmark", hue: IslandHue.done, size: 18, label: "Workout done")
            case .working:
                IslandRing(progress: state.setProgress, hue: hue).accessibilityLabel("\(setsDone(state)) done")
            }
        }
    }

    struct ExpandedLeading: View {
        let state: State

        var body: some View {
            let p = phase(state)
            IslandSensorRow(symbol: symbol(state, p), label: label(p), hue: markHue(p))
        }
    }

    /// The workout clock beside the sensor, in the hue while it runs.
    struct ExpandedTrailing: View {
        let state: State

        var body: some View {
            IslandSensorTrailing {
                Clock(state: state)
                    .font(IslandFont.compact)
                    .foregroundStyle(phase(state) == .working ? hue : IslandInk.secondary)
            }
        }
    }

    struct ExpandedBottom: View {
        let attributes: WorkoutActivityAttributes
        let state: State

        var body: some View {
            let p = phase(state)
            VStack(alignment: .leading, spacing: 6) {
                switch p {
                case .resting(let rest):
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(timerInterval: rest, countsDown: true)
                            .font(IslandFont.value)
                            .foregroundStyle(hue)
                            .frame(maxWidth: 150, alignment: .leading)
                        Spacer(minLength: 0)
                        if let set = state.setText {
                            Text("Next: \(set)").font(IslandFont.subtitle).foregroundStyle(IslandInk.secondary)
                        }
                    }
                    Text(state.exerciseName ?? attributes.workoutName)
                        .font(IslandFont.title)
                        .foregroundStyle(IslandInk.primary)
                    IslandTimerBar(interval: rest, hue: hue).islandFoot()
                case .finished:
                    titleRow("Workout done", trailing: setsDone(state))
                    Text(attributes.workoutName).font(IslandFont.subtitle).foregroundStyle(IslandInk.secondary)
                    IslandBar(progress: 1, hue: IslandHue.done).islandFoot().padding(.top, 2)
                case .working, .paused:
                    titleRow(state.exerciseName ?? attributes.workoutName, trailing: state.setText)
                    Text("\(attributes.workoutName), \(setsDone(state)) done")
                        .font(IslandFont.subtitle)
                        .foregroundStyle(IslandInk.secondary)
                        .contentTransition(.numericText())
                    Group {
                        if let n = state.setNumber, let count = state.setCount, count <= 10 {
                            IslandSteps(total: count, current: n - 1, hue: hue, look: .dots)
                        } else {
                            IslandBar(progress: state.setProgress, hue: hue)
                        }
                    }
                    .islandFoot()
                    .padding(.top, 4)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func titleRow(_ title: String, trailing: String?) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(IslandFont.title).foregroundStyle(IslandInk.primary)
                Spacer(minLength: 0)
                if let trailing {
                    Text(trailing)
                        .font(IslandFont.subtitle)
                        .foregroundStyle(IslandInk.secondary)
                        .fixedSize()
                        .contentTransition(.numericText())
                }
            }
        }
    }

    /// The exercise and set on the left, the one big value (the rest or the clock) on the right.
    struct LockScreen: View {
        let attributes: WorkoutActivityAttributes
        let state: State
        let isStale: Bool
        let style: ActivityStyle

        var body: some View {
            let p = phase(state)
            VStack(alignment: .leading, spacing: 10) {
                ActivityLockHeader(symbol: symbol(state, p), label: attributes.workoutName, style: style) {
                    Text(setsDone(state)).monospacedDigit()
                }
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(p))
                            .font(ActivityFont.label(20, weight: .semibold, relativeTo: .title3))
                            .foregroundStyle(style.ink)
                        Text(detail(p))
                            .font(ActivityFont.label(15, relativeTo: .subheadline))
                            .foregroundStyle(style.ink2)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    Group {
                        if case .resting(let rest) = p {
                            Text(timerInterval: rest, countsDown: true).foregroundStyle(style.ink)
                        } else {
                            Clock(state: state).foregroundStyle(p == .paused ? style.ink2 : style.ink)
                        }
                    }
                    .font(ActivityFont.numeral(40, relativeTo: .title))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 150, alignment: .trailing)
                }
                if case .resting(let rest) = p {
                    IslandTimerBar(interval: rest, hue: style.accent)
                } else {
                    ActivityLockBar(progress: p == .finished ? 1 : state.setProgress, style: style)
                }
                if isStale { ActivityStaleNote(style: style) }
            }
            .padding(16)
        }

        private func title(_ p: Phase) -> String {
            p == .finished ? "Workout done" : (state.exerciseName ?? attributes.workoutName)
        }

        private func detail(_ p: Phase) -> String {
            switch p {
            case .resting: state.setText.map { "Rest, then \($0.lowercased())" } ?? "Rest"
            case .paused: state.setText.map { "Paused, \($0.lowercased())" } ?? "Paused"
            case .working: state.setText ?? setsDone(state)
            case .finished: "Nice work"
            }
        }
    }
}

// MARK: - Meal prep

/// Yellow: the kitchen. Stages: the step as the title, its timer in the hue beside it, one
/// segment per step at the foot.
enum MealPrepActivityUI {
    typealias State = MealPrepActivityAttributes.ContentState

    static var hue: Color { IslandHue.mealPrep }

    static func symbol(_ state: State) -> String { state.isFinished ? "checkmark.circle.fill" : "frying.pan" }
    static func markHue(_ state: State) -> Color { state.isFinished ? IslandHue.done : hue }
    static func stepText(_ state: State) -> String { "Step \(state.stepNumber) of \(state.stepCount)" }
    /// The step under way, from 0, for `IslandSteps`.
    static func current(_ state: State) -> Int { state.isFinished ? state.stepCount : state.stepNumber - 1 }

    struct CompactLeading: View {
        let state: State

        var body: some View {
            IslandGlyph(symbol: symbol(state), hue: markHue(state), label: state.isFinished ? "Prep done" : "Meal prep")
        }
    }

    struct CompactTrailing: View {
        let state: State

        var body: some View {
            Group {
                if state.isFinished {
                    Text("Done").foregroundStyle(IslandHue.done)
                } else if let timer = state.timerInterval(at: .now) {
                    Text(timerInterval: timer, countsDown: true).foregroundStyle(hue).frame(maxWidth: 48)
                } else {
                    Text("\(state.stepNumber)/\(state.stepCount)")
                        .foregroundStyle(hue)
                        .contentTransition(.numericText())
                        .accessibilityLabel(stepText(state))
                }
            }
            .font(IslandFont.compact)
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
        }
    }

    struct Minimal: View {
        let state: State

        var body: some View {
            if state.isFinished {
                IslandGlyph(symbol: "checkmark", hue: IslandHue.done, size: 18, label: "Prep done")
            } else if let timer = state.timerInterval(at: .now) {
                IslandTimerRing(interval: timer, hue: hue).accessibilityLabel("Prep timer")
            } else {
                IslandRing(progress: state.stepProgress, hue: hue).accessibilityLabel(stepText(state))
            }
        }
    }

    struct ExpandedLeading: View {
        let state: State

        var body: some View {
            IslandSensorRow(symbol: symbol(state), label: state.isFinished ? "Prep done" : "Meal prep", hue: markHue(state))
        }
    }

    struct ExpandedTrailing: View {
        let state: State

        var body: some View {
            IslandSensorTrailing {
                Text(state.isFinished ? "All steps" : stepText(state))
                    .font(IslandFont.caption)
                    .foregroundStyle(IslandInk.secondary)
            }
        }
    }

    struct ExpandedBottom: View {
        let attributes: MealPrepActivityAttributes
        let state: State

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(state.isFinished ? "Prep done" : state.stepTitle)
                        .font(IslandFont.title)
                        .foregroundStyle(IslandInk.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !state.isFinished, let timer = state.timerInterval(at: .now) {
                        Text(timerInterval: timer, countsDown: true)
                            .font(IslandFont.title.monospacedDigit())
                            .foregroundStyle(hue)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 64, alignment: .trailing)
                    }
                }
                Text(attributes.sessionName)
                    .font(IslandFont.subtitle)
                    .foregroundStyle(IslandInk.secondary)
                    .lineLimit(1)
                IslandSteps(total: state.stepCount, current: current(state), hue: markHue(state))
                    .islandFoot()
                    .padding(.top, 6)
            }
        }
    }

    struct LockScreen: View {
        let attributes: MealPrepActivityAttributes
        let state: State
        let isStale: Bool
        let style: ActivityStyle

        var body: some View {
            let timer = state.isFinished ? nil : state.timerInterval(at: .now)
            VStack(alignment: .leading, spacing: 10) {
                ActivityLockHeader(symbol: symbol(state), label: attributes.sessionName, style: style) {
                    Text(state.isFinished ? "All steps done" : stepText(state)).monospacedDigit()
                }
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Text(state.isFinished ? "Prep done" : state.stepTitle)
                        .font(ActivityFont.label(20, weight: .semibold, relativeTo: .title3))
                        .foregroundStyle(style.ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let timer {
                        Text(timerInterval: timer, countsDown: true)
                            .font(ActivityFont.numeral(40, relativeTo: .title))
                            .foregroundStyle(style.ink)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: 130, alignment: .trailing)
                    }
                }
                IslandSteps(total: state.stepCount, current: current(state), hue: style.accent, track: style.track, height: 8)
                if isStale { ActivityStaleNote(style: style) }
            }
            .padding(16)
        }
    }
}

// MARK: - Walk

/// Green: movement. Label-led progress: steps as the big value against the goal, the walk clock
/// beside the sensor, and round pause and end buttons.
enum WalkActivityUI {
    typealias State = WalkActivityAttributes.ContentState

    static var hue: Color { IslandHue.walk }

    static func symbol(_ state: State) -> String {
        state.isFinished ? "checkmark.circle.fill" : state.isPaused ? "pause.fill" : "figure.walk"
    }

    static func label(_ state: State) -> String { state.isFinished ? "Walk done" : state.isPaused ? "Paused" : "Walk" }
    static func progress(_ state: State, goal: Int) -> Double { Double(state.steps) / Double(max(goal, 1)) }
    static func detail(_ state: State, goal: Int) -> String {
        "\(ActivityFormat.distance(meters: state.distanceMeters)), goal \(ActivityFormat.steps(goal))"
    }

    /// Elapsed walk time, frozen while paused.
    struct Clock: View {
        let state: State

        var body: some View {
            Text(timerInterval: state.timerStart...Date.distantFuture, pauseTime: state.pausedAt, countsDown: false, showsHours: true)
                .monospacedDigit()
        }
    }

    struct CompactLeading: View {
        let state: State

        var body: some View {
            IslandGlyph(symbol: symbol(state), hue: hue, label: label(state))
        }
    }

    struct CompactTrailing: View {
        let state: State

        var body: some View {
            Text(ActivityFormat.compactSteps(state.steps))
                .font(IslandFont.compact)
                .foregroundStyle(state.isPaused && !state.isFinished ? IslandInk.secondary : hue)
                .contentTransition(.numericText())
                .lineLimit(1)
                .accessibilityLabel("\(ActivityFormat.steps(state.steps)) steps")
        }
    }

    struct Minimal: View {
        let goal: Int
        let state: State

        var body: some View {
            IslandRing(progress: progress(state, goal: goal), hue: hue)
                .accessibilityLabel("\(ActivityFormat.steps(state.steps)) of \(ActivityFormat.steps(goal)) steps")
        }
    }

    struct ExpandedLeading: View {
        let state: State

        var body: some View {
            IslandSensorRow(symbol: symbol(state), label: label(state), hue: hue)
        }
    }

    struct ExpandedTrailing: View {
        let state: State

        var body: some View {
            IslandSensorTrailing {
                Clock(state: state)
                    .font(IslandFont.compact)
                    .foregroundStyle(state.isPaused ? IslandInk.secondary : hue)
                    .accessibilityLabel("Walk time")
            }
        }
    }

    struct ExpandedBottom: View {
        let goal: Int
        let state: State

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(ActivityFormat.steps(state.steps))
                                .font(IslandFont.value)
                                .foregroundStyle(IslandInk.primary)
                                .contentTransition(.numericText())
                            Text("steps").font(IslandFont.subtitle).foregroundStyle(IslandInk.secondary)
                        }
                        Text(detail(state, goal: goal))
                            .font(IslandFont.subtitle)
                            .foregroundStyle(IslandInk.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if !state.isFinished { WalkActivityUI.Buttons(state: state, primary: hue, onPrimary: hue, neutral: IslandInk.fill, ink: .white) }
                }
                IslandBar(progress: progress(state, goal: goal), hue: hue).islandFoot()
            }
        }
    }

    /// Round pause or resume (tinted, the action you expect) and end (neutral), 44 pt.
    struct Buttons: View {
        let state: State
        /// Background of pause: the hue at 20% on the island, the accent on the Lock Screen.
        let primary: Color
        let onPrimary: Color
        let neutral: Color
        let ink: Color
        var tinted = true

        var body: some View {
            HStack(spacing: 10) {
                Button(intent: ToggleWalkPauseIntent()) {
                    Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(onPrimary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(tinted ? primary.opacity(0.2) : primary))
                }
                .accessibilityLabel(state.isPaused ? "Resume walk" : "Pause walk")
                .accessibilityIdentifier("activity.walk.pause")
                Button(intent: EndWalkIntent()) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(neutral))
                }
                .accessibilityLabel("End walk")
                .accessibilityIdentifier("activity.walk.end")
            }
            .buttonStyle(.plain)
        }
    }

    struct LockScreen: View {
        let attributes: WalkActivityAttributes
        let state: State
        let style: ActivityStyle

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                ActivityLockHeader(symbol: symbol(state), label: label(state), style: style) {
                    Clock(state: state)
                        .frame(maxWidth: 90, alignment: .trailing)
                        .accessibilityLabel("Walk time")
                }
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(ActivityFormat.steps(state.steps))
                                .font(ActivityFont.numeral(40))
                                .kerning(-0.4)
                                .foregroundStyle(style.ink)
                                .contentTransition(.numericText())
                            Text("steps").font(ActivityFont.label(15, relativeTo: .subheadline)).foregroundStyle(style.ink2)
                        }
                        Text(detail(state, goal: attributes.goalSteps))
                            .font(ActivityFont.label(13))
                            .foregroundStyle(style.ink2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if !state.isFinished {
                        Buttons(state: state, primary: style.accent, onPrimary: style.onAccent, neutral: style.track, ink: style.ink,
                                tinted: false)
                    }
                }
                ActivityLockBar(progress: progress(state, goal: attributes.goalSteps), style: style)
            }
            .padding(16)
        }
    }
}

// MARK: - Bedtime

/// The theme's night accent. A countdown to bedtime as the one big value, with snooze and
/// "I'm in bed" under it.
enum BedtimeActivityUI {
    typealias State = BedtimeActivityAttributes.ContentState

    static var hue: Color { IslandHue.night }

    enum Phase: Equatable { case countingDown(ClosedRange<Date>), due, inBed }

    static func phase(_ state: State, at date: Date = .now) -> Phase {
        if state.isInBed { return .inBed }
        return state.bedtime > date ? .countingDown(date...state.bedtime) : .due
    }

    static func symbol(_ phase: Phase) -> String { phase == .inBed ? "bed.double.fill" : "moon.zzz.fill" }
    static func wake(_ state: State) -> String { "Wake \(ActivityFormat.time(state.wake))" }
    static func untilText(_ state: State) -> String {
        "until \(ActivityFormat.time(state.bedtime))" + (state.snoozedMinutes > 0 ? ", +\(state.snoozedMinutes) min" : "")
    }

    static func sleepText(_ state: State) -> String { "Up to \(ActivityFormat.duration(state.sleepOpportunity)) of sleep" }

    struct CompactLeading: View {
        let state: State

        var body: some View {
            let p = phase(state)
            IslandGlyph(symbol: symbol(p), hue: hue, label: p == .inBed ? "In bed" : "Bedtime")
        }
    }

    struct CompactTrailing: View {
        let state: State

        var body: some View {
            Group {
                switch phase(state) {
                case .countingDown(let interval):
                    Text(timerInterval: interval, countsDown: true).foregroundStyle(hue).frame(maxWidth: 64)
                case .due:
                    Text("Now").foregroundStyle(hue)
                case .inBed:
                    Text(ActivityFormat.shortTime(state.wake))
                        .foregroundStyle(IslandInk.secondary)
                        .accessibilityLabel(wake(state))
                }
            }
            .font(IslandFont.compact)
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
        }
    }

    struct Minimal: View {
        let attributes: BedtimeActivityAttributes
        let state: State

        var body: some View {
            if case .countingDown = phase(state), attributes.startedAt < state.bedtime {
                IslandTimerRing(interval: attributes.startedAt...state.bedtime, hue: hue).accessibilityLabel("Bedtime")
            } else {
                IslandGlyph(symbol: symbol(phase(state)), hue: hue, size: 18, label: "Bedtime")
            }
        }
    }

    struct ExpandedLeading: View {
        let state: State

        var body: some View {
            let p = phase(state)
            IslandSensorRow(symbol: symbol(p), label: p == .inBed ? "In bed" : "Bedtime", hue: hue)
        }
    }

    struct ExpandedTrailing: View {
        let state: State

        var body: some View {
            IslandSensorTrailing {
                Text(wake(state)).font(IslandFont.caption).foregroundStyle(IslandInk.secondary)
            }
        }
    }

    struct ExpandedBottom: View {
        let state: State

        var body: some View {
            let p = phase(state)
            VStack(alignment: .leading, spacing: 8) {
                switch p {
                case .inBed:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sleep well").font(IslandFont.title).foregroundStyle(IslandInk.primary)
                        Text(sleepText(state)).font(IslandFont.subtitle).foregroundStyle(IslandInk.secondary)
                    }
                case .countingDown(let interval):
                    valueRow(Text(timerInterval: interval, countsDown: true), detail: untilText(state))
                    Buttons(neutral: IslandInk.fill, ink: .white, accent: hue, onAccent: Color(hex: 0x0B0A1F), height: 36)
                case .due:
                    valueRow(Text("Now"), detail: "Bedtime was \(ActivityFormat.time(state.bedtime))")
                    Buttons(neutral: IslandInk.fill, ink: .white, accent: hue, onAccent: Color(hex: 0x0B0A1F), height: 36)
                }
            }
            .lineLimit(1)
        }

        private func valueRow(_ value: Text, detail: String) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                value
                    .font(IslandFont.value)
                    .foregroundStyle(hue)
                    .frame(maxWidth: 150, alignment: .leading)
                Spacer(minLength: 0)
                Text(detail).font(IslandFont.subtitle).foregroundStyle(IslandInk.secondary).fixedSize()
            }
        }
    }

    /// Snooze (neutral) and "I'm in bed" (filled, the action you expect), 44 pt capsules.
    struct Buttons: View {
        let neutral: Color
        let ink: Color
        let accent: Color
        let onAccent: Color
        var height: CGFloat = 44

        var body: some View {
            HStack(spacing: 10) {
                Button(intent: SnoozeBedtimeIntent()) {
                    Text("Snooze 15 min")
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(Capsule().fill(neutral))
                        .foregroundStyle(ink)
                }
                .accessibilityLabel("Snooze bedtime 15 minutes")
                .accessibilityIdentifier("activity.bedtime.snooze")
                Button(intent: InBedIntent()) {
                    Text("I'm in bed")
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(Capsule().fill(accent))
                        .foregroundStyle(onAccent)
                }
                .accessibilityIdentifier("activity.bedtime.inBed")
            }
            .font(.system(size: 15, weight: .semibold))
            .buttonStyle(.plain)
        }
    }

    struct LockScreen: View {
        let state: State
        let style: ActivityStyle

        var body: some View {
            let p = phase(state)
            VStack(alignment: .leading, spacing: 10) {
                ActivityLockHeader(symbol: symbol(p), label: p == .inBed ? "In bed" : "Bedtime", style: style) {
                    Text(wake(state))
                }
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Group {
                        switch p {
                        case .countingDown(let interval): Text(timerInterval: interval, countsDown: true)
                        case .due: Text("Now")
                        case .inBed: Text("Sleep well")
                        }
                    }
                    .font(ActivityFont.numeral(p == .inBed ? 30 : 40))
                    .kerning(-0.4)
                    .foregroundStyle(style.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 170, alignment: .leading)
                    Spacer(minLength: 0)
                    Text(lockDetail(p))
                        .font(ActivityFont.label(13))
                        .foregroundStyle(style.ink2)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                }
                if p != .inBed {
                    Buttons(neutral: style.track, ink: style.ink, accent: style.accent, onAccent: style.onAccent, height: 40)
                }
            }
            .padding(16)
        }

        private func lockDetail(_ p: Phase) -> String {
            switch p {
            case .countingDown: untilText(state)
            case .due: "Bedtime was \(ActivityFormat.time(state.bedtime))"
            case .inBed: sleepText(state)
            }
        }
    }
}

// MARK: - Night

extension NightActivityAttributes.ContentState {
    /// "6:30 – 7:00 AM", short enough to never truncate; nil without a smart alarm.
    var wakeRange: String? {
        guard let start = windowStart, let end = windowEnd else { return nil }
        return (start..<end).formatted(.interval.hour().minute())
    }
}

/// The theme's night accent while tracking, orange when the alarm rings. The time asleep as the
/// one big value, the wake window beside it, and the night's progress toward it at the foot.
enum NightActivityUI {
    typealias State = NightActivityAttributes.ContentState

    static func hue(_ state: State) -> Color { state.isRinging ? IslandHue.alarm : IslandHue.night }
    static func symbol(_ state: State) -> String { state.isRinging ? "alarm.fill" : "moon.zzz.fill" }

    /// From the start of the night to the start of the wake window, when there is one.
    static func toWake(_ attributes: NightActivityAttributes, _ state: State) -> ClosedRange<Date>? {
        guard let start = state.windowStart, start > attributes.startedAt else { return nil }
        return attributes.startedAt...start
    }

    /// Time since the night started, as a system timer.
    struct Elapsed: View {
        let start: Date

        var body: some View {
            Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: true)
                .monospacedDigit()
                .accessibilityLabel("Time tracked")
        }
    }

    struct CompactLeading: View {
        let state: State

        var body: some View {
            IslandGlyph(symbol: symbol(state), hue: hue(state), label: state.isRinging ? "Alarm ringing" : "Tracking your night")
        }
    }

    /// The wake time with a small alarm mark, else the time tracked.
    struct CompactTrailing: View {
        let attributes: NightActivityAttributes
        let state: State

        var body: some View {
            Group {
                if state.isRinging {
                    Text("Wake").foregroundStyle(IslandHue.alarm)
                } else if let start = state.windowStart {
                    HStack(spacing: 3) {
                        Image(systemName: "alarm.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandHue.night)
                        Text(ActivityFormat.shortTime(start)).foregroundStyle(IslandInk.primary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Alarm from \(ActivityFormat.time(start))")
                } else {
                    Elapsed(start: attributes.startedAt)
                        .foregroundStyle(IslandHue.night)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 64)
                }
            }
            .font(IslandFont.compact)
            .lineLimit(1)
        }
    }

    struct Minimal: View {
        let attributes: NightActivityAttributes
        let state: State

        var body: some View {
            if !state.isRinging, let toWake = toWake(attributes, state) {
                IslandTimerRing(interval: toWake, countsDown: false, hue: IslandHue.night).accessibilityLabel("Tracking your night")
            } else {
                IslandGlyph(symbol: symbol(state), hue: hue(state), size: 18,
                            label: state.isRinging ? "Alarm ringing" : "Tracking your night")
            }
        }
    }

    struct ExpandedLeading: View {
        let state: State

        var body: some View {
            IslandSensorRow(symbol: symbol(state), label: state.isRinging ? "Alarm" : "Sleep", hue: hue(state))
        }
    }

    struct ExpandedTrailing: View {
        let attributes: NightActivityAttributes

        var body: some View {
            IslandSensorTrailing {
                Text("Since \(ActivityFormat.time(attributes.startedAt))").font(IslandFont.caption).foregroundStyle(IslandInk.secondary)
            }
        }
    }

    struct ExpandedBottom: View {
        let attributes: NightActivityAttributes
        let state: State

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                if state.isRinging {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("Good morning").font(IslandFont.title).foregroundStyle(IslandInk.primary)
                        Spacer(minLength: 0)
                        Text(ActivityFormat.duration(Date.now.timeIntervalSince(attributes.startedAt)))
                            .font(IslandFont.title.monospacedDigit())
                            .foregroundStyle(IslandHue.alarm)
                    }
                    Text("Open FORM to stop the alarm")
                        .font(IslandFont.subtitle)
                        .foregroundStyle(IslandInk.secondary)
                        .padding(.bottom, 8)
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 12) {
                        Elapsed(start: attributes.startedAt)
                            .font(IslandFont.value)
                            .foregroundStyle(IslandInk.primary)
                            .frame(maxWidth: 170, alignment: .leading)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(state.wakeRange ?? "No alarm")
                                .font(IslandFont.title.monospacedDigit())
                                .foregroundStyle(state.wakeRange == nil ? IslandInk.secondary : IslandHue.night)
                            Text(state.wakeRange == nil ? "Tracking only" : "Wake window")
                                .font(IslandFont.caption)
                                .foregroundStyle(IslandInk.secondary)
                        }
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                    }
                    if let toWake = toWake(attributes, state) {
                        IslandTimerBar(interval: toWake, countsDown: false, hue: IslandHue.night).islandFoot()
                    }
                }
            }
            .lineLimit(1)
        }
    }

    /// A title row (the mark, "Tracking your night", the start time), the time tracked as the one
    /// big number with the wake window beside it, and the night's progress toward the window.
    struct LockScreen: View {
        let attributes: NightActivityAttributes
        let state: State
        let style: ActivityStyle

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                ActivityLockHeader(symbol: symbol(state), label: state.isRinging ? "Good morning" : "Tracking your night", style: style) {
                    Text("Since \(ActivityFormat.time(attributes.startedAt))")
                }
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    if state.isRinging {
                        Text("Open FORM to stop the alarm")
                            .font(ActivityFont.label(17, weight: .semibold, relativeTo: .headline))
                            .foregroundStyle(style.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Elapsed(start: attributes.startedAt)
                            .font(ActivityFont.numeral(40))
                            .kerning(-0.4)
                            .foregroundStyle(style.ink)
                            .multilineTextAlignment(.leading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        Label(state.wakeRange ?? "Off", systemImage: state.wakeRange == nil ? "alarm" : "alarm.fill")
                            .font(ActivityFont.numeral(17, relativeTo: .headline))
                            .foregroundStyle(state.wakeRange == nil ? style.ink2 : style.accent)
                        Text(state.wakeRange == nil ? "No alarm" : "Wake window")
                            .font(ActivityFont.label(12))
                            .foregroundStyle(style.ink2)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
                if !state.isRinging, let toWake = toWake(attributes, state) {
                    IslandTimerBar(interval: toWake, countsDown: false, hue: style.accent).padding(.top, 2)
                }
            }
            .padding(16)
        }
    }
}
