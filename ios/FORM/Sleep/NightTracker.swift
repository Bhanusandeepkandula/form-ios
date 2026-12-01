import AVFoundation
import Foundation
import SwiftData
import UIKit
import FormCore

/// Bedtime choices from the Start night sheet.
struct NightSetup: Sendable, Equatable {
    var wakeWindow: WakeWindow?
    var soundDetection: Bool
    var keepClips: Bool
}

/// One tracked night at a time (ShutEye style, on this iPhone). Owns the sensor, the smart alarm,
/// saving and the Live Activity, and outlives the screens, so the Sleep page and the night
/// screen only read it.
///
/// Alarm: the in-app tone rings at the first lighter moment in the window (`NightEstimator`) or at
/// its end, while FORM runs (also with the phone locked, thanks to background audio). A backstop
/// is set a minute after the window ends for when iOS closed FORM in the night: a system alarm on
/// iOS 26 and later when allowed, otherwise one notification sound. Both go when the night ends.
@MainActor
@Observable
final class NightTracker {
    static let shared = NightTracker()

    enum Phase: Equatable { case idle, starting, running, ringing }

    private(set) var phase: Phase = .idle
    /// The night being tracked.
    private(set) var session: NightSession?

    @ObservationIgnored private var sensor: NightSensor?
    @ObservationIgnored private let tone = NightAlarmTone()
    @ObservationIgnored private var windowEnd: Task<Void, Never>?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {}

    /// Starting, running or ringing: the night screen shows.
    var isActive: Bool { phase != .idle }

    func start(_ setup: NightSetup) async {
        guard phase == .idle else { return }
        phase = .starting
        let microphone = await AVAudioApplication.requestRecordPermission()
        let now = Date.now
        var night = NightSession(start: now, wakeWindow: setup.wakeWindow, soundDetection: setup.soundDetection,
                                 keepClips: setup.soundDetection && setup.keepClips, microphone: microphone)
        let sensor = NightSensor()
        self.sensor = sensor
        let config = NightSensorConfig(start: now, soundDetection: night.soundDetection, keepClips: night.keepClips)
        let listening = await sensor.start(config, microphone: microphone,
                                           onMinute: Self.minuteHandler(self), onInterruption: Self.interruptionHandler(self))
        if !listening {
            night.microphone = false
            night.soundDetection = false
            night.keepClips = false
        }
        session = night
        phase = .running
        observePhoneUse()
        save(force: true)
        BedtimeActivityDriver.shared.end()
        NightActivityDriver.shared.start(startedAt: now, windowStart: night.wakeWindow?.start, windowEnd: night.wakeWindow?.end)
        if let window = night.wakeWindow { await arm(window) }
    }

    /// Stops the alarm tone and the sensing, saves the night and returns it for the report.
    func end() async -> NightSession? {
        guard phase == .running || phase == .ringing, session != nil else { return nil }
        windowEnd?.cancel()
        windowEnd = nil
        tone.stop()
        var last: NightMinute?
        var events: [NightEvent] = []
        if let sensor { (last, events) = await sensor.stop() }
        sensor = nil
        stopObservingPhoneUse()
        guard var night = session else { return nil }
        if let i = night.phoneUses?.lastIndex(where: { $0.end == nil }) { night.phoneUses?[i].end = .now }
        if let last, !night.minutes.contains(where: { $0.index == last.index }) { night.minutes.append(last) }
        night.minutes.sort { $0.index < $1.index }
        night.events += events
        night.end = .now
        if let id = night.systemAlarmID { NightSystemAlarm.cancel(id) }
        NightAlarmNotification.cancel()
        NightSensor.deactivateAudioSession()
        NightActivityDriver.shared.end()
        NightStore.save(night)
        session = nil
        phase = .idle
        return night
    }

    /// A night iOS cut short (FORM was closed overnight): closes it at its last recorded minute so
    /// it still gets a report. Its backstop alarm is left alone, so it still rings if it is due.
    func recoverUnfinished() -> NightSession? {
        guard phase == .idle, var night = NightStore.all().first(where: { $0.end == nil }) else { return nil }
        night.end = night.recordedEnd
        night.endedEarly = true
        NightStore.save(night)
        NightActivityDriver.shared.end()
        return night
    }

    // MARK: Private

    private func arm(_ window: WakeWindow) async {
        let backstop = window.end.addingTimeInterval(60)
        if let id = await NightSystemAlarm.schedule(at: backstop) {
            session?.systemAlarmID = id
            save(force: true)
        } else {
            await NightAlarmNotification.schedule(at: backstop)
        }
        windowEnd = Task { [weak self] in
            let wait = window.end.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.ring(.windowEnd)
        }
    }

