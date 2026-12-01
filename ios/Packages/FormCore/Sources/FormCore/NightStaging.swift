import Foundation

/// One minute of the estimated hypnogram.
public struct NightStagedMinute: Sendable, Hashable {
    public var index: Int
    public var stage: NightStage

    public init(index: Int, stage: NightStage) {
        self.index = index
        self.stage = stage
    }
}

/// Per-minute sleep stages from a phone on the bed. An estimate, never a sleep lab measure.
///
/// The rules, in order (so anyone can check them):
/// 1. Activity. Each minute's movement is the share of 0.1 s accelerometer samples that moved,
///    a "time above threshold" activity count. As in Cole-Kripke (Cole et al., Sleep 1992), each
///    minute is scored from a weighted window of the 4 minutes before it, itself and the 2 after,
///    with their weights 404, 598, 326, 441, 1408, 508, 350 (normalised to sum to 1). A score of
///    `wakeScore` or more, or one minute moving 30 % of the time, is awake.
///    Without motion data (phone on a nightstand), a minute is awake when it and a neighbour are
///    10 dB over the night's quiet level.
/// 2. Phone use (unlocked or picked up) is always awake. Snoring is asleep unless the phone
///    moved a lot or was in use.
/// 3. Falling asleep is the first 10 still minutes in a row (moving under 2 % of the minute, no
///    talk, no cough, no loud noise). Everything before is awake.
/// 4. Webster-style rescoring: an asleep stretch of 2 minutes or less between awake minutes is awake.
/// 5. Depth, only with motion data. A sleep cycle clock starts at falling asleep and starts over
///    after 5 or more minutes awake. Cycles are taken as 90 minutes. Deep needs 10 still minutes
///    in a row first, and only falls in the first part of a cycle: the first half of cycle 1,
///    less each cycle after (deep sleep is front-loaded in the night). REM is an estimate from
///    timing alone: the end of each cycle, longer later in the night, never in the first hour,
///    never while snoring. Everything else asleep is light.
public enum NightStager {
    /// Cole-Kripke weights for minutes -4 to +2.
    public static let weights: [Double] = [404, 598, 326, 441, 1408, 508, 350]
    public static let wakeScore = 0.06
    public static let bigMovement = 0.3
    public static let onsetMinutes = 10
    public static let stillBeforeDeep = 10
    public static let cycleMinutes = 90
    public static let remNotBefore = 60
    public static let cycleResetAwake = 5
    /// Share of each cycle (1, 2, 3, 4 and later) that may be deep, from its start.
    public static let deepShare: [Double] = [0.5, 0.4, 0.25, 0.1]
    /// Share of each cycle that reads as REM, at its end.
    public static let remShare: [Double] = [0.12, 0.22, 0.3, 0.35]

    /// Weighted activity around minute `index`. Missing minutes are left out of the weights.
    public static func activityScore(_ byIndex: [Int: NightMinute], at index: Int) -> Double {
        let total = weights.reduce(0, +)
        var sum = 0.0, used = 0.0
        for (k, w) in weights.enumerated() {
            guard let m = byIndex[index + k - 4], let moved = m.movement else { continue }
            sum += w * moved
            used += w
        }
        // Renormalised only when most of the window is there, so an edge minute doesn't swing.
        return used >= total / 2 ? sum / used : sum / total
    }

    static func isStill(_ m: NightMinute, motion: Bool) -> Bool {
        (!motion || (m.movement ?? 0) < NightEstimator.restlessMovement) && m.talking == 0 && m.coughing == 0
    }

    /// Minute indexes covered by phone use.
    public static func usageMinutes(_ session: NightSession) -> Set<Int> {
        var set: Set<Int> = []
        for use in session.phoneUses ?? [] {
            let end = use.end ?? session.recordedEnd
            let from = Int((use.start.timeIntervalSince(session.start) / 60).rounded(.down))
            let to = Int((end.timeIntervalSince(session.start) / 60).rounded(.up))
            for i in max(0, from)..<max(max(0, from) + 1, to) { set.insert(i) }
        }
        return set
    }

