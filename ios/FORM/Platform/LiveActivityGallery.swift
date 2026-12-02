#if DEBUG
import SwiftUI
import ActivityKit

// TEMPORARY: a gallery of every Live Activity presentation for screenshot checks. Launch with
// `-liveActivityGallery <workout|mealPrep|walk|bedtime|night>`; FORMUITests/TourTmpTests.swift
// snaps it. Draws the shared views from Platform/Shared/LiveActivityViews.swift inside black shapes
// at islandcn's measured sizes (compact 36.85 tall, minimal 36.85 round, expanded 374.34 wide
// with 47.9 corners and the 18.5 / 17.81 insets). Not for commit.

enum LiveActivityGallery {
    static var requested: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-liveActivityGallery") else { return nil }
        return i + 1 < args.count ? args[i + 1] : "workout"
    }

    /// `-liveActivityStart workout,walk`: ends every FORM activity, then starts real ones with
    /// sample states, so the simulator's own island and Lock Screen draw them.
    static var startKinds: [String] {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-liveActivityStart"), i + 1 < args.count else { return [] }
        return args[i + 1].split(separator: ",").map(String.init)
    }

    @MainActor static func startReal() async {
        let kinds = startKinds
        guard !kinds.isEmpty else { return }
        for a in Activity<WorkoutActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        for a in Activity<MealPrepActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        for a in Activity<WalkActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        for a in Activity<BedtimeActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        for a in Activity<NightActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        let now = Date.now
        for kind in kinds {
            switch kind {
            case "workout", "workoutRest":
                let rest = kind == "workoutRest"
                let state = WorkoutActivityAttributes.ContentState(
                    exerciseName: "Goblet squat", setLabel: "Set 2 of 3", completedSets: 4, totalSets: 12,
                    elapsedReference: now.addingTimeInterval(-761), restStartedAt: rest ? now.addingTimeInterval(-10) : nil,
                    restEndsAt: rest ? now.addingTimeInterval(170) : nil, exerciseSymbol: "figure.strengthtraining.functional",
                    setNumber: 2, setCount: 3)
                _ = try? Activity.request(attributes: WorkoutActivityAttributes(sessionID: "gallery", workoutName: "Lower body A",
                                                                                startedAt: now.addingTimeInterval(-900)),
                                          content: .init(state: state, staleDate: nil))
            case "mealPrep":
                let state = MealPrepActivityAttributes.ContentState(stepTitle: "Simmer the dal until it thickens", stepNumber: 2, stepCount: 5,
                                                                   timerStartedAt: now.addingTimeInterval(-120), timerEndsAt: now.addingTimeInterval(480))
                _ = try? Activity.request(attributes: MealPrepActivityAttributes(sessionName: "Sunday prep", startedAt: now),
                                          content: .init(state: state, staleDate: nil))
            case "walk":
                let state = WalkActivityAttributes.ContentState(steps: 4210, distanceMeters: 2940, timerStart: now.addingTimeInterval(-1440))
                _ = try? Activity.request(attributes: WalkActivityAttributes(goalSteps: 6000, startedAt: now.addingTimeInterval(-1440)),
                                          content: .init(state: state, staleDate: nil))
            case "bedtime":
                let state = BedtimeActivityAttributes.ContentState(bedtime: now.addingTimeInterval(42 * 60), wake: now.addingTimeInterval(9 * 3600))
                _ = try? Activity.request(attributes: BedtimeActivityAttributes(startedAt: now.addingTimeInterval(-1800)),
                                          content: .init(state: state, staleDate: nil))
            case "night", "nightRinging":
                let state = NightActivityAttributes.ContentState(windowStart: now.addingTimeInterval(48 * 60), windowEnd: now.addingTimeInterval(78 * 60),
                                                                isRinging: kind == "nightRinging")
                _ = try? Activity.request(attributes: NightActivityAttributes(startedAt: now.addingTimeInterval(-(6 * 3600 + 42 * 60))),
                                          content: .init(state: state, staleDate: nil))
            default: break
            }
        }
    }
}

