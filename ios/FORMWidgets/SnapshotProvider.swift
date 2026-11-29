import WidgetKit
import Foundation
import FormCore

struct SnapshotEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: WidgetSnapshot?
    let water: WaterSnapshot?

    /// Today's snapshot only. Totals from an earlier day are never shown as today's.
    var today: WidgetSnapshot? {
        guard let snapshot, snapshot.isCurrent(at: date, calendar: .current) else { return nil }
        return snapshot
    }

    /// Weight averages stay meaningful for a few days, so the trend widget shows them with
    /// their date even when today's totals are not in yet.
    var recent: WidgetSnapshot? {
        guard let snapshot, date.timeIntervalSince(snapshot.generatedAt) < 4 * 86_400 else { return nil }
        return snapshot
    }

    /// Today's water. A snapshot from an earlier day means nothing logged yet today, against
    /// the last known goal.
    var waterToday: WaterSnapshot? {
        guard let water else { return nil }
        if water.isCurrent(at: date, calendar: .current) { return water }
        var fresh = water
        fresh.day = Calendar.current.startOfDay(for: date)
        fresh.consumedMl = 0
        fresh.lastAddedAt = nil
        return fresh
    }

    /// Lock-screen numbers are redacted unless the person allowed details.
    var isPrivate: Bool { !(snapshot?.showsDetailOnLockScreen ?? water?.showsDetailOnLockScreen ?? false) }
}

/// Reads only the App Group snapshots (`snapshot.json`, `water.json`). No health records, no network.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: SnapshotBuilder.sample(), water: WaterSnapshot.sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let stored = SnapshotStore.shared.read()
        let water = WaterSnapshotStore.shared.read()
        let sample = context.isPreview && stored == nil
        completion(SnapshotEntry(date: .now, snapshot: sample ? SnapshotBuilder.sample() : stored,
                                 water: sample ? WaterSnapshot.sample() : water))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let snapshot = SnapshotStore.shared.read()
        let water = WaterSnapshotStore.shared.read()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        // A second entry at midnight flips the widget to the new day instead of showing yesterday's totals.
        let entries = [SnapshotEntry(date: now, snapshot: snapshot, water: water),
                       SnapshotEntry(date: tomorrow, snapshot: snapshot, water: water)]
        completion(Timeline(entries: entries, policy: .after(tomorrow.addingTimeInterval(3600))))
    }
}

/// The five trackers as widgets read them. Every value is optional: missing shows a dash.
enum WidgetTracker: String, CaseIterable, Sendable {
    case steps, water, food, exercise, sleep

    var title: String {
        switch self {
        case .steps: "Steps"
        case .water: "Water"
        case .food: "Food"
        case .exercise: "Exercise"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "shoeprints.fill"
        case .water: "drop.fill"
        case .food: "fork.knife"
        case .exercise: "flame.fill"
        case .sleep: "moon.zzz.fill"
        }
    }

    var link: URL {
        switch self {
        case .steps: FormLink.today
        case .water: FormLink.water
        case .food: FormLink.nutrition
        case .exercise: FormLink.training
        case .sleep: FormLink.sleep
        }
    }
}

struct TrackerReading {
    /// "6,214", "1.3", "820", or a dash.
    var value: String
    /// "steps", "L", "kcal left", "min".
    var unit: String
    /// Short value for tight spaces ("6.2k", "1.3L").
    var short: String
    /// Toward the goal, 0…1+. nil when unknown.
    var fraction: Double?
    /// "of 8,000".
    var caption: String
    var accessibility: String
    var hasValue: Bool { fraction != nil || value != WidgetFormat.dash }
}

extension SnapshotEntry {
    func reading(_ tracker: WidgetTracker) -> TrackerReading {
        let dash = WidgetFormat.dash
        let t = today?.trackers
        switch tracker {
        case .steps:
            guard let steps = t?.steps else {
                return TrackerReading(value: dash, unit: "steps", short: dash, fraction: nil, caption: "No steps yet", accessibility: "Steps unknown")
            }
            let goal = t?.stepGoal ?? DailyInsights.defaultStepGoal
            return TrackerReading(value: WidgetFormat.number(steps), unit: "steps", short: WidgetFormat.compact(steps),
                                  fraction: goal > 0 ? steps / goal : nil, caption: "of \(WidgetFormat.number(goal))",
                                  accessibility: "\(WidgetFormat.number(steps)) steps of \(WidgetFormat.number(goal))")
        case .water:
            guard let w = waterToday else {
                return TrackerReading(value: dash, unit: "L", short: dash, fraction: nil, caption: "Open FORM", accessibility: "Water unknown")
            }
            return TrackerReading(value: Hydration.litresValue(w.consumedMl), unit: "L", short: Hydration.litresValue(w.consumedMl) + "L",
                                  fraction: w.fraction, caption: "of \(Hydration.litres(w.goalMl))",
                                  accessibility: "Water \(Hydration.volume(w.consumedMl)) of \(Hydration.litres(w.goalMl))")
        case .food:
            guard let s = today, let left = s.kcalLeft, let target = s.calorieTarget else {
                return TrackerReading(value: dash, unit: "kcal left", short: dash, fraction: nil, caption: "No plan yet", accessibility: "Food unknown")
            }
            let over = left < 0
            return TrackerReading(value: WidgetFormat.number(abs(left)), unit: over ? "kcal over" : "kcal left",
                                  short: WidgetFormat.compact(abs(left)), fraction: s.eatenKcal / max(target.upper, 1),
                                  caption: "\(WidgetFormat.number(s.eatenKcal)) of \(WidgetFormat.number(target.upper))",
                                  accessibility: "\(WidgetFormat.number(abs(left))) kilocalories \(over ? "over" : "left"), \(WidgetFormat.number(s.eatenKcal)) eaten")
        case .exercise:
            guard let minutes = t?.exerciseMinutes else {
                return TrackerReading(value: dash, unit: "min", short: dash, fraction: nil, caption: "Nothing logged", accessibility: "Exercise unknown")
            }
            let goal = t?.exerciseGoalMinutes
            return TrackerReading(value: WidgetFormat.number(minutes), unit: "min", short: "\(WidgetFormat.number(minutes))m",
                                  fraction: goal.map { minutes / max($0, 1) } ?? (minutes > 0 ? 1 : 0),
                                  caption: goal.map { "of \(WidgetFormat.number($0)) min" } ?? "today",
                                  accessibility: "\(WidgetFormat.number(minutes)) exercise minutes")
        case .sleep:
            guard let minutes = t?.sleepMinutesLastNight else {
                return TrackerReading(value: dash, unit: "", short: dash, fraction: nil, caption: "No sleep data", accessibility: "Sleep unknown")
            }
            let goal = t?.sleepGoalMinutes ?? 480
            let text = WidgetFormat.duration(minutes: minutes)
            return TrackerReading(value: text, unit: "", short: "\(WidgetFormat.number(minutes / 60, decimals: 1))h",
                                  fraction: minutes / max(goal, 1), caption: "last night",
                                  accessibility: "Slept \(text) last night")
        }
    }
}
