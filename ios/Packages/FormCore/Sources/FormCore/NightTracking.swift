import Foundation

// Overnight tracking with the iPhone (ShutEye style, on device): what one night records, and the
// documented heuristic that turns movement and sound into an estimated timeline, a smart alarm
// moment, a simple score and a comparison with the last 7 nights. Foundation only.

/// Sounds the built-in SoundAnalysis classifier spots that are worth keeping.
public enum NightSound: String, Codable, Sendable, CaseIterable, Identifiable {
    case snoring, talking, coughing
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .snoring: "Snoring"
        case .talking: "Sleep talk"
        case .coughing: "Cough"
        }
    }

    public var symbol: String {
        switch self {
        case .snoring: "zzz"
        case .talking: "quote.bubble.fill"
        case .coughing: "lungs.fill"
        }
    }

    /// Label in Apple's built-in sound classifier (`SNClassifierIdentifier.version1`).
    public var classifierLabel: String {
        switch self {
        case .snoring: "snoring"
        case .talking: "speech"
        case .coughing: "cough"
        }
    }

    /// Confidence a classifier window needs to count. Real snoring through a phone on a mattress
    /// often scores 0.3 to 0.6 in Apple's classifier, so a higher bar misses most of it.
    public var minimumConfidence: Double {
        switch self {
        case .snoring: 0.35
        case .talking: 0.5
        case .coughing: 0.5
        }
    }

    /// Confidence night right's snore model (`SnoreClassifier.mlmodel`) needs for snoring. It only
    /// tells snoring from not snoring, so a window counts when snoring is the likelier answer.
    public static let snoreModelConfidence = 0.5

    /// Windows (about half a second apart) that must hear the sound within `hitWindow` before it
    /// counts as an event, so one stray window from a passing car never becomes an event. Not in a
    /// row: snoring comes once a breath, with quiet windows between.
    public var requiredHits: Int {
        switch self {
        case .snoring: 3
        case .talking: 2
        case .coughing: 1
        }
    }

    /// Seconds in which `requiredHits` must land.
    public var hitWindow: TimeInterval {
        switch self {
        case .snoring: 15
        case .talking: 8
        case .coughing: 2
        }
    }

    /// Whether the hits so far (newest last) open an event at `now`.
    public static func opensEvent(_ sound: NightSound, hits: [Date], now: Date) -> Bool {
        hits.filter { now.timeIntervalSince($0) <= sound.hitWindow }.count >= sound.requiredHits
    }
}

/// When the phone was used in the night. Counted as awake.
public struct NightPhoneUse: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// Unlocked (or FORM opened) until locked again.
        case unlocked
        /// Picked up: the phone turned over 45 degrees, without an unlock.
        case pickedUp
    }

    public var id: UUID
    public var kind: Kind
    public var start: Date
    /// nil while still in use.
    public var end: Date?

    public init(id: UUID = UUID(), kind: Kind, start: Date, end: Date? = nil) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
    }

    /// Tilt of the phone in one minute (degrees from where it lay) that reads as picked up.
    public static let pickUpTilt = 45.0

    /// Adds a picked-up minute: extends a pick-up that ended at this minute's start, skips a
    /// minute an unlock already covers, else starts a new one.
    public static func addingPickUp(_ uses: [NightPhoneUse], minuteStart: Date, minuteEnd: Date) -> [NightPhoneUse] {
        var uses = uses
        if uses.contains(where: { $0.kind == .unlocked && $0.start < minuteEnd && ($0.end ?? .distantFuture) > minuteStart }) {
            return uses
        }
        if let i = uses.lastIndex(where: { $0.kind == .pickedUp }), let end = uses[i].end,
           abs(end.timeIntervalSince(minuteStart)) < 1 {
            uses[i].end = minuteEnd
            return uses
        }
        uses.append(NightPhoneUse(kind: .pickedUp, start: minuteStart, end: minuteEnd))
        return uses
    }
}

