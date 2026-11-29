import Foundation

// Program generator (brief §11). Deterministic: the same inputs always give the same week.
// Not cleared means walking and gentle mobility only. Strength starts at 1–2 light sets and
// builds over months 1 to 3 toward 2–3 strength sessions and 150 active minutes a week.

public enum TrainingExperience: String, Codable, Sendable, CaseIterable {
    /// Never trained, or not for years.
    case new
    /// Trained before and coming back.
    case returning
    /// Trains regularly now.
    case experienced

    public var title: String {
        switch self {
        case .new: "New to training"
        case .returning: "Coming back to it"
        case .experienced: "Train regularly"
        }
    }
}

/// Monday-first weekday. `rawValue` 1 = Monday … 7 = Sunday.
public enum TrainingWeekday: Int, Codable, Sendable, CaseIterable, Comparable, Identifiable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    public var id: Int { rawValue }

    /// From `Calendar.component(.weekday, …)`, where 1 = Sunday.
    public init(calendarWeekday: Int) {
        let raw = ((calendarWeekday + 5) % 7) + 1
        self = TrainingWeekday(rawValue: raw) ?? .monday
    }

    public init(date: Date, calendar: Calendar) {
        self.init(calendarWeekday: calendar.component(.weekday, from: date))
    }

    public var short: String {
        switch self {
        case .monday: "Mon"
        case .tuesday: "Tue"
        case .wednesday: "Wed"
        case .thursday: "Thu"
        case .friday: "Fri"
        case .saturday: "Sat"
        case .sunday: "Sun"
        }
    }

    public var title: String {
        switch self {
        case .monday: "Monday"
        case .tuesday: "Tuesday"
        case .wednesday: "Wednesday"
        case .thursday: "Thursday"
        case .friday: "Friday"
        case .saturday: "Saturday"
        case .sunday: "Sunday"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum SessionFocus: String, Codable, Sendable, CaseIterable {
    case upper, lower, fullBody, easyCardio, walk, recovery, rest

    public var isStrength: Bool { self == .upper || self == .lower || self == .fullBody }
    public var isCardio: Bool { self == .easyCardio || self == .walk }

    public var title: String {
        switch self {
        case .upper: "Upper body"
        case .lower: "Lower body"
        case .fullBody: "Full body"
        case .easyCardio: "Easy cardio"
        case .walk: "Easy walk"
        case .recovery: "Recovery and mobility"
        case .rest: "Rest"
        }
    }

    public var symbol: String {
        switch self {
        case .upper, .lower, .fullBody: "figure.strengthtraining.traditional"
        case .easyCardio: "figure.indoor.cycle"
        case .walk: "figure.walk"
        case .recovery: "figure.flexibility"
        case .rest: "bed.double"
        }
    }
}

public enum TrainingPhase: String, Codable, Sendable {
    /// Month 1: habits and baseline.
    case foundation
    /// Months 2–3: build volume and mobility.
    case build
    /// Month 4 on: strength and sustainable progress.
    case progress

    public static func forWeek(_ index: Int) -> TrainingPhase {
        switch index {
        case ..<4: .foundation
        case ..<12: .build
        default: .progress
        }
    }

    public var title: String {
        switch self {
        case .foundation: "Building the habit"
        case .build: "Building volume"
        case .progress: "Getting stronger"
        }
    }
}

public enum SessionIntensity: String, Codable, Sendable {
    case gentle, light, moderate
}

public enum PlannedSessionStatus: String, Codable, Sendable {
    case planned
    /// Missed and dropped. Nothing is added to make up for it.
    case missed
    /// Moved from another day after a missed session.
    case moved
}

public struct PlannedExercise: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(order)-\(exerciseID)" }
    public var exerciseID: String
    public var order: Int
    public var sets: Int
    public var repsLow: Int?
    public var repsHigh: Int?
    public var durationSeconds: Int?
    public var restSeconds: Int
    /// Suggested load from the progression rules. nil means "pick a comfortable start".
    public var targetLoadKg: Double?
    /// Body weight is near or above typical equipment ratings: check the label first.
    public var checkWeightLimit: Bool

    public init(exerciseID: String, order: Int, sets: Int, repsLow: Int?, repsHigh: Int?, durationSeconds: Int?,
                restSeconds: Int, targetLoadKg: Double? = nil, checkWeightLimit: Bool = false) {
        self.exerciseID = exerciseID; self.order = order; self.sets = sets; self.repsLow = repsLow
        self.repsHigh = repsHigh; self.durationSeconds = durationSeconds; self.restSeconds = restSeconds
        self.targetLoadKg = targetLoadKg; self.checkWeightLimit = checkWeightLimit
    }

    public var exercise: Exercise? { ExerciseLibrary.exercise(exerciseID) }

    public var prescription: ExercisePrescription {
        ExercisePrescription(sets: sets, repsLow: repsLow, repsHigh: repsHigh, durationSeconds: durationSeconds, restSeconds: restSeconds)
    }
}

public struct PlannedSession: Codable, Sendable, Hashable, Identifiable {
    /// Stable within a program: "w3-2" is week 3, Tuesday.
    public var id: String
    public var weekIndex: Int
    public var weekday: TrainingWeekday
    public var focus: SessionFocus
    public var minutes: Int
    /// Minutes of walking or cardio inside the session (counted toward the weekly 150).
    public var activeMinutes: Int
    public var intensity: SessionIntensity
    public var exercises: [PlannedExercise]
    public var isAvailableDay: Bool
    public var status: PlannedSessionStatus
    public var movedFrom: TrainingWeekday?
    /// False when FORM must not raise loads (restricted clearance, lighter day, pain).
    public var progressionAllowed: Bool

    public init(id: String, weekIndex: Int, weekday: TrainingWeekday, focus: SessionFocus, minutes: Int, activeMinutes: Int,
                intensity: SessionIntensity, exercises: [PlannedExercise], isAvailableDay: Bool = true,
                status: PlannedSessionStatus = .planned, movedFrom: TrainingWeekday? = nil, progressionAllowed: Bool = true) {
        self.id = id; self.weekIndex = weekIndex; self.weekday = weekday; self.focus = focus; self.minutes = minutes
        self.activeMinutes = activeMinutes; self.intensity = intensity; self.exercises = exercises
        self.isAvailableDay = isAvailableDay; self.status = status; self.movedFrom = movedFrom
        self.progressionAllowed = progressionAllowed
    }

    public static func id(week: Int, day: TrainingWeekday) -> String { "w\(week)-\(day.rawValue)" }

    public var title: String { focus.title }
    public var isTrainingDay: Bool { focus != .rest && status != .missed }
    public var totalSets: Int { exercises.map(\.sets).reduce(0, +) }

    /// Muscles trained by the strength work, for rebalancing after a missed session.
    public var primaryMuscles: Set<MuscleGroup> {
        Set(exercises.compactMap(\.exercise).filter { $0.kind == .strength }.flatMap(\.primaryMuscles))
    }
}

public enum TrainingNote: String, Codable, Sendable, Hashable {
    case notCleared
    case restricted
    case fewerDaysAvailable
    case injuryAdjusted
    case checkEquipmentRatings
    case startLight
    case buildingTowardTarget
    case targetReached

    public var message: String {
        switch self {
        case .notCleared: "Walking and gentle mobility until a clinician clears you for more."
        case .restricted: "Follow your clinician's limits. FORM won't raise loads for you."
        case .fewerDaysAvailable: "Fewer days free, so some sessions were dropped. Nothing is doubled up."
        case .injuryAdjusted: "Exercises that load your sore areas are swapped out."
        case .checkEquipmentRatings: "Check benches, chairs and machines are rated for your weight."
        case .startLight: "Start with 1–2 light sets. Leave a few reps in reserve."
        case .buildingTowardTarget: "Building toward 150 active minutes a week."
        case .targetReached: "150 active minutes a week planned."
        }
    }
}

public struct WeekPlan: Codable, Sendable, Hashable {
    public var weekIndex: Int
    public var phase: TrainingPhase
    /// Monday to Sunday, always 7 entries.
    public var sessions: [PlannedSession]
    public var targetActiveMinutes: Int
    public var maxSessionMinutes: Int
    public var notes: [TrainingNote]

    public var strengthSessionCount: Int {
        sessions.filter { $0.focus.isStrength && $0.status != .missed }.count
    }

    public var plannedActiveMinutes: Int {
        sessions.filter { $0.status != .missed }.map(\.activeMinutes).reduce(0, +)
    }

    public func session(on day: TrainingWeekday) -> PlannedSession? { sessions.first { $0.weekday == day } }
    public func session(id: String) -> PlannedSession? { sessions.first { $0.id == id } }
}

public struct TrainingInput: Codable, Sendable, Equatable {
    public var experience: TrainingExperience
    public var clearance: ClearanceStatus
    public var environment: TrainingEnvironment
    /// Empty means "not told yet", treated as every day.
    public var availableDays: Set<TrainingWeekday>
    public var minutesPerSession: Int
    public var injuries: Set<InjuryArea>
    public var weekIndex: Int
    public var bodyWeightKg: Double?

    public init(experience: TrainingExperience = .new, clearance: ClearanceStatus, environment: TrainingEnvironment = .gym,
                availableDays: Set<TrainingWeekday> = Set(TrainingWeekday.allCases), minutesPerSession: Int = 30,
                injuries: Set<InjuryArea> = [], weekIndex: Int = 0, bodyWeightKg: Double? = nil) {
        self.experience = experience; self.clearance = clearance; self.environment = environment
        self.availableDays = availableDays; self.minutesPerSession = minutesPerSession; self.injuries = injuries
        self.weekIndex = weekIndex; self.bodyWeightKg = bodyWeightKg
    }
}

public enum ProgramGenerator {
    /// Many home benches and chairs are rated around 100–135 kg. Above this, FORM asks people to check.
    public static let weightLimitCheckKg = 100.0
    public static let weeklyActiveTargetMinutes = 150
    static let minimumSessionMinutes = 10
    static let warmUpSeconds = 5 * 60
    static let workSecondsPerSet = 45

    /// Active-minute target for a week: 60 in week one, +8 a week, 150 by week 12.
    public static func targetActiveMinutes(week: Int) -> Int {
        min(weeklyActiveTargetMinutes, 60 + 8 * max(0, week))
    }

    /// Longest single walk or ride for the week: 20 minutes in week one, +3 a week.
    public static func cardioCap(week: Int, minutesPerSession: Int) -> Int {
        let raw = min(max(minimumSessionMinutes, minutesPerSession), 20 + 3 * max(0, week))
        return max(minimumSessionMinutes, raw / 5 * 5)
    }

    /// Strength sessions per week. New lifters start with 2 for the first month, then 3.
    public static func strengthTarget(week: Int, experience: TrainingExperience) -> Int {
        switch experience {
        case .new: week < 4 ? 2 : 3
        case .returning, .experienced: 3
        }
    }

    /// Working sets per exercise for the week: 1 light set for new lifters in weeks 1–2, then 2,
    /// then up to 3 from week 7. Restricted clearance stays at 1, then 2.
    public static func setsPerExercise(week: Int, experience: TrainingExperience, clearance: ClearanceStatus, defaultSets: Int) -> Int {
        var sets: Int
        switch week {
        case ..<2: sets = experience == .new ? 1 : 2
        case ..<6: sets = 2
        default: sets = min(3, max(2, defaultSets + 1))
        }
        if clearance == .restricted { sets = min(sets, week < 4 ? 1 : 2) }
        return max(1, sets)
    }

    public static func week(_ input: TrainingInput) -> WeekPlan {
        let week = max(0, input.weekIndex)
        var notes: [TrainingNote] = []
        let available = input.availableDays.isEmpty ? Set(TrainingWeekday.allCases) : input.availableDays
        let cleared = input.clearance != .notYet

        switch input.clearance {
        case .notYet: notes.append(.notCleared)
        case .restricted: notes.append(.restricted)
        case .cleared: break
        }

        // 1. Template focus per day (brief §11 example week).
        var focus: [TrainingWeekday: SessionFocus] = [:]
        if cleared {
            let strength = strengthTarget(week: week, experience: input.experience)
            focus = [.monday: .upper, .tuesday: .easyCardio, .wednesday: .lower, .thursday: .recovery,
                     .friday: strength >= 3 ? .fullBody : .easyCardio, .saturday: .easyCardio, .sunday: .rest]
        } else {
            focus = [.monday: .walk, .tuesday: .walk, .wednesday: .recovery, .thursday: .recovery,
                     .friday: .walk, .saturday: .walk, .sunday: .rest]
        }

        // 2. Move sessions off unavailable days, strength first. Never two strength days in a row.
        var displaced: [SessionFocus] = []
        for day in TrainingWeekday.allCases where !available.contains(day) {
            if let f = focus[day], f != .rest { displaced.append(f) }
            focus[day] = .rest
        }
        displaced.sort { priority($0) < priority($1) }
        var dropped = false
        for f in displaced {
            let target = TrainingWeekday.allCases.first { day in
                guard available.contains(day), focus[day] == .rest || (f.isStrength && focus[day] == .recovery) else { return false }
                if f.isStrength { return !hasStrengthNeighbour(day, in: focus) }
                return true
            }
            if let target { focus[target] = f } else { dropped = true }
        }
        if dropped { notes.append(.fewerDaysAvailable) }

        // 3. Exercises per session.
        let checkLimits = (input.bodyWeightKg ?? weightLimitCheckKg) >= weightLimitCheckKg
        var injuryAdjusted = false
        var anyWeightCheck = false
        let strengthCount = focus.values.filter(\.isStrength).count
        let warmUpMinutes = strengthCount > 0 ? (week < 4 ? 5 : 10) : 0

        var sessions: [PlannedSession] = []
        for day in TrainingWeekday.allCases {
            let f = focus[day] ?? .rest
            var exercises: [PlannedExercise] = []
            var minutes = 0
            var active = 0
            var intensity: SessionIntensity = .gentle
            switch f {
            case .upper, .lower, .fullBody:
                // An easy walk or ride to warm up, logged like any other exercise.
                let warm = pickCardio(focus: input.clearance == .cleared ? .easyCardio : .walk, input: input)
                let warmUp = PlannedExercise(exerciseID: warm.id, order: 0, sets: 1, repsLow: nil, repsHigh: nil,
                                             durationSeconds: warmUpMinutes * 60, restSeconds: 0)
                exercises = [warmUp] + pickStrength(focus: f, input: input, week: week, warmUpMinutes: warmUpMinutes, adjusted: &injuryAdjusted)
                minutes = estimatedMinutes(exercises)
                active = warmUpMinutes
                intensity = week < 4 || input.clearance == .restricted ? .light : .moderate
            case .recovery:
                exercises = pickMobility(input: input, minutes: min(input.minutesPerSession, 15), adjusted: &injuryAdjusted)
                minutes = estimatedMinutes(exercises)
            case .easyCardio, .walk, .rest:
                break
            }
            exercises = exercises.map { planned -> PlannedExercise in
                var e = planned
                e.checkWeightLimit = checkLimits && (e.exercise?.checkWeightLimit ?? false)
                if e.checkWeightLimit { anyWeightCheck = true }
                return e
            }
            sessions.append(PlannedSession(id: PlannedSession.id(week: week, day: day), weekIndex: week, weekday: day,
                                           focus: f, minutes: minutes, activeMinutes: active, intensity: intensity,
                                           exercises: exercises, isAvailableDay: available.contains(day),
                                           progressionAllowed: input.clearance == .cleared))
        }

        // 4. Spread this week's active minutes: walk and cardio days first, then a short walk on
        // recovery days if the cardio days are already at this week's cap.
        let target = targetActiveMinutes(week: week)
        let cap = cardioCap(week: week, minutesPerSession: input.minutesPerSession)
        var remaining = max(0, target - sessions.map(\.activeMinutes).reduce(0, +))
        let cardioIndices = sessions.indices.filter { sessions[$0].focus.isCardio }
        if !cardioIndices.isEmpty {
            let each = Double(remaining) / Double(cardioIndices.count)
            let perSession = min(cap, max(minimumSessionMinutes, Int(Units.round(each, toNearest: 5))))
            for i in cardioIndices {
                let cardio = pickCardio(focus: sessions[i].focus, input: input)
                var e = PlannedExercise(exerciseID: cardio.id, order: 0, sets: 1, repsLow: nil, repsHigh: nil,
                                        durationSeconds: perSession * 60, restSeconds: 0)
                e.checkWeightLimit = checkLimits && cardio.checkWeightLimit
                if e.checkWeightLimit { anyWeightCheck = true }
                sessions[i].exercises = [e]
                sessions[i].minutes = perSession
                sessions[i].activeMinutes = perSession
            }
            remaining = max(0, remaining - perSession * cardioIndices.count)
        }
        let recoveryIndices = sessions.indices.filter { sessions[$0].focus == .recovery }
        if !recoveryIndices.isEmpty {
            let perWalk = min(min(cap, 20), remaining / recoveryIndices.count / 5 * 5)
            if perWalk >= minimumSessionMinutes {
                for i in recoveryIndices {
                    let walk = pickCardio(focus: .walk, input: input)
                    var e = PlannedExercise(exerciseID: walk.id, order: sessions[i].exercises.count, sets: 1, repsLow: nil,
                                            repsHigh: nil, durationSeconds: perWalk * 60, restSeconds: 0)
                    e.checkWeightLimit = checkLimits && walk.checkWeightLimit
                    if e.checkWeightLimit { anyWeightCheck = true }
                    sessions[i].exercises.append(e)
                    sessions[i].minutes += perWalk
                    sessions[i].activeMinutes += perWalk
                }
            }
        }

        if injuryAdjusted { notes.append(.injuryAdjusted) }
        if anyWeightCheck { notes.append(.checkEquipmentRatings) }
        if cleared, week < 4 { notes.append(.startLight) }
        let planned = sessions.map(\.activeMinutes).reduce(0, +)
        notes.append(planned >= weeklyActiveTargetMinutes ? .targetReached : .buildingTowardTarget)
        return WeekPlan(weekIndex: week, phase: .forWeek(week), sessions: sessions, targetActiveMinutes: target,
                        maxSessionMinutes: max(minimumSessionMinutes, input.minutesPerSession), notes: notes)
    }

    // MARK: Selection

    /// Ordered candidate lists per focus and place. Supported and seated options lead.
    static func candidates(_ focus: SessionFocus, _ env: TrainingEnvironment) -> [String] {
        switch (focus, env) {
        case (.upper, .gym): ["chest-press-machine", "seated-row-machine", "lat-pulldown", "shoulder-press-machine", "seated-db-curl", "cable-triceps-pushdown"]
        case (.upper, .home): ["wall-push-up", "band-row", "band-chest-press", "band-pull-apart", "seated-db-curl"]
        case (.lower, .gym): ["leg-press", "seated-leg-curl", "hip-abduction-machine", "seated-calf-raise", "leg-extension", "pallof-press"]
        case (.lower, .home): ["sit-to-stand", "supported-side-leg-raise", "supported-calf-raise", "seated-march", "glute-bridge"]
        case (.fullBody, .gym): ["leg-press", "chest-press-machine", "seated-row-machine", "pallof-press", "seated-leg-curl"]
        case (.fullBody, .home): ["sit-to-stand", "wall-push-up", "band-row", "pallof-press", "supported-calf-raise"]
        case (.easyCardio, .gym): ["recumbent-bike", "treadmill-walk", "pool-walk", "easy-walk"]
        case (.easyCardio, .home), (.walk, .home): ["easy-walk"]
        case (.walk, .gym): ["treadmill-walk", "easy-walk"]
        case (.recovery, _): ["seated-cat-cow", "seated-trunk-rotation", "seated-ankle-circles", "wall-calf-stretch",
                              "seated-hamstring-stretch", "supported-hip-flexor-stretch", "doorway-chest-stretch", "slow-breathing"]
        case (.rest, _): []
        }
    }

    static func allowed(_ e: Exercise, input: TrainingInput, week: Int) -> Bool {
        if !e.environments.contains(input.environment) { return false }
        if !Set(e.avoidWith).isDisjoint(with: input.injuries) { return false }
        switch input.clearance {
        case .notYet:
            return (e.kind == .cardio && e.difficulty == .gentle) || (e.kind == .mobility && e.difficulty == .gentle)
        case .restricted:
            if e.needsFloor || e.difficulty > .beginner { return false }
        case .cleared:
            break
        }
        if e.difficulty == .intermediate && (week < 8 || input.experience == .new && week < 12) { return false }
        // Floor work is left out at first: getting down and up is its own challenge.
        if e.needsFloor && week < 4 { return false }
        return true
    }

    /// The candidate, or its first allowed alternative.
    static func resolve(_ id: String, input: TrainingInput, week: Int, used: Set<String>, adjusted: inout Bool) -> Exercise? {
        guard let e = ExerciseLibrary.exercise(id) else { return nil }
        if allowed(e, input: input, week: week) { return used.contains(e.id) ? nil : e }
        if !Set(e.avoidWith).isDisjoint(with: input.injuries) { adjusted = true }
        for alt in ExerciseLibrary.exercises(e.alternativeIDs + [e.regressionID].compactMap { $0 })
        where allowed(alt, input: input, week: week) && !used.contains(alt.id) {
            return alt
        }
        return nil
    }

    /// Strength picks in candidate order until the time budget is used. If 3 sets would leave
    /// fewer than 3 exercises, it drops to 2 sets so the session stays balanced.
    static func pickStrength(focus: SessionFocus, input: TrainingInput, week: Int, warmUpMinutes: Int, adjusted: inout Bool) -> [PlannedExercise] {
        let budgetSeconds = max(input.minutesPerSession, 15) * 60 - warmUpMinutes * 60
        // Four exercises in the first month, up to six after.
        let maxExercises = week < 4 ? 4 : 6

        func select(setCap: Int, adjusted: inout Bool) -> [PlannedExercise] {
            var used: Set<String> = []
            var result: [PlannedExercise] = []
            var spent = 0
            for id in candidates(focus, input.environment) where result.count < maxExercises {
                guard let e = resolve(id, input: input, week: week, used: used, adjusted: &adjusted) else { continue }
                let sets = min(setCap, setsPerExercise(week: week, experience: input.experience, clearance: input.clearance,
                                                       defaultSets: e.prescription.sets))
                let cost = sets * (workSecondsPerSet + e.prescription.restSeconds)
                if result.count >= 2, spent + cost > budgetSeconds { break }
                used.insert(e.id)
                spent += cost
                result.append(PlannedExercise(exerciseID: e.id, order: result.count + 1, sets: sets,
                                              repsLow: e.prescription.repsLow, repsHigh: e.prescription.repsHigh,
                                              durationSeconds: e.prescription.durationSeconds, restSeconds: e.prescription.restSeconds))
            }
            return result
        }

        let full = select(setCap: 3, adjusted: &adjusted)
        if full.count < 3, full.contains(where: { $0.sets > 2 }) {
            return select(setCap: 2, adjusted: &adjusted)
        }
        return full
    }

    static func pickMobility(input: TrainingInput, minutes: Int, adjusted: inout Bool) -> [PlannedExercise] {
        var used: Set<String> = []
        var result: [PlannedExercise] = []
        var spent = 0
        for id in candidates(.recovery, input.environment) {
            guard let e = resolve(id, input: input, week: 0, used: used, adjusted: &adjusted) else { continue }
            let cost = e.prescription.sets * ((e.prescription.durationSeconds ?? 30) + e.prescription.restSeconds)
            if result.count >= 3, spent + cost > minutes * 60 { break }
            used.insert(e.id)
            spent += cost
            result.append(PlannedExercise(exerciseID: e.id, order: result.count, sets: e.prescription.sets, repsLow: nil,
                                          repsHigh: nil, durationSeconds: e.prescription.durationSeconds,
                                          restSeconds: e.prescription.restSeconds))
        }
        return result
    }

    static func pickCardio(focus: SessionFocus, input: TrainingInput) -> Exercise {
        for id in candidates(focus, input.environment) {
            if let e = ExerciseLibrary.exercise(id), allowed(e, input: input, week: input.weekIndex) { return e }
        }
        // Walking is always available as the fallback.
        return ExerciseLibrary.exercise("easy-walk") ?? ExerciseLibrary.all[0]
    }

    /// Rough session length: warm-up excluded, work + rest per set, rounded up to 5 minutes.
    public static func estimatedMinutes(_ exercises: [PlannedExercise]) -> Int {
        let seconds = exercises.map { e -> Int in
            let work = e.durationSeconds ?? workSecondsPerSet
            return e.sets * (work + e.restSeconds)
        }.reduce(0, +)
        guard seconds > 0 else { return 0 }
        return Int((Double(seconds) / 300).rounded(.up)) * 5
    }

    static func priority(_ f: SessionFocus) -> Int {
        switch f {
        case .upper, .lower, .fullBody: 0
        case .easyCardio, .walk: 1
        case .recovery: 2
        case .rest: 3
        }
    }

    static func hasStrengthNeighbour(_ day: TrainingWeekday, in focus: [TrainingWeekday: SessionFocus]) -> Bool {
        [day.rawValue - 1, day.rawValue + 1].compactMap(TrainingWeekday.init(rawValue:)).contains { focus[$0]?.isStrength == true }
    }
}