struct LiveActivityGalleryView: View {
    let kind: String
    private let now = Date.now

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Live Activity gallery: \(kind)").font(.headline)
                switch kind {
                case "mealPrep": mealPrep
                case "walk": walk
                case "bedtime": bedtime
                case "night": night
                default: workout
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 60)
        }
        .background(Color(white: 0.78))
        .task { await LiveActivityGallery.startReal() }
    }

    // MARK: Workout

    @ViewBuilder private var workout: some View {
        let a = WorkoutActivityAttributes(sessionID: "g", workoutName: "Lower body A", startedAt: now.addingTimeInterval(-900))
        let base = { (rest: Bool, paused: Bool, done: Bool) in
            WorkoutActivityAttributes.ContentState(
                exerciseName: "Goblet squat", setLabel: "Set 2 of 3", completedSets: done ? 12 : 4, totalSets: 12,
                elapsedReference: now.addingTimeInterval(-761), isPaused: paused, pausedElapsedSeconds: paused || done ? 761 : nil,
                restStartedAt: rest ? now.addingTimeInterval(-30) : nil, restEndsAt: rest ? now.addingTimeInterval(60) : nil,
                isFinished: done, exerciseSymbol: "figure.strengthtraining.functional", setNumber: 2, setCount: 3)
        }
        ForEach(Array([("Working", base(false, false, false)), ("Resting", base(true, false, false)),
                       ("Paused", base(false, true, false)), ("Finished", base(false, false, true))].enumerated()), id: \.offset) { _, item in
            section(item.0) {
                compactRow { WorkoutActivityUI.CompactLeading(state: item.1) } trailing: {
                    WorkoutActivityUI.CompactTrailing(state: item.1)
                } minimal: { WorkoutActivityUI.Minimal(state: item.1) }
                expanded { WorkoutActivityUI.ExpandedLeading(state: item.1) } trailing: {
                    WorkoutActivityUI.ExpandedTrailing(state: item.1)
                } bottom: { WorkoutActivityUI.ExpandedBottom(attributes: a, state: item.1) }
                lock(night: false) { WorkoutActivityUI.LockScreen(attributes: a, state: item.1, isStale: false, style: .lockScreen) }
            }
        }
    }

    // MARK: Meal prep

    @ViewBuilder private var mealPrep: some View {
        let a = MealPrepActivityAttributes(sessionName: "Sunday prep", startedAt: now.addingTimeInterval(-1500))
        let states = [
            ("Step with a timer", MealPrepActivityAttributes.ContentState(stepTitle: "Simmer the dal until it thickens", stepNumber: 2, stepCount: 5,
                                                                         timerStartedAt: now.addingTimeInterval(-120), timerEndsAt: now.addingTimeInterval(480))),
            ("Step, no timer", MealPrepActivityAttributes.ContentState(stepTitle: "Chop the onions", stepNumber: 3, stepCount: 5)),
            ("Finished", MealPrepActivityAttributes.ContentState(stepTitle: "Pack the boxes", stepNumber: 5, stepCount: 5, isFinished: true)),
        ]
        ForEach(Array(states.enumerated()), id: \.offset) { _, item in
            section(item.0) {
                compactRow { MealPrepActivityUI.CompactLeading(state: item.1) } trailing: {
                    MealPrepActivityUI.CompactTrailing(state: item.1)
                } minimal: { MealPrepActivityUI.Minimal(state: item.1) }
                expanded { MealPrepActivityUI.ExpandedLeading(state: item.1) } trailing: {
                    MealPrepActivityUI.ExpandedTrailing(state: item.1)
                } bottom: { MealPrepActivityUI.ExpandedBottom(attributes: a, state: item.1) }
                lock(night: false) { MealPrepActivityUI.LockScreen(attributes: a, state: item.1, isStale: false, style: .lockScreen) }
            }
        }
    }

    // MARK: Walk

    @ViewBuilder private var walk: some View {
        let a = WalkActivityAttributes(goalSteps: 6000, startedAt: now.addingTimeInterval(-1440))
        let moving = WalkActivityAttributes.ContentState(steps: 4210, distanceMeters: 2940, timerStart: now.addingTimeInterval(-1440))
        let states = [("Walking", moving), ("Paused", moving.paused(at: now.addingTimeInterval(-60))),
                      ("Finished", WalkActivityAttributes.ContentState(steps: 6240, distanceMeters: 4410, timerStart: now.addingTimeInterval(-2700))
                        .finished(at: now))]
        ForEach(Array(states.enumerated()), id: \.offset) { _, item in
            section(item.0) {
                compactRow { WalkActivityUI.CompactLeading(state: item.1) } trailing: {
                    WalkActivityUI.CompactTrailing(state: item.1)
                } minimal: { WalkActivityUI.Minimal(goal: a.goalSteps, state: item.1) }
                expanded { WalkActivityUI.ExpandedLeading(state: item.1) } trailing: {
                    WalkActivityUI.ExpandedTrailing(state: item.1)
                } bottom: { WalkActivityUI.ExpandedBottom(goal: a.goalSteps, state: item.1) }
                lock(night: false) { WalkActivityUI.LockScreen(attributes: a, state: item.1, style: .lockScreen) }
            }
        }
    }

    // MARK: Bedtime

    @ViewBuilder private var bedtime: some View {
        let a = BedtimeActivityAttributes(startedAt: now.addingTimeInterval(-1800))
        let wake = now.addingTimeInterval(8 * 3600 + 45 * 60)
        let states = [
            ("Counting down", BedtimeActivityAttributes.ContentState(bedtime: now.addingTimeInterval(42 * 60 + 10), wake: wake)),
            ("Snoozed", BedtimeActivityAttributes.ContentState(bedtime: now.addingTimeInterval(12 * 60), wake: wake, snoozedMinutes: 15)),
            ("Bedtime passed", BedtimeActivityAttributes.ContentState(bedtime: now.addingTimeInterval(-300), wake: wake)),
            ("In bed", BedtimeActivityAttributes.ContentState(bedtime: now.addingTimeInterval(-60), wake: wake, isInBed: true)),
        ]
        ForEach(Array(states.enumerated()), id: \.offset) { _, item in
            section(item.0) {
                compactRow { BedtimeActivityUI.CompactLeading(state: item.1) } trailing: {
                    BedtimeActivityUI.CompactTrailing(state: item.1)
                } minimal: { BedtimeActivityUI.Minimal(attributes: a, state: item.1) }
                expanded { BedtimeActivityUI.ExpandedLeading(state: item.1) } trailing: {
                    BedtimeActivityUI.ExpandedTrailing(state: item.1)
                } bottom: { BedtimeActivityUI.ExpandedBottom(state: item.1) }
                lock(night: true) { BedtimeActivityUI.LockScreen(state: item.1, style: .night) }
            }
        }
    }

    // MARK: Night

    @ViewBuilder private var night: some View {
        let a = NightActivityAttributes(startedAt: now.addingTimeInterval(-(6 * 3600 + 42 * 60)))
        let states = [
            ("Tracking, alarm set", NightActivityAttributes.ContentState(windowStart: now.addingTimeInterval(48 * 60),
                                                                        windowEnd: now.addingTimeInterval(78 * 60))),
            ("Tracking, no alarm", NightActivityAttributes.ContentState(windowStart: nil, windowEnd: nil)),
            ("Alarm ringing", NightActivityAttributes.ContentState(windowStart: now.addingTimeInterval(-600),
                                                                  windowEnd: now.addingTimeInterval(1200), isRinging: true)),
        ]
        ForEach(Array(states.enumerated()), id: \.offset) { _, item in
            section(item.0) {
                compactRow { NightActivityUI.CompactLeading(state: item.1) } trailing: {
                    NightActivityUI.CompactTrailing(attributes: a, state: item.1)
                } minimal: { NightActivityUI.Minimal(attributes: a, state: item.1) }
                expanded { NightActivityUI.ExpandedLeading(state: item.1) } trailing: {
                    NightActivityUI.ExpandedTrailing(attributes: a)
                } bottom: { NightActivityUI.ExpandedBottom(attributes: a, state: item.1) }
                lock(night: true) { NightActivityUI.LockScreen(attributes: a, state: item.1, style: .night) }
            }
        }
    }

    // MARK: Shapes

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.black.opacity(0.7))
            content()
        }
    }

    /// The compact pill (glyph 7.42 from the end, the 94.85 sensor box, trailing ending 8.4 from
    /// the end) and the 36.85 minimal circle beside it.
    private func compactRow<L: View, T: View, M: View>(@ViewBuilder _ leading: () -> L, @ViewBuilder trailing: () -> T,
                                                       @ViewBuilder minimal: () -> M) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 0) {
                leading().frame(minWidth: 22).padding(.leading, 7.42).padding(.trailing, 6.65)
                sensor.frame(width: 94.85 - 13.3)
                trailing().frame(maxWidth: 72).padding(.leading, 0.6).padding(.trailing, 8.4)
            }
            .frame(height: 36.85)
            .background(Capsule().fill(.black))
            minimal()
                .frame(width: 36.85, height: 36.85)
                .background(Circle().fill(.black))
            Spacer(minLength: 0)
        }
        .environment(\.colorScheme, .dark)
    }

    /// The expanded island: 374.34 wide, 47.9 continuous corners, content inset 18.5 / 17.81,
    /// leading and trailing beside the sensor, bottom underneath.
    private func expanded<L: View, T: View, B: View>(@ViewBuilder _ leading: () -> L, @ViewBuilder trailing: () -> T,
                                                     @ViewBuilder bottom: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                leading().frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 110, height: 26)
                trailing().frame(maxWidth: .infinity, alignment: .trailing)
            }
            bottom()
        }
        .padding(.leading, 18.5)
        .padding(.trailing, 17.81)
        .padding(.top, 14)
        .padding(.bottom, 18.35)
        .frame(width: 374.34, alignment: .leading)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 47.9, style: .continuous).fill(.black)
                sensor.frame(width: 94.85, height: 36.84)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// The Lock Screen card: the theme canvas (or night), 22 pt corners, 374 wide.
    private func lock<C: View>(night: Bool, @ViewBuilder _ content: () -> C) -> some View {
        let c = ThemeID.current.colors
        return content()
            .frame(width: 374, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(night ? c.night : c.canvas))
    }

    /// Where the camera sits: drawn faintly so content that strays into it shows.
    private var sensor: some View {
        Capsule().fill(Color(white: 0.1)).frame(height: 36.84)
    }
}
#endif