/// One minute of the night. `index` counts minutes from the start of the session.
public struct NightMinute: Codable, Sendable, Hashable {
    public var index: Int
    /// Average loudness, dBFS. nil without the microphone.
    public var level: Double?
    public var peak: Double?
    /// Share of accelerometer samples that moved more than 0.01 g, 0...1. nil without motion data.
    public var movement: Double?
    /// Classifier windows that heard each sound this minute.
    public var snoring: Int
    public var talking: Int
    public var coughing: Int
    /// Classifier windows that heard breathing. nil in nights recorded before this was kept.
    public var breathing: Int?
    /// Largest turn of the phone this minute, degrees from where it lay. nil without motion data.
    public var tilt: Double?

    public init(index: Int, level: Double? = nil, peak: Double? = nil, movement: Double? = nil,
                snoring: Int = 0, talking: Int = 0, coughing: Int = 0, breathing: Int? = nil, tilt: Double? = nil) {
        self.breathing = breathing
        self.tilt = tilt
        self.index = index
        self.level = level
        self.peak = peak
        self.movement = movement
        self.snoring = snoring
        self.talking = talking
        self.coughing = coughing
    }

    public func count(_ sound: NightSound) -> Int {
        switch sound {
        case .snoring: snoring
        case .talking: talking
        case .coughing: coughing
        }
    }
}

/// A detected sound, with its short clip when one was kept.
public struct NightEvent: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var kind: NightSound
    public var start: Date
    public var duration: TimeInterval
    public var confidence: Double
    /// File name in the clips folder (AAC, about 10 s). nil when no clip was kept or it was deleted.
    public var clipFile: String?

    public init(id: UUID = UUID(), kind: NightSound, start: Date, duration: TimeInterval, confidence: Double,
                clipFile: String? = nil) {
        self.id = id
        self.kind = kind
        self.start = start
        self.duration = duration
        self.confidence = confidence
        self.clipFile = clipFile
    }
}

/// When the smart alarm may wake you.
public struct WakeWindow: Codable, Sendable, Hashable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = min(start, end)
        self.end = end
    }

    /// The next window ending at `wakeBy` (minutes after midnight), `length` minutes long.
    /// A wake time less than an hour away counts as tomorrow's.
    public static func next(wakeBy: Int, length: Int, after now: Date, calendar: Calendar) -> WakeWindow {
        let hour = (wakeBy / 60) % 24, minute = wakeBy % 60
        var end = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        while end <= now.addingTimeInterval(3600) {
            end = calendar.date(byAdding: .day, value: 1, to: end) ?? end.addingTimeInterval(86_400)
        }
        return WakeWindow(start: end.addingTimeInterval(-Double(max(0, length)) * 60), end: end)
    }
}

public enum WakeReason: String, Codable, Sendable {
    /// A light, restless moment inside the window.
    case smart
    /// Nothing light came up, so the end of the window.
    case windowEnd
}

