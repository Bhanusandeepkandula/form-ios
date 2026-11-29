import Foundation

// Overnight tracking with the iPhone: what one night records, and the documented heuristic that
// turns movement and sound into an estimated timeline. Foundation only, so it runs anywhere.

/// Sounds the built-in SoundAnalysis classifier spots that are worth keeping.
enum NightSound: String, Codable, Sendable, CaseIterable, Identifiable {
    case snoring, talking, coughing
    var id: String { rawValue }

    var title: String {
        switch self {
        case .snoring: "Snoring"
        case .talking: "Sleep talk"
        case .coughing: "Cough"
        }
    }

    var symbol: String {
        switch self {
        case .snoring: "zzz"
        case .talking: "quote.bubble.fill"
        case .coughing: "lungs.fill"
        }
    }

    /// Label in Apple's built-in sound classifier (`SNClassifierIdentifier.version1`).
    var classifierLabel: String {
        switch self {
        case .snoring: "snoring"
        case .talking: "speech"
        case .coughing: "cough"
        }
    }

    /// Confidence a classifier window needs to count.
    var minimumConfidence: Double {
        switch self {
        case .snoring: 0.6
        case .talking: 0.7
        case .coughing: 0.6
        }
    }

    /// Windows in a row (about half a second apart) before it counts as an event, so one stray
    /// window from a passing car never becomes a clip.
    var requiredHits: Int {
        switch self {
        case .snoring: 3
        case .talking: 2
        case .coughing: 1
        }
    }
}

/// One minute of the night. `index` counts minutes from the start of the session.
struct NightMinute: Codable, Sendable, Hashable {
    var index: Int
    /// Average loudness, dBFS. nil while the microphone was interrupted.
    var level: Double?
    var peak: Double?
    /// Share of accelerometer samples (10 a second) that moved more than 0.01 g, 0...1.
    /// nil without motion data.
    var movement: Double?
    /// Classifier windows that heard each sound this minute.
    var snoring = 0
    var talking = 0
    var coughing = 0

    func count(_ sound: NightSound) -> Int {
        switch sound {
        case .snoring: snoring
        case .talking: talking
        case .coughing: coughing
        }
    }
}

/// A detected sound, with its short clip when one was kept.
struct NightEvent: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var kind: NightSound
    var start: Date
    var duration: TimeInterval
    var confidence: Double
    /// File name in the clips folder (AAC, about 10 s). nil when no clip was kept or it expired.
    var clipFile: String?
}

struct WakeWindow: Codable, Sendable, Hashable {
    var start: Date
    var end: Date

    /// The next window ending at `wakeBy` (minutes after midnight), `length` minutes long.
    /// A wake time less than an hour away counts as tomorrow's.
    static func next(wakeBy: Int, length: Int, after now: Date, calendar: Calendar) -> WakeWindow {
        let hour = wakeBy / 60, minute = wakeBy % 60
        var end = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        while end <= now.addingTimeInterval(3600) {
            end = calendar.date(byAdding: .day, value: 1, to: end) ?? end.addingTimeInterval(86_400)
        }
        return WakeWindow(start: end.addingTimeInterval(-Double(length) * 60), end: end)
    }
}

enum WakeReason: String, Codable, Sendable {
    /// A light, restless moment inside the window.
    case smart
    /// Nothing light came up, so the end of the window.
    case windowEnd
}

/// Sleep stages another app or Apple Watch measured for the same night (from Apple Health).
struct NightMeasuredSpan: Codable, Sendable, Hashable {
    enum Stage: String, Codable, Sendable { case awake, rem, core, deep, asleep }
    var start: Date
    var end: Date
    var stage: Stage
    var sourceName: String
}

struct NightSession: Codable, Sendable, Hashable, Identifiable {
    var id = UUID()
    var start: Date
    var end: Date?
    var wakeWindow: WakeWindow?
    var keepClips: Bool
    var saveToHealth: Bool
    var minutes: [NightMinute] = []
    var events: [NightEvent] = []
    var wokeBy: WakeReason?
    var wokeAt: Date?
    /// Times a call or another app paused the microphone.
    var interruptions = 0
    /// Stages measured by another source for this night; preferred over the estimate when present.
    var measured: [NightMeasuredSpan]?
    var savedToHealth = false

    /// Where the recording stopped: the end, or the last recorded minute for a night cut short.
    var recordedEnd: Date {
        end ?? start.addingTimeInterval(Double((minutes.map(\.index).max() ?? -1) + 1) * 60)
    }

    var duration: TimeInterval { recordedEnd.timeIntervalSince(start) }
}

enum NightStage: Int, Codable, Sendable, CaseIterable, Comparable {
    case awake, light, deep

