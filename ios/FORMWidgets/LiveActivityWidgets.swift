import SwiftUI
import WidgetKit
import ActivityKit

// Lock Screen and Dynamic Island for workout, meal prep, walk, bedtime and night tracking. The
// views are in Platform/Shared/LiveActivityViews.swift (the island follows islandcn's rules, one
// hue per activity); this file only places them in each presentation. Every presentation opens
// FORM at the activity's page.

// MARK: - Workout

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutActivityUI.LockScreen(attributes: context.attributes, state: context.state, isStale: context.isStale,
                                         style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.training)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { WorkoutActivityUI.ExpandedLeading(state: state) }
                DynamicIslandExpandedRegion(.trailing) { WorkoutActivityUI.ExpandedTrailing(state: state) }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutActivityUI.ExpandedBottom(attributes: context.attributes, state: state)
                }
            } compactLeading: {
                WorkoutActivityUI.CompactLeading(state: state)
            } compactTrailing: {
                WorkoutActivityUI.CompactTrailing(state: state)
            } minimal: {
                WorkoutActivityUI.Minimal(state: state)
            }
            .widgetURL(FormLink.training)
            .keylineTint(WorkoutActivityUI.hue)
        }
    }
}

// MARK: - Meal prep

struct MealPrepLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MealPrepActivityAttributes.self) { context in
            MealPrepActivityUI.LockScreen(attributes: context.attributes, state: context.state, isStale: context.isStale,
                                          style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.mealPrep)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { MealPrepActivityUI.ExpandedLeading(state: state) }
                DynamicIslandExpandedRegion(.trailing) { MealPrepActivityUI.ExpandedTrailing(state: state) }
                DynamicIslandExpandedRegion(.bottom) {
                    MealPrepActivityUI.ExpandedBottom(attributes: context.attributes, state: state)
                }
            } compactLeading: {
                MealPrepActivityUI.CompactLeading(state: state)
            } compactTrailing: {
                MealPrepActivityUI.CompactTrailing(state: state)
            } minimal: {
                MealPrepActivityUI.Minimal(state: state)
            }
            .widgetURL(FormLink.mealPrep)
            .keylineTint(MealPrepActivityUI.hue)
        }
    }
}

// MARK: - Walk

struct WalkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkActivityAttributes.self) { context in
            WalkActivityUI.LockScreen(attributes: context.attributes, state: context.state, style: .lockScreen)
                .activityBackgroundTint(WidgetPalette.canvas)
                .activitySystemActionForegroundColor(WidgetTheme.current.onCanvas)
                .widgetURL(FormLink.today)
        } dynamicIsland: { context in
            let state = context.state
            let goal = context.attributes.goalSteps
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { WalkActivityUI.ExpandedLeading(state: state) }
                DynamicIslandExpandedRegion(.trailing) { WalkActivityUI.ExpandedTrailing(state: state) }
                DynamicIslandExpandedRegion(.bottom) { WalkActivityUI.ExpandedBottom(goal: goal, state: state) }
            } compactLeading: {
                WalkActivityUI.CompactLeading(state: state)
            } compactTrailing: {
                WalkActivityUI.CompactTrailing(state: state)
            } minimal: {
                WalkActivityUI.Minimal(goal: goal, state: state)
            }
            .widgetURL(FormLink.today)
            .keylineTint(WalkActivityUI.hue)
        }
    }
}

// MARK: - Bedtime

struct BedtimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BedtimeActivityAttributes.self) { context in
            BedtimeActivityUI.LockScreen(state: context.state, style: .night)
                .activityBackgroundTint(WidgetTheme.current.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.sleep)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { BedtimeActivityUI.ExpandedLeading(state: state) }
                DynamicIslandExpandedRegion(.trailing) { BedtimeActivityUI.ExpandedTrailing(state: state) }
                DynamicIslandExpandedRegion(.bottom) { BedtimeActivityUI.ExpandedBottom(state: state) }
            } compactLeading: {
                BedtimeActivityUI.CompactLeading(state: state)
            } compactTrailing: {
                BedtimeActivityUI.CompactTrailing(state: state)
            } minimal: {
                BedtimeActivityUI.Minimal(attributes: context.attributes, state: state)
            }
            .widgetURL(FormLink.sleep)
            .keylineTint(BedtimeActivityUI.hue)
        }
    }
}

// MARK: - Night

/// A night being tracked: time since Start night, and the smart alarm window.
struct NightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NightActivityAttributes.self) { context in
            NightActivityUI.LockScreen(attributes: context.attributes, state: context.state, style: .night)
                .activityBackgroundTint(WidgetTheme.current.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(FormLink.sleep)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { NightActivityUI.ExpandedLeading(state: state) }
                DynamicIslandExpandedRegion(.trailing) { NightActivityUI.ExpandedTrailing(attributes: context.attributes) }
                DynamicIslandExpandedRegion(.bottom) {
                    NightActivityUI.ExpandedBottom(attributes: context.attributes, state: state)
                }
            } compactLeading: {
                NightActivityUI.CompactLeading(state: state)
            } compactTrailing: {
                NightActivityUI.CompactTrailing(attributes: context.attributes, state: state)
            } minimal: {
                NightActivityUI.Minimal(attributes: context.attributes, state: state)
            }
            .widgetURL(FormLink.sleep)
            .keylineTint(NightActivityUI.hue(state))
        }
    }
}