public struct NightSession: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var start: Date
    /// When tracking ended. nil while running, or for a night iOS cut short (see `endedEarly`).
    public var end: Date?
    public var wakeWindow: WakeWindow?
    /// The classifier listened for snoring, sleep talk and coughs.
    public var soundDetection: Bool
    /// Short clips of detected sounds were kept on this iPhone.
    public var keepClips: Bool
    /// False when the microphone was not allowed: movement only, and only while FORM stayed open.
    public var microphone: Bool
    public var minutes: [NightMinute]
    public var events: [NightEvent]
    public var wokeBy: WakeReason?
    public var wokeAt: Date?
    /// Times a call or another app paused the microphone.
    public var interruptions: Int
    /// Tracking stopped without "Hold to end" (iOS closed the app); the end is the last minute.
    public var endedEarly: Bool
    public var savedToHealth: Bool
    /// The system alarm (AlarmKit) scheduled as a backstop for the end of the window.
    public var systemAlarmID: UUID?
    /// How you felt on waking, from the sleep diary in the morning report. nil until answered.
    public var mood: WakeMood?
    /// When the phone was unlocked or picked up during the night. nil in older nights.
    public var phoneUses: [NightPhoneUse]?
    /// What happened before bed, from the sleep diary. nil until answered.
    public var tags: [BedtimeTag]?

    public init(id: UUID = UUID(), start: Date, wakeWindow: WakeWindow? = nil, soundDetection: Bool = true,
                keepClips: Bool = false, microphone: Bool = true) {
        self.id = id
        self.start = start
        self.end = nil
        self.wakeWindow = wakeWindow
        self.soundDetection = soundDetection
        self.keepClips = keepClips
        self.microphone = microphone
        self.minutes = []
        self.events = []
        self.wokeBy = nil
        self.wokeAt = nil
        self.interruptions = 0
        self.endedEarly = false
        self.savedToHealth = false
        self.systemAlarmID = nil
    }

    /// Where the recording stopped: the end, or the last recorded minute for a night cut short.
    public var recordedEnd: Date {
        end ?? start.addingTimeInterval(Double((minutes.map(\.index).max() ?? -1) + 1) * 60)
    }

    public var duration: TimeInterval { max(0, recordedEnd.timeIntervalSince(start)) }

    /// Start of minute `index`.
    public func date(ofMinute index: Int) -> Date { start.addingTimeInterval(Double(index) * 60) }
}

public enum NightStage: Int, Codable, Sendable, CaseIterable, Comparable {
    case awake, light, deep
    /// From sleep cycle timing on a still, settled phone. A phone can't measure REM.
    case rem

    public var title: String {
        switch self {
        case .awake: "Awake"
        case .light: "Light"
        case .deep: "Deep"
        case .rem: "REM"
        }
    }

    public static func < (a: NightStage, b: NightStage) -> Bool { a.rawValue < b.rawValue }
}

public struct NightEpoch: Sendable, Hashable, Identifiable {
    public var start: Date
    public var end: Date
    public var stage: NightStage
    public var id: Date { start }

    public init(start: Date, end: Date, stage: NightStage) {
        self.start = start
        self.end = end
        self.stage = stage
    }

    public var seconds: Double { max(0, end.timeIntervalSince(start)) }
}

public struct NightSummary: Sendable, Hashable {
    public var asleepSeconds: Double
    /// Awake after first falling asleep.
    public var awakeSeconds: Double
    public var inBedSeconds: Double
    public var lightSeconds: Double
    public var deepSeconds: Double
    public var fellAsleep: Date?
    public var wokeUp: Date?
    /// From starting the night to falling asleep. nil when no sleep was found.
    public var latencySeconds: Double?
    public var snoringMinutes: Int
    public var talkCount: Int
    public var coughCount: Int
    /// The phone felt movement (it was on the mattress), so deep sleep could be told apart.
    public var motionAvailable: Bool
    /// Estimated from sleep cycle timing, only with motion data.
    public var remSeconds: Double = 0
    /// Separate snoring stretches heard.
    public var snoringEvents: Int = 0
    public var phoneUseCount: Int = 0
    public var phoneUseSeconds: Double = 0
}

/// The estimate. Stages come from `NightStager` (one minute at a time, rules documented there);
/// this type keeps the night-level pieces: the smart alarm signal, the summary, the timeline and
/// the sleep log entry. Smart alarm: inside the wake window, the first time the last 5 minutes
/// read restless or awake (movement or sound rising). Otherwise the end of the window.
/// It is an estimate from a phone, not a sleep lab, and the app always says so.
public enum NightEstimator {
    public static let epochMinutes = 5
    public static let restlessMovement = 0.02
    public static let awakeMovement = 0.15
    public static let loudDecibels = 10.0
    /// Classifier windows (about 2 a second) of snoring that make a snoring minute (about 2 s).
    public static let snoringWindowsPerMinute = 4
    /// The sleep log only takes nights with at least this much sleep.
    public static let minimumLoggedSleep: Double = 30 * 60