    var title: String {
        switch self {
        case .awake: "Awake"
        case .light: "Light"
        case .deep: "Deep"
        }
    }

    static func < (a: NightStage, b: NightStage) -> Bool { a.rawValue < b.rawValue }
}

struct NightEpoch: Sendable, Hashable, Identifiable {
    var start: Date
    var end: Date
    var stage: NightStage
    var id: Date { start }
}

/// A stretch of one stage for the timeline chart. `order` puts lanes top to bottom.
struct NightTimelineSegment: Sendable, Hashable, Identifiable {
    var start: Date
    var end: Date
    var lane: String
    var order: Int
    var isAwake: Bool
    var id: String { "\(lane)|\(start.timeIntervalSince1970)" }
}

struct NightSummary: Sendable, Hashable {
    var asleepSeconds: Double
    var awakeSeconds: Double
    var inBedSeconds: Double
    var fellAsleep: Date?
    var wokeUp: Date?
    var snoringMinutes: Int
    var talkCount: Int
    var coughCount: Int
    var motionAvailable: Bool
    /// True when the numbers come from measured stages (Apple Watch or another app).
    var isMeasured: Bool
    var measuredSource: String?
}

/// The estimate, in plain rules (documented so anyone can check them):
/// 1. Each minute keeps the share of accelerometer samples that moved (phone on the mattress),
///    the average loudness and how many classifier windows heard snoring, talking or coughing.
/// 2. Minutes are grouped into 5 minute epochs. An epoch is a "signal" of:
///    - awake: 2 or more minutes moving at least 15 % of the time (about 9 s of movement), or,
///      without motion data, 3 or more minutes 10 dB above the night's median loudness;
///    - restless: any minute moving at least 2 % of the time (about 1 s), any talking or
///      coughing, or any minute 10 dB above the median;
///    - still: none of that. Snoring alone does not make an epoch restless.
/// 3. Awake signals are awake. Restless epochs are light. Still epochs are light until the
///    phone has been still for 15 minutes (3 still epochs in a row), then deep.
///    Without motion data deep sleep cannot be told apart, so still epochs stay light.
/// 4. Smart alarm: inside the wake window, the first time the last 5 minutes read restless or
///    awake. Otherwise the end of the window.
/// It is an estimate from a phone, not a sleep lab, and the app always says so.
enum NightEstimator {
    static let epochMinutes = 5
    static let restlessMovement = 0.02
    static let awakeMovement = 0.15
    static let loudDecibels = 10.0
    static let stillEpochsBeforeDeep = 3
    /// Classifier windows (about 2 a second) of snoring that make a snoring minute (about 5 s).
    static let snoringWindowsPerMinute = 10

    enum Signal: Sendable { case still, restless, awake }

    /// A phone on a nightstand sees almost no movement all night.
    static func motionAvailable(_ minutes: [NightMinute]) -> Bool {
        let moves = minutes.compactMap(\.movement)
        return moves.count >= 10 && (moves.max() ?? 0) >= restlessMovement
    }

    /// Median loudness of the night: the room's quiet level.
    static func baseline(_ minutes: [NightMinute]) -> Double? {
        let levels = minutes.compactMap(\.level).sorted()
        guard !levels.isEmpty else { return nil }
        return levels[levels.count / 2]
    }