    private func receive(_ minute: NightMinute, _ events: [NightEvent]) {
        guard var night = session else { return }
        if !night.minutes.contains(where: { $0.index == minute.index }) { night.minutes.append(minute) }
        night.events += events
        if (minute.tilt ?? 0) >= NightPhoneUse.pickUpTilt {
            night.phoneUses = NightPhoneUse.addingPickUp(night.phoneUses ?? [], minuteStart: night.date(ofMinute: minute.index),
                                                         minuteEnd: night.date(ofMinute: minute.index + 1))
        }
        session = night
        save()
        if let reason = NightEstimator.alarmMoment(night, now: .now) { ring(reason) }
    }

    // MARK: Phone use

    /// Unlocking (data protection lifts, needs a passcode) or bringing FORM back to the front
    /// starts a use; locking ends it. FORM keeps running in the background with the microphone,
    /// so these arrive all night.
    private func observePhoneUse() {
        stopObservingPhoneUse()
        observers = Self.observe(self, opens: [UIApplication.protectedDataDidBecomeAvailableNotification,
                                               UIApplication.willEnterForegroundNotification],
                                 closes: [UIApplication.protectedDataWillBecomeUnavailableNotification])
    }

    private func stopObservingPhoneUse() {
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers = []
    }

    private func phoneUnlocked() {
        guard phase == .running || phase == .ringing, var night = session else { return }
        var uses = night.phoneUses ?? []
        guard !uses.contains(where: { $0.end == nil }) else { return }
        uses.append(NightPhoneUse(kind: .unlocked, start: .now))
        night.phoneUses = uses
        session = night
        save(force: true)
    }

    private func phoneLocked() {
        guard var night = session, let i = night.phoneUses?.lastIndex(where: { $0.end == nil }) else { return }
        night.phoneUses?[i].end = .now
        session = night
        save(force: true)
    }

    private func interrupted() {
        session?.interruptions += 1
    }

    private func ring(_ reason: WakeReason) {
        guard phase == .running, var night = session, night.wakeWindow != nil else { return }
        night.wokeBy = reason
        night.wokeAt = .now
        session = night
        phase = .ringing
        tone.play()
        NightActivityDriver.shared.update(ringing: true)
        save(force: true)
    }

    /// Every 5 minutes, so a night iOS cuts short keeps almost everything.
    private func save(force: Bool = false) {
        guard let session, force || Date.now.timeIntervalSince(lastSave) >= 300 else { return }
        lastSave = .now
        NightStore.save(session)
    }

    // Formed outside the main actor: the sensor calls these on its own queue.
    nonisolated private static func minuteHandler(_ tracker: NightTracker) -> NightSensor.MinuteHandler {
        { minute, events in Task { @MainActor in tracker.receive(minute, events) } }
    }

    nonisolated private static func observe(_ tracker: NightTracker, opens: [Notification.Name],
                                            closes: [Notification.Name]) -> [NSObjectProtocol] {
        let center = NotificationCenter.default
        return opens.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in tracker.phoneUnlocked() } }
        } + closes.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in tracker.phoneLocked() } }
        }
    }

    nonisolated private static func interruptionHandler(_ tracker: NightTracker) -> NightSensor.InterruptionHandler {
        { Task { @MainActor in tracker.interrupted() } }
    }
}

/// The tracked night in the app's sleep log (an estimate), and its removal.
@MainActor
enum NightLog {
    /// Saves the night, replacing a tracked night for the same date. Nil when too little sleep was
    /// found to log.
    @discardableResult
    static func save(_ night: NightSession, context: ModelContext, isDemo: Bool) -> SleepNight? {
        guard let entry = NightEstimator.sleepNight(night, calendar: .current) else { return nil }
        removeEntries(for: entry.night, context: context)
        context.insert(SleepEntry(night: entry, origin: .tracked, isDemo: isDemo))
        try? context.save()
        return entry
    }

    /// Deletes the night, its clips and its sleep log entry.
    static func delete(_ night: NightSession, context: ModelContext) {
        NightStore.delete(night)
        removeEntries(for: SleepAnalysis.nightKey(for: night.start, calendar: .current), context: context)
        try? context.save()
    }

    private static func removeEntries(for key: Date, context: ModelContext) {
        let tracked = SleepEntry.Origin.tracked.rawValue
        let descriptor = FetchDescriptor<SleepEntry>(predicate: #Predicate { $0.originRaw == tracked && $0.night == key })
        for old in (try? context.fetch(descriptor)) ?? [] { context.delete(old) }
    }
}