    /// Where FORM-tracked nights come from in the sleep log.
    public static var source: SleepSource { SleepSource(id: "form.night", name: "FORM night tracking") }

    public enum Signal: Sendable { case still, restless, awake }

    /// A phone on a nightstand sees almost no movement all night.
    public static func motionAvailable(_ minutes: [NightMinute]) -> Bool {
        let moves = minutes.compactMap(\.movement)
        return moves.count >= 10 && (moves.max() ?? 0) >= restlessMovement
    }

    /// Median loudness of the night: the room's quiet level.
    public static func baseline(_ minutes: [NightMinute]) -> Double? {
        let levels = minutes.compactMap(\.level).sorted()
        guard !levels.isEmpty else { return nil }
        return levels[levels.count / 2]
    }

    public static func signal<C: Collection>(_ minutes: C, baseline: Double?, motion: Bool) -> Signal where C.Element == NightMinute {
        func loud(_ m: NightMinute) -> Bool {
            guard let level = m.level, let baseline else { return false }
            return level - baseline >= loudDecibels
        }
        let loudMinutes = minutes.filter(loud).count
        if motion {
            if minutes.filter({ ($0.movement ?? 0) >= awakeMovement }).count >= 2 { return .awake }
        } else if loudMinutes >= 3 {
            return .awake
        }
        let moved = motion && minutes.contains { ($0.movement ?? 0) >= restlessMovement }
        let vocal = minutes.contains { $0.talking > 0 || $0.coughing > 0 }
        return moved || vocal || loudMinutes > 0 ? .restless : .still
    }

    /// One epoch per recorded minute (see `NightStager`).
    public static func epochs(_ session: NightSession) -> [NightEpoch] {
        NightStager.stages(session).map {
            NightEpoch(start: session.date(ofMinute: $0.index), end: session.date(ofMinute: $0.index + 1), stage: $0.stage)
        }
    }

    /// Smart alarm decision for the minute that just ended: `.smart` at the first lighter moment
    /// inside the window, `.windowEnd` once the window is over, nil to keep sleeping.
    public static func alarmMoment(_ session: NightSession, now: Date) -> WakeReason? {
        guard let window = session.wakeWindow, now >= window.start else { return nil }
        if now >= window.end { return .windowEnd }
        let inWindow = session.minutes.filter { session.date(ofMinute: $0.index) >= window.start }
        guard inWindow.count >= 2, let lastIndex = inWindow.map(\.index).max(),
              session.date(ofMinute: lastIndex + 1) >= now.addingTimeInterval(-180) else { return nil }
        let recent = inWindow.filter { $0.index > lastIndex - epochMinutes }
        let reading = signal(recent, baseline: baseline(session.minutes), motion: motionAvailable(session.minutes))
        return reading == .still ? nil : .smart
    }

    public static func summary(_ session: NightSession) -> NightSummary {
        let epochs = epochs(session)
        let firstAsleep = epochs.firstIndex { $0.stage != .awake }
        let lastAsleep = epochs.lastIndex { $0.stage != .awake }
        func seconds(_ stage: NightStage, from: Int? = nil) -> Double {
            epochs.indices.filter { i in epochs[i].stage == stage && i >= (from ?? 0) && i <= (lastAsleep ?? -1) }
                .map { epochs[$0].seconds }.reduce(0, +)
        }
        let light = seconds(.light), deep = seconds(.deep), rem = seconds(.rem)
        let fellAsleep = firstAsleep.map { epochs[$0].start }
        let uses = session.phoneUses ?? []
        return NightSummary(
            asleepSeconds: light + deep + rem,
            awakeSeconds: firstAsleep.map { seconds(.awake, from: $0) } ?? 0,
            inBedSeconds: session.duration,
            lightSeconds: light, deepSeconds: deep,
            fellAsleep: fellAsleep, wokeUp: lastAsleep.map { epochs[$0].end },
            latencySeconds: fellAsleep.map { max(0, $0.timeIntervalSince(session.start)) },
            snoringMinutes: session.minutes.filter { $0.snoring >= snoringWindowsPerMinute }.count,
            talkCount: session.events.filter { $0.kind == .talking }.count,
            coughCount: session.events.filter { $0.kind == .coughing }.count,
            motionAvailable: motionAvailable(session.minutes),
            remSeconds: rem,
            snoringEvents: session.events.filter { $0.kind == .snoring }.count,
            phoneUseCount: uses.count,
            phoneUseSeconds: uses.map { max(60, ($0.end ?? session.recordedEnd).timeIntervalSince($0.start)) }.reduce(0, +))
    }

