import Foundation

// Exercise schema (product brief §11): muscle groups, equipment, difficulty, sets/reps, rest,
// tempo, form cues, safety, low-impact alternatives, progression and regression.
// Written for a large-bodied beginner: nothing here involves running or jumping.

public enum MuscleGroup: String, Codable, Sendable, CaseIterable {
    case chest, back, shoulders, biceps, triceps, core, glutes, quads, hamstrings, calves, hips, heart, fullBody

    public var title: String {
        switch self {
        case .chest: "Chest"
        case .back: "Back"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .core: "Core"
        case .glutes: "Glutes"
        case .quads: "Front of thighs"
        case .hamstrings: "Back of thighs"
        case .calves: "Calves"
        case .hips: "Hips"
        case .heart: "Heart and lungs"
        case .fullBody: "Full body"
        }
    }
}

public enum ExerciseKind: String, Codable, Sendable, CaseIterable {
    case strength, cardio, mobility

    public var title: String {
        switch self {
        case .strength: "Strength"
        case .cardio: "Cardio"
        case .mobility: "Mobility"
        }
    }
}

public enum ExerciseEquipment: String, Codable, Sendable, CaseIterable {
    case bodyweight, chair, wall, counter, mat, band, dumbbell, bench, machine, cable, treadmill, bike, elliptical, pool, step

    public var title: String {
        switch self {
        case .bodyweight: "No equipment"
        case .chair: "Sturdy chair"
        case .wall: "Wall"
        case .counter: "Counter or rail"
        case .mat: "Mat"
        case .band: "Resistance band"
        case .dumbbell: "Dumbbells"
        case .bench: "Bench"
        case .machine: "Machine"
        case .cable: "Cable station"
        case .treadmill: "Treadmill"
        case .bike: "Exercise bike"
        case .elliptical: "Elliptical"
        case .pool: "Pool"
        case .step: "Low step"
        }
    }
}

public enum TrainingEnvironment: String, Codable, Sendable, CaseIterable {
    case gym, home

    public var title: String { self == .gym ? "Gym" : "Home" }
}

public enum ExerciseDifficulty: Int, Codable, Sendable, CaseIterable, Comparable {
    case gentle = 1, beginner, intermediate

    public var title: String {
        switch self {
        case .gentle: "Gentle"
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// How effort is measured, which decides how volume is calculated.
public enum ExerciseLoadType: String, Codable, Sendable {
    /// Kilograms on a machine, cable or dumbbell. Volume = reps × kg.
    case external
    /// Own body weight. FORM counts reps only: the share of body weight moved differs by
    /// exercise and body, so multiplying by body weight would invent a number.
    case bodyweight
    /// Band tension has no reliable kilogram value. Reps only.
    case band
    /// Held or continuous work (walking, planks, stretches). Seconds.
    case timed
}

public enum InjuryArea: String, Codable, Sendable, CaseIterable {
    case knee, lowerBack, shoulder, hip, ankle, wrist, neck

    public var title: String {
        switch self {
        case .knee: "Knees"
        case .lowerBack: "Lower back"
        case .shoulder: "Shoulders"
        case .hip: "Hips"
        case .ankle: "Ankles or feet"
        case .wrist: "Wrists"
        case .neck: "Neck"
        }
    }
}

public struct ExercisePrescription: Codable, Sendable, Hashable {
    public var sets: Int
    public var repsLow: Int?
    public var repsHigh: Int?
    public var durationSeconds: Int?
    public var restSeconds: Int

    public init(sets: Int, repsLow: Int? = nil, repsHigh: Int? = nil, durationSeconds: Int? = nil, restSeconds: Int) {
        self.sets = sets; self.repsLow = repsLow; self.repsHigh = repsHigh
        self.durationSeconds = durationSeconds; self.restSeconds = restSeconds
    }

    /// "10–12 reps", "8 reps", "30 s", "15 min".
    public var targetText: String {
        if let low = repsLow, let high = repsHigh, low != high { return "\(low)–\(high) reps" }
        if let reps = repsHigh ?? repsLow { return "\(reps) reps" }
        if let d = durationSeconds { return d >= 120 ? "\(d / 60) min" : "\(d) s" }
        return "As able"
    }
}

public struct Exercise: Identifiable, Codable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var kind: ExerciseKind
    public var primaryMuscles: [MuscleGroup]
    public var secondaryMuscles: [MuscleGroup] = []
    public var equipment: [ExerciseEquipment]
    public var environments: [TrainingEnvironment]
    public var difficulty: ExerciseDifficulty
    public var loadType: ExerciseLoadType
    public var prescription: ExercisePrescription
    public var tempo: String?
    public var cues: [String]
    public var safety: [String]
    /// What it asks of knees, hips, back and feet for a large-bodied beginner.
    public var jointNotes: String
    public var alternativeIDs: [String] = []
    public var progressionID: String? = nil
    public var regressionID: String? = nil
    /// Left out of plans when the person reports pain in these areas.
    public var avoidWith: [InjuryArea] = []
    /// The equipment has a user weight rating (bench, machine seat, treadmill, chair).
    public var checkWeightLimit: Bool = false
    /// Needs getting down to and up from the floor.
    public var needsFloor: Bool = false
    /// Smallest sensible load step in kg (external load only).
    public var loadIncrementKg: Double? = nil
    /// SF Symbol name. Symbols are labels, not form instruction.
    public var symbol: String

    public var isLoadTracked: Bool { loadType == .external }
}
