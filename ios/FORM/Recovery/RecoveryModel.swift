import Foundation
import Observation
import SwiftData
import FormCore

/// Recovery state for the Training and Recovery screens: syncs Apple Health nights into
/// `SleepEntry` rows (one per source per night) and holds heart data in memory.
@MainActor
@Observable
final class RecoveryModel {
    enum SyncState: Equatable { case idle, syncing, synced, unavailable }

    private(set) var syncState: SyncState = .idle
    private(set) var restingHeartRate: [DatedValue] = []
    private(set) var hrv: [DatedValue] = []
    private(set) var breathingRate: [DatedValue] = []
    private(set) var wristTemperature: [DatedValue] = []

    /// Overnight readings for `OvernightCheck`, only the ones that exist.
    var overnightReadings: [OvernightCheck.Signal: [DatedValue]] {
        [.restingHeartRate: restingHeartRate, .heartRateVariability: hrv,
         .breathingRate: breathingRate, .wristTemperature: wristTemperature].filter { !$0.value.isEmpty }
    }
    /// What the person's watch or band records; phone only until Health shows otherwise. Kept
    /// between launches so watch cards don't flash in.
    private(set) var devices: DeviceCapabilities = {
        guard let data = UserDefaults.standard.data(forKey: RecoveryModel.devicesKey),
              let saved = try? JSONDecoder().decode(DeviceCapabilities.self, from: data) else { return .phoneOnly }
        return saved
    }()
    nonisolated static let devicesKey = "recovery.devices.v1"

    /// The last device check, for pages that don't hold a `RecoveryModel`.
    static var savedDevices: DeviceCapabilities {
        guard let data = UserDefaults.standard.data(forKey: devicesKey),
              let saved = try? JSONDecoder().decode(DeviceCapabilities.self, from: data) else { return .phoneOnly }
        return saved
    }
    private(set) var lastSync: Date?

    @ObservationIgnored private let service = SleepService()
    /// Nights older than this are left as they were last synced.
    static let syncWindowDays = 30

    var healthAvailable: Bool { service.isAvailable }

    func connectHealth(context: ModelContext, isDemo: Bool) async {
        await service.requestAuthorization()
        service.resetAnchor()
        await refresh(context: context, isDemo: isDemo, force: true)
    }

    /// Re-reads Apple Health when sleep changed (anchored query) or when forced. Never prompts.
    func refresh(context: ModelContext, isDemo: Bool, force: Bool = false) async {
        if isDemo {
            restingHeartRate = RecoveryDemo.restingHeartRate()
            hrv = RecoveryDemo.hrv()
            breathingRate = RecoveryDemo.breathingRate()
            devices = DeviceCapabilities(wearableHeartRate: true, sleepStages: true, heartRateVariability: true)
            syncState = .synced
            return
        }
        guard service.isAvailable else { syncState = .unavailable; return }
        guard syncState != .syncing else { return }
        syncState = .syncing
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -Self.syncWindowDays, to: calendar.startOfDay(for: .now)) ?? .now

        if force { service.resetAnchor() }
        if await service.sleepChangedSinceLastCheck(window: start) {
            let samples = await service.sleepSamples(from: start.addingTimeInterval(-12 * 3600))
            let nights = SleepAnalysis.nights(from: samples, calendar: calendar).filter { $0.night >= start }
            upsert(nights, since: start, in: context)
        }
        restingHeartRate = await service.restingHeartRate()
        hrv = await service.heartRateVariability()
        breathingRate = await service.breathingRate()
        wristTemperature = await service.wristTemperature()
        let found = await service.capabilities()
        if found != devices {
            devices = found
            UserDefaults.standard.set(try? JSONEncoder().encode(found), forKey: Self.devicesKey)
        }
        lastSync = .now
        syncState = .synced
    }

    /// Mirrors Apple Health for the window: updates changed nights, adds new ones and removes
    /// nights whose samples were deleted in Health. Manual entries are never touched.
    private func upsert(_ nights: [SleepNight], since start: Date, in context: ModelContext) {
        let origin = SleepEntry.Origin.healthKit.rawValue
        let descriptor = FetchDescriptor<SleepEntry>(predicate: #Predicate { $0.originRaw == origin && $0.night >= start })
        let existing = (try? context.fetch(descriptor)) ?? []
        var byKey: [String: SleepEntry] = [:]
        for entry in existing {
            if let key = entry.externalKey { byKey[key] = entry }
        }
        var seen: Set<String> = []
        for night in nights {
            let key = SleepEntry.key(for: night)
            seen.insert(key)
            if let entry = byKey[key] {
                entry.apply(night)
            } else {
                context.insert(SleepEntry(night: night, origin: .healthKit))
            }
        }
        for entry in existing where !seen.contains(entry.externalKey ?? "") {
            context.delete(entry)
        }
        try? context.save()
    }
}

/// Builds FormCore's readiness input from stored entries. Pure apart from the inputs.
enum RecoverySnapshot {
    struct Result {
        var assessment: ReadinessAssessment
        var lastNight: SleepNight?
        var nights: [SleepNight]
        var week: SleepWeekSummary
        var todayCheckIn: RecoveryCheckIn?
    }

    static func make(sleep: [SleepEntry], checkIns: [RecoveryCheckIn], sessions: [WorkoutSessionRecord],
                     restingHeartRate: [DatedValue], hrv: [DatedValue], preferredSourceID: String?,
                     now: Date = .now, calendar: Calendar = .current) -> Result {
        let nights = SleepAnalysis.onePerNight(sleep.map(\.sleepNight), preferredSourceID: preferredSourceID)
        let today = calendar.startOfDay(for: now)
        let lastNight = nights.last { $0.night == today }
        let checkIn = checkIns.filter { calendar.isDate($0.date, inSameDayAs: now) }.max { $0.date < $1.date }

        let completed = sessions.filter { $0.status == .completed }.sorted { $0.startedAt < $1.startedAt }
        let recentHard = completed.filter { $0.focus.isStrength && now.timeIntervalSince($0.startedAt) <= 48 * 3600 }.count

        func recent(_ series: [DatedValue]) -> Double? {
            guard let last = series.last, now.timeIntervalSince(last.date) <= 2 * 86_400 else { return nil }
            return last.value
        }

        let input = RecoveryInput(
            lastNightAsleepSeconds: lastNight?.asleepSeconds,
            fatigue: checkIn?.fatigue, soreness: checkIn?.soreness,
            restingHeartRate: recent(restingHeartRate), restingHeartRateBaseline: Readiness.baseline(restingHeartRate),
            hrvMs: recent(hrv), hrvBaselineMs: Readiness.baseline(hrv),
            painInLastSession: completed.last?.hadPain ?? false,
            hardSessionsLast48h: recentHard)
        return Result(assessment: Readiness.assess(input), lastNight: lastNight, nights: nights,
                      week: SleepAnalysis.weekSummary(nights, asOf: now, calendar: calendar), todayCheckIn: checkIn)
    }

    /// Every source seen in stored sleep, for the source picker.
    static func sources(in sleep: [SleepEntry]) -> [SleepSource] {
        var seen: [String: SleepSource] = [:]
        for entry in sleep where entry.origin != .manual {
            seen[entry.sourceID] = SleepSource(id: entry.sourceID, name: entry.sourceName)
        }
        return seen.values.sorted { $0.name < $1.name }
    }
}