    /// Asleep stretches of the estimate, for saving to Apple Health.
    public static func asleepIntervals(_ session: NightSession) -> [DateInterval] {
        SleepAnalysis.merge(epochs(session).filter { $0.stage != .awake }.map { DateInterval(start: $0.start, end: $0.end) })
    }

    /// Chart segments: neighbouring epochs of the same stage merged. Gaps stay gaps.
    public static func timeline(_ session: NightSession) -> [NightEpoch] {
        var result: [NightEpoch] = []
        for epoch in epochs(session) {
            if let last = result.last, last.stage == epoch.stage, epoch.start <= last.end.addingTimeInterval(1) {
                result[result.count - 1].end = max(last.end, epoch.end)
            } else {
                result.append(epoch)
            }
        }
        return result
    }

    /// The night for the sleep log (an estimate), or nil when too little sleep was found.
    public static func sleepNight(_ session: NightSession, calendar: Calendar) -> SleepNight? {
        let s = summary(session)
        guard s.asleepSeconds >= minimumLoggedSleep, let fell = s.fellAsleep, let woke = s.wokeUp else { return nil }
        return SleepNight(night: SleepAnalysis.nightKey(for: session.start, calendar: calendar), source: source,
                          asleepSeconds: s.asleepSeconds, inBedSeconds: s.inBedSeconds, awakeSeconds: s.awakeSeconds,
                          bedtime: fell, wakeTime: woke)
    }
}

/// A simple score out of 100, with every point explained. An estimate, never a medical measure.
/// - Time asleep, 50: the share of a 7 hour goal.
/// - Fell asleep, 15: full within 20 minutes, none after an hour, a straight line between.
/// - Settled, 20: full with up to 10 minutes awake after falling asleep, none at an hour or more.
/// - Time in bed asleep, 15: full at 90 % or more, none at 70 % or less.
public struct NightScore: Sendable, Hashable {
    public struct Part: Sendable, Hashable, Identifiable {
        public var title: String
        public var points: Int
        public var maximum: Int
        public var detail: String
        public var id: String { title }
    }

    public var value: Int
    public var parts: [Part]

    public static let explanation = "A simple score from time asleep, how fast you fell asleep, how settled the night was and how much of your time in bed was sleep. Estimated from movement and sound, not a medical measure."