    public static func stages(_ session: NightSession) -> [NightStagedMinute] {
        var byIndex: [Int: NightMinute] = [:]
        for m in session.minutes { byIndex[m.index] = m }
        let indexes = byIndex.keys.sorted()
        guard !indexes.isEmpty else { return [] }
        let motion = NightEstimator.motionAvailable(session.minutes)
        let base = NightEstimator.baseline(session.minutes)
        let usage = usageMinutes(session)

        func loud(_ i: Int) -> Bool {
            guard let level = byIndex[i]?.level, let base else { return false }
            return level - base >= NightEstimator.loudDecibels
        }
        func snoring(_ m: NightMinute) -> Bool { m.snoring >= NightEstimator.snoringWindowsPerMinute }

        var score: [Int: Double] = [:]
        var wake: [Int: Bool] = [:]
        var still: [Int: Bool] = [:]
        for i in indexes {
            guard let m = byIndex[i] else { continue }
            let s = motion ? activityScore(byIndex, at: i) : 0
            score[i] = s
            let big = (m.movement ?? 0) >= bigMovement
            var w = motion ? (s >= wakeScore || big) : (loud(i) && (loud(i - 1) || loud(i + 1)))
            if snoring(m), !big { w = false }
            if usage.contains(i) { w = true }
            wake[i] = w
            still[i] = !w && isStill(m, motion: motion) && !loud(i)
        }

        // 3. Falling asleep: the first run of still minutes, with no gap.
        var onset: Int?
        var run = 0
        var previous: Int?
        for i in indexes {
            if let previous, i != previous + 1 { run = 0 }
            previous = i
            run = still[i] == true ? run + 1 : 0
            if run >= onsetMinutes { onset = i - onsetMinutes + 1; break }
        }
        guard let onset else { return indexes.map { NightStagedMinute(index: $0, stage: .awake) } }

        var asleep: [Int: Bool] = [:]
        for i in indexes { asleep[i] = i >= onset && wake[i] != true }

        // 4. Short sleep stretches between wake are wake.
        var k = 0
        while k < indexes.count {
            guard asleep[indexes[k]] == true else { k += 1; continue }
            var end = k
            while end + 1 < indexes.count, asleep[indexes[end + 1]] == true, indexes[end + 1] == indexes[end] + 1 { end += 1 }
            let before = k > 0 && indexes[k - 1] == indexes[k] - 1 && asleep[indexes[k - 1]] == false && indexes[k - 1] >= onset
            let after = end + 1 < indexes.count && indexes[end + 1] == indexes[end] + 1 && asleep[indexes[end + 1]] == false
            if before, after, end - k + 1 <= 2 {
                for j in k...end { asleep[indexes[j]] = false }
            }
            k = end + 1
        }

        // 5. Depth.
        var result: [NightStagedMinute] = []
        var anchor = onset
        var awakeRun = 0
        var stillRun = 0
        previous = nil
        for i in indexes {
            if let previous, i != previous + 1 { stillRun = 0 }
            previous = i
            guard let m = byIndex[i], asleep[i] == true else {
                if i >= onset { awakeRun += 1 }
                stillRun = 0
                result.append(NightStagedMinute(index: i, stage: .awake))
                continue
            }
            if awakeRun >= cycleResetAwake { anchor = i }
            awakeRun = 0
            let s = score[i] ?? 0
            stillRun = motion && isStill(m, motion: true) && !loud(i) ? stillRun + 1 : 0
            var stage = NightStage.light
            if motion {
                let t = i - anchor
                let cycle = min(t / cycleMinutes, deepShare.count - 1)
                let phase = Double(t % cycleMinutes) / Double(cycleMinutes)
                if stillRun > stillBeforeDeep, phase < deepShare[cycle] {
                    stage = .deep
                } else if i - onset >= remNotBefore, phase >= 1 - remShare[cycle], !snoring(m), s < wakeScore {
                    stage = .rem
                }
            }
            result.append(NightStagedMinute(index: i, stage: stage))
        }
        return result
    }
}