    static func signal<C: Collection>(_ minutes: C, baseline: Double?, motion: Bool) -> Signal where C.Element == NightMinute {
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

    static func epochs(_ session: NightSession) -> [NightEpoch] {
        let motion = motionAvailable(session.minutes)
        let base = baseline(session.minutes)
        let groups = Dictionary(grouping: session.minutes) { $0.index / epochMinutes }
        var result: [NightEpoch] = []
        var stillRun = 0
        var previous: Int?
        for key in groups.keys.sorted() {
            let minutes = (groups[key] ?? []).sorted { $0.index < $1.index }
            guard let last = minutes.last else { continue }
            // A gap (microphone interrupted) restarts the stillness count.
            if let previous, key != previous + 1 { stillRun = 0 }
            previous = key
            let stage: NightStage
            switch signal(minutes, baseline: base, motion: motion) {
            case .awake: stillRun = 0; stage = .awake
            case .restless: stillRun = 0; stage = .light
            case .still:
                stillRun += 1
                stage = motion && stillRun > stillEpochsBeforeDeep ? .deep : .light
            }
            let start = session.start.addingTimeInterval(Double(key * epochMinutes) * 60)
            let end = session.start.addingTimeInterval(Double(last.index + 1) * 60)
            result.append(NightEpoch(start: start, end: end, stage: stage))
        }
        return result
    }

    /// Smart alarm decision for the minute that just ended.
    static func shouldWake(_ session: NightSession, now: Date) -> Bool {
        guard let window = session.wakeWindow, now >= window.start else { return false }
        if now >= window.end { return true }
        guard let lastIndex = session.minutes.map(\.index).max() else { return false }
        let recent = session.minutes.filter { $0.index > lastIndex - epochMinutes }
        return signal(recent, baseline: baseline(session.minutes), motion: motionAvailable(session.minutes)) != .still
    }

    static func summary(_ session: NightSession) -> NightSummary {
        let snoring = session.minutes.filter { $0.snoring >= snoringWindowsPerMinute }.count
        let talk = session.events.filter { $0.kind == .talking }.count
        let cough = session.events.filter { $0.kind == .coughing }.count
        let motion = motionAvailable(session.minutes)

        if let measured = session.measured, !measured.isEmpty {
            func total(_ spans: [NightMeasuredSpan]) -> Double {
                merge(spans.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }).map(\.duration).reduce(0, +)
            }
            let asleep = measured.filter { $0.stage != .awake }
            let merged = merge(asleep.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) })
            return NightSummary(asleepSeconds: total(asleep), awakeSeconds: total(measured.filter { $0.stage == .awake }),
                                inBedSeconds: session.duration, fellAsleep: merged.first?.start, wokeUp: merged.last?.end,
                                snoringMinutes: snoring, talkCount: talk, coughCount: cough, motionAvailable: motion,
                                isMeasured: true, measuredSource: measured.first?.sourceName)
        }

        let epochs = epochs(session)
        let asleep = epochs.filter { $0.stage != .awake }
        func seconds(_ list: [NightEpoch]) -> Double { list.map { $0.end.timeIntervalSince($0.start) }.reduce(0, +) }
        return NightSummary(asleepSeconds: seconds(asleep), awakeSeconds: seconds(epochs.filter { $0.stage == .awake }),
                            inBedSeconds: session.duration, fellAsleep: asleep.first?.start, wokeUp: asleep.last?.end,
                            snoringMinutes: snoring, talkCount: talk, coughCount: cough, motionAvailable: motion,
                            isMeasured: false, measuredSource: nil)
    }

    /// Asleep stretches of the estimate, for saving to Apple Health.
    static func asleepIntervals(_ session: NightSession) -> [DateInterval] {
        merge(epochs(session).filter { $0.stage != .awake }.map { DateInterval(start: $0.start, end: $0.end) })
    }

    /// Chart segments: measured stages when present, else the estimate. Neighbours merge.
    static func timeline(_ session: NightSession) -> [NightTimelineSegment] {
        var raw: [NightTimelineSegment]
        if let measured = session.measured, !measured.isEmpty {
            raw = measured.sorted { $0.start < $1.start }.map { span in
                let (lane, order): (String, Int) = switch span.stage {
                case .awake: ("Awake", 0)
                case .rem: ("REM", 1)
                case .core: ("Core", 2)
                case .asleep: ("Asleep", 2)
                case .deep: ("Deep", 3)
                }
                return NightTimelineSegment(start: span.start, end: span.end, lane: lane, order: order, isAwake: span.stage == .awake)
            }
        } else {
            raw = epochs(session).map {
                NightTimelineSegment(start: $0.start, end: $0.end, lane: $0.stage.title, order: $0.stage.rawValue, isAwake: $0.stage == .awake)
            }
        }
        var result: [NightTimelineSegment] = []
        for segment in raw {
            if let last = result.last, last.lane == segment.lane, segment.start <= last.end.addingTimeInterval(1) {
                result[result.count - 1].end = max(last.end, segment.end)
            } else {
                result.append(segment)
            }
        }
        return result
    }

    /// One short line for the morning report.
    static func insight(_ session: NightSession, summary: NightSummary, calendar: Calendar = .current) -> String {
        let goal = 7.0 * 3600
        if session.wokeBy == .smart, let woke = session.wokeAt {
            return "Woken at \(woke.formatted(date: .omitted, time: .shortened)), in a light moment rather than deep sleep."
        }
        if summary.snoringMinutes >= 30 {
            return "Snoring showed up for \(summary.snoringMinutes) minutes. Sleeping on your side often quiets it."
        }
        if summary.asleepSeconds >= goal {
            return "Seven hours or more. Your body noticed, even if you didn't."
        }
        if summary.asleepSeconds <= 0 { return "Not much sleep to show. Tonight is a fresh start." }
        let short = Int(((goal - summary.asleepSeconds) / 60).rounded())
        let gap = short < 60 ? "\(short) minutes" : "\(short / 60)h \(short % 60)m"
        return "\(gap) short of 7 hours. Lights out a little earlier would close the gap."
    }

    static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }
}