    /// nil for a night under an hour, too short to score.
    public static func make(_ s: NightSummary, goalSeconds: Double = 7 * 3600) -> NightScore? {
        guard s.inBedSeconds >= 3600 else { return nil }
        func ramp(_ value: Double, full: Double, zero: Double) -> Double {
            guard full != zero else { return value <= full ? 1 : 0 }
            return min(1, max(0, (value - zero) / (full - zero)))
        }
        let duration = min(1, s.asleepSeconds / max(goalSeconds, 1))
        let latencyMinutes = s.latencySeconds.map { $0 / 60 }
        let onset = latencyMinutes.map { ramp($0, full: 20, zero: 60) } ?? 0
        let settled = s.latencySeconds == nil ? 0 : ramp(s.awakeSeconds / 60, full: 10, zero: 60)
        let efficiency = s.inBedSeconds > 0 ? s.asleepSeconds / s.inBedSeconds : 0
        let share = ramp(efficiency, full: 0.9, zero: 0.7)

        let parts = [
            Part(title: "Time asleep", points: Int((duration * 50).rounded()), maximum: 50,
                 detail: "\(SleepAnalysis.durationText(s.asleepSeconds)) of a \(SleepAnalysis.durationText(goalSeconds)) goal"),
            Part(title: "Fell asleep", points: Int((onset * 15).rounded()), maximum: 15,
                 detail: latencyMinutes.map { "In \(Int($0.rounded())) min" } ?? "No sleep found"),
            Part(title: "Settled", points: Int((settled * 20).rounded()), maximum: 20,
                 detail: "\(Int((s.awakeSeconds / 60).rounded())) min awake after falling asleep"),
            Part(title: "Time in bed asleep", points: Int((share * 15).rounded()), maximum: 15,
                 detail: "\(Int((efficiency * 100).rounded()))% of your time in bed"),
        ]
        return NightScore(value: parts.map(\.points).reduce(0, +), parts: parts)
    }
}

/// This night against the nights before it in the sleep log (any source, one per night).
public struct NightComparison: Sendable, Equatable {
    /// Nights in the 7 before this one that have sleep.
    public var nights: Int
    /// Positive when this bedtime was later than the average.
    public var bedtimeShiftMinutes: Double?
    /// Positive when this night had more sleep than the average.
    public var asleepChangeSeconds: Double?

    /// Below this many earlier nights there is nothing fair to compare with.
    public static let minimumNights = 3

    public static func make(bedtime: Date, asleepSeconds: Double, previous: [SleepNight], calendar: Calendar) -> NightComparison {
        let key = SleepAnalysis.nightKey(for: bedtime, calendar: calendar)
        let earliest = calendar.date(byAdding: .day, value: -7, to: key) ?? key.addingTimeInterval(-7 * 86_400)
        let week = previous.filter { $0.night < key && $0.night >= earliest && $0.asleepSeconds != nil }
        guard week.count >= minimumNights else { return NightComparison(nights: week.count) }
        func afterNoon(_ date: Date, night: Date) -> Double { date.timeIntervalSince(night.addingTimeInterval(-12 * 3600)) / 60 }
        let bedtimes = week.compactMap { n in n.bedtime.map { afterNoon($0, night: n.night) } }
        let asleep = week.compactMap(\.asleepSeconds)
        let shift = bedtimes.count >= minimumNights
            ? afterNoon(bedtime, night: key) - bedtimes.reduce(0, +) / Double(bedtimes.count) : nil
        return NightComparison(nights: week.count, bedtimeShiftMinutes: shift,
                               asleepChangeSeconds: asleepSeconds - asleep.reduce(0, +) / Double(asleep.count))
    }

    public init(nights: Int, bedtimeShiftMinutes: Double? = nil, asleepChangeSeconds: Double? = nil) {
        self.nights = nights
        self.bedtimeShiftMinutes = bedtimeShiftMinutes
        self.asleepChangeSeconds = asleepChangeSeconds
    }

    /// Plain lines for the morning report. Empty below `minimumNights`.
    public var lines: [String] {
        var lines: [String] = []
        if let shift = bedtimeShiftMinutes {
            let amount = SleepAnalysis.durationText(abs(shift) * 60)
            lines.append(abs(shift) < 15 ? "Asleep close to your usual time."
                                         : "Asleep \(amount) \(shift > 0 ? "later" : "earlier") than your usual.")
        }
        if let change = asleepChangeSeconds {
            let amount = SleepAnalysis.durationText(abs(change))
            lines.append(abs(change) < 15 * 60 ? "About as much sleep as your 7-night average."
                                               : "\(amount) \(change > 0 ? "more" : "less") sleep than your 7-night average.")
        }
        return lines
    }
}
