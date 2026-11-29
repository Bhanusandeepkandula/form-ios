import Foundation
import Observation
import FormCore

/// Training preferences the profile doesn't hold yet. Injuries are health information, so the
/// file is protected until first unlock and excluded from iCloud backup, like the profile.
struct TrainingSettings: Codable, Equatable, Sendable {
    var experience: TrainingExperience = .new
    var environment: TrainingEnvironment = .gym
    var availableDays: Set<TrainingWeekday> = Set(TrainingWeekday.allCases)
    var minutesPerSession: Int = 30
    var injuries: Set<InjuryArea> = []
    /// Used when the profile has no start date.
    var programStart: Date?
    /// Missed sessions and what the person chose. Replayed in order onto the generated week.
    var missed: [MissedEvent] = []

    struct MissedEvent: Codable, Equatable, Sendable, Identifiable {
        var id: String { sessionID }
        var sessionID: String
        var weekIndex: Int
        var markedOn: TrainingWeekday
        var resolution: MissedResolution
        var at: Date
    }
}

struct TrainingSettingsStore: Sendable {
    let url: URL

    static var live: TrainingSettingsStore {
        let dir = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return TrainingSettingsStore(url: dir.appending(path: "training-settings.json"))
    }

    func load() -> TrainingSettings? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TrainingSettings.self, from: data)
    }

    func save(_ settings: TrainingSettings) throws {
        let data = try JSONEncoder().encode(settings)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try mutable.setResourceValues(values)
    }

    func delete() { try? FileManager.default.removeItem(at: url) }
}

/// The week's plan and what's happened to it. Views own presentation; this owns the rules.
@MainActor
@Observable
final class TrainingModel {
    private(set) var settings = TrainingSettings()
    private(set) var isLoaded = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private let store = TrainingSettingsStore.live

    func load(isDemo: Bool) {
        guard !isLoaded else { return }
        self.isDemo = isDemo
        if !isDemo, let saved = store.load() { settings = saved }
        if settings.programStart == nil {
            // Remember the first day so week numbers don't restart on every launch.
            settings.programStart = Calendar.current.startOfDay(for: .now)
            if !isDemo { try? store.save(settings) }
        }
        isLoaded = true
    }

    func update(_ change: (inout TrainingSettings) -> Void) {
        var s = settings
        change(&s)
        settings = s
        if !isDemo { try? store.save(s) }
    }

    // MARK: Dates

    func programStart(profile: Profile?) -> Date {
        profile?.startDate ?? settings.programStart ?? Calendar.current.startOfDay(for: .now)
    }

    /// Weeks since the Monday on or before the program start. 0 before the start.
    func weekIndex(profile: Profile?, now: Date = .now, calendar: Calendar = .current) -> Int {
        let startMonday = Self.monday(of: programStart(profile: profile), calendar: calendar)
        let thisMonday = Self.monday(of: now, calendar: calendar)
        let days = calendar.dateComponents([.day], from: startMonday, to: thisMonday).day ?? 0
        return max(0, days / 7)
    }

    static func monday(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let offset = TrainingWeekday(date: day, calendar: calendar).rawValue - 1
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    static func date(of weekday: TrainingWeekday, inWeekOf now: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: weekday.rawValue - 1, to: monday(of: now, calendar: calendar)) ?? now
    }

    // MARK: Plan

    func input(profile: Profile?, weekIndex: Int, bodyWeightKg: Double?) -> TrainingInput {
        TrainingInput(experience: settings.experience, clearance: profile?.clearance ?? .notYet,
                      environment: settings.environment, availableDays: settings.availableDays,
                      minutesPerSession: settings.minutesPerSession, injuries: settings.injuries,
                      weekIndex: weekIndex, bodyWeightKg: bodyWeightKg ?? profile?.weightKg)
    }

    /// This week's plan with every missed session replayed through the rebalancer.
    func week(profile: Profile?, completedIDs: Set<String>, bodyWeightKg: Double? = nil, now: Date = .now) -> RebalanceResult {
        let index = weekIndex(profile: profile, now: now)
        var plan = ProgramGenerator.week(input(profile: profile, weekIndex: index, bodyWeightKg: bodyWeightKg))
        var adjustments: [TrainingAdjustment] = []
        var events = settings.missed.filter { $0.weekIndex == index }
        // Sample data shows a missed session too: the week's first earlier training day not done.
        if isDemo, events.isEmpty {
            let today = TrainingWeekday(date: now, calendar: .current)
            if let missed = plan.sessions.first(where: { $0.isTrainingDay && $0.weekday < today && !completedIDs.contains($0.id) }) {
                events = [.init(sessionID: missed.id, weekIndex: index, markedOn: today, resolution: .reschedule, at: now)]
            }
        }
        for event in events {
            let result = WeekRebalancer.apply(missed: event.sessionID, resolution: event.resolution, to: plan,
                                              today: event.markedOn, completedIDs: completedIDs)
            plan = result.week
            adjustments += result.adjustments
        }
        return RebalanceResult(week: plan, adjustments: adjustments)
    }

    func markMissed(_ session: PlannedSession, resolution: MissedResolution, today: TrainingWeekday) {
        update { s in
            s.missed.removeAll { $0.sessionID == session.id && $0.weekIndex == session.weekIndex }
            s.missed.append(.init(sessionID: session.id, weekIndex: session.weekIndex, markedOn: today,
                                  resolution: resolution, at: .now))
            // Keep a few weeks of history only.
            s.missed.removeAll { $0.weekIndex < session.weekIndex - 4 }
        }
    }

    /// Undo: removes the event for this session and any that were replayed after it.
    func undoMissed(sessionID: String, weekIndex: Int) {
        update { s in
            guard let event = s.missed.first(where: { $0.sessionID == sessionID && $0.weekIndex == weekIndex }) else { return }
            s.missed.removeAll { $0.weekIndex == weekIndex && $0.at >= event.at }
        }
    }

    func missedEvent(for sessionID: String, weekIndex: Int) -> TrainingSettings.MissedEvent? {
        settings.missed.first { $0.sessionID == sessionID && $0.weekIndex == weekIndex }
    }

    func reset() {
        store.delete()
        settings = TrainingSettings()
        settings.programStart = Calendar.current.startOfDay(for: .now)
    }
}
