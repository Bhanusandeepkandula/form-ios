import Foundation
import simd
import FormCore

// The movements the exercise demo figure performs. Each exercise maps to a motion family: a
// posture (standing, seated, lying), a few key poses it loops through, how long one rep takes
// and the props around it. Angles are degrees.

/// The figure's joints. SceneKit applies each angle as roll (z), then yaw (y), then pitch (x).
/// A limb hangs straight down at zero: a negative pitch swings it forward, a positive one back.
/// Roll takes a left limb out with a positive angle and a right limb with a negative one (the
/// helpers mirror this). Elbows bend with a negative pitch, knees with a positive one. The spine
/// leans forward with a positive pitch. `root` turns the whole body about the feet (a lean).
enum DemoJoint: CaseIterable, Hashable, Sendable {
    case root, spine, neck, shoulderL, shoulderR, elbowL, elbowR, hipL, hipR, kneeL, kneeR, ankleL, ankleR
}

enum DemoSide: Sendable {
    case left, right
    /// +1 for the left side (toward +x), -1 for the right.
    var sign: Float { self == .left ? 1 : -1 }
}

struct DemoPose: Sendable {
    var angles: [DemoJoint: SIMD3<Float>] = [:]
    /// How far the pelvis moves from where it stands (metres; y up, z forward).
    var pelvis: SIMD3<Float> = .zero

    func angle(_ joint: DemoJoint) -> SIMD3<Float> { angles[joint] ?? .zero }

    func with(_ change: (inout DemoPose) -> Void) -> DemoPose {
        var pose = self
        change(&pose)
        return pose
    }

    /// `twist` turns the forearm (and what the hand holds) about its length: 90 holds a dumbbell
    /// handle front to back, 0 side to side.
    mutating func arm(_ side: DemoSide, pitch: Float, roll: Float = 0, yaw: Float = 0, elbow: Float, twist: Float = 0) {
        angles[side == .left ? .shoulderL : .shoulderR] = SIMD3(pitch, yaw * side.sign, roll * side.sign)
        angles[side == .left ? .elbowL : .elbowR] = SIMD3(elbow, twist * side.sign, 0)
    }

    /// Both arms, mirrored.
    mutating func arms(pitch: Float, roll: Float = 0, yaw: Float = 0, elbow: Float, twist: Float = 0) {
        arm(.left, pitch: pitch, roll: roll, yaw: yaw, elbow: elbow, twist: twist)
        arm(.right, pitch: pitch, roll: roll, yaw: yaw, elbow: elbow, twist: twist)
    }

    mutating func leg(_ side: DemoSide, hip: Float, roll: Float = 0, knee: Float, ankle: Float = 0) {
        angles[side == .left ? .hipL : .hipR] = SIMD3(hip, 0, roll * side.sign)
        angles[side == .left ? .kneeL : .kneeR] = SIMD3(knee, 0, 0)
        angles[side == .left ? .ankleL : .ankleR] = SIMD3(ankle, 0, 0)
    }

    /// Both legs, mirrored.
    mutating func legs(hip: Float, roll: Float = 0, knee: Float, ankle: Float = 0) {
        leg(.left, hip: hip, roll: roll, knee: knee, ankle: ankle)
        leg(.right, hip: hip, roll: roll, knee: knee, ankle: ankle)
    }

    mutating func spine(pitch: Float = 0, yaw: Float = 0, roll: Float = 0) {
        angles[.spine] = SIMD3(pitch, yaw, roll)
    }
}

enum DemoPosture: Sendable { case standing, seated, supine }

/// Props are placed from the figure's own pose (under the seat, at the hands), so they always
/// meet the body.
enum DemoProp: Hashable, Sendable {
    /// One dumbbell in each hand; `neutral` holds the handle front to back.
    case dumbbells(neutral: Bool)
    /// One dumbbell held upright at the chest in both hands.
    case gobletDumbbell
    /// The seat under a seated figure; `back` adds a backrest.
    case bench(back: Bool)
    /// A low box under the hips at the bottom of a squat.
    case squatBox
    /// A low step under the right foot.
    case step
    /// A low bench under the hands (incline plank).
    case handBench
    /// A see-through wall at the hands.
    case wall
    /// A counter under the hands.
    case counter
}

/// How the pelvis follows the legs so the feet stay put. Homes are where the soles are in the
/// first key: `height` keeps the lowest sole on its home height (walking, calf raises),
/// `place` also keeps it on its spot (squats, standing up).
enum DemoPlant: Sendable { case none, height, place }

struct DemoMotion: Sendable {
    var posture: DemoPosture
    /// The loop, first to last; it returns to the first.
    var keys: [DemoPose]
    /// When each key is reached, 0 to 1, with one more entry for the return to the first key.
    /// Even spacing when nil.
    var times: [Float]? = nil
    /// Seconds for one loop.
    var seconds: Double
    /// Cycles (walking, pedalling) run as one smooth curve; reps ease in and out at each key.
    var cyclic = false
    var props: [DemoProp] = []
    /// The key shown still with Reduce Motion.
    var still = 1
    /// nil follows the posture: standing figures keep their feet planted.
    var plant: DemoPlant? = nil

    var planting: DemoPlant { plant ?? (posture == .standing ? .place : .none) }
}

enum DemoMotions {
    // MARK: Postures

    static let standing = DemoPose().with {
        $0.arms(pitch: 0, roll: 8, elbow: -10)
    }

    static let seated = DemoPose().with {
        $0.pelvis = SIMD3(0, -DemoRig.thigh, 0)
        $0.legs(hip: -90, knee: 90)
        $0.arms(pitch: -22, roll: 10, elbow: -42)
    }

    // MARK: Mapping

    static func motion(for exercise: Exercise) -> DemoMotion {
        let dumbbells = exercise.equipment.contains(.dumbbell)
        switch exercise.id {
        case "seated-db-curl": return curl(seated: true, dumbbells: dumbbells)
        case "seated-db-lateral-raise": return lateralRaise(seated: true, dumbbells: dumbbells)
        case "shoulder-press-machine": return overheadPress(seated: true, dumbbells: false)
        case "chest-press-machine", "band-chest-press": return chestPress(seated: true)
        case "seated-row-machine", "band-row": return row(seated: true)
        case "lat-pulldown": return pulldown()
        case "cable-triceps-pushdown": return pushdown()
        case "band-pull-apart": return pullApart()
        case "wall-push-up": return inclinePushUp(lean: (14, 26), counter: false)
        case "counter-push-up": return inclinePushUp(lean: (30, 42), counter: true)
        case "leg-press": return legPress()
        case "leg-extension": return legExtension()
        case "seated-leg-curl": return legCurl()
        case "hip-abduction-machine": return hipAbduction()
        case "seated-calf-raise": return seatedCalfRaise()
        case "supported-calf-raise": return calfRaise()
        case "sit-to-stand": return sitToStand()
        case "goblet-box-squat": return squat(goblet: dumbbells, box: true)
        case "glute-bridge": return bridge()
        case "supported-side-leg-raise": return sideLegRaise()
        case "low-step-up": return stepUp()
        case "pallof-press": return pallofPress()
        case "seated-march": return seatedMarch()
        case "dead-bug": return deadBug()
        case "incline-plank": return inclinePlank()
        case "easy-walk", "treadmill-walk", "pool-walk", "elliptical": return walk()
        case "recumbent-bike": return cycle()
        case "seated-cat-cow": return catCow()
        case "seated-trunk-rotation": return trunkRotation()
        case "doorway-chest-stretch": return chestStretch()
        case "wall-calf-stretch": return calfStretch()
        case "supported-hip-flexor-stretch": return hipFlexorStretch()
        case "seated-hamstring-stretch": return hamstringStretch()
        case "seated-ankle-circles": return ankleCircles()
        case "slow-breathing": return breathe(seated: true)
        default: return fallback(exercise)
        }
    }

    /// For exercises added later: the family that fits the kind and the main muscle.
    static func fallback(_ exercise: Exercise) -> DemoMotion {
        switch exercise.kind {
        case .cardio: return walk()
        case .mobility: return breathe(seated: false)
        case .strength:
            let dumbbells = exercise.equipment.contains(.dumbbell)
            switch exercise.primaryMuscles.first {
            case .biceps?: return curl(seated: false, dumbbells: dumbbells)
            case .shoulders?: return overheadPress(seated: false, dumbbells: dumbbells)
            case .chest?: return chestPress(seated: false)
            case .back?: return row(seated: false)
            case .triceps?: return pushdown()
            case .quads?, .glutes?: return squat(goblet: dumbbells, box: false)
            case .hamstrings?: return bridge()
            case .calves?: return calfRaise()
            case .core?: return inclinePlank()
            default: return breathe(seated: false)
            }
        }
    }

    private static func base(_ seated: Bool) -> DemoPose { seated ? Self.seated : standing }
    private static func props(_ seated: Bool, _ extra: [DemoProp] = []) -> [DemoProp] { (seated ? [.bench(back: false)] : []) + extra }

    // MARK: Arms

    static func curl(seated: Bool, dumbbells: Bool) -> DemoMotion {
        // Palms in at the bottom, turning up as the weight rises.
        let down = base(seated).with { $0.arms(pitch: seated ? -10 : -4, roll: 9, elbow: -12, twist: 80) }
        let up = down.with { $0.arms(pitch: seated ? -16 : -12, roll: 9, elbow: -138) }
        return DemoMotion(posture: seated ? .seated : .standing, keys: [down, up, up], times: [0, 0.42, 0.56, 1],
                          seconds: 2.6, props: props(seated, dumbbells ? [.dumbbells(neutral: false)] : []))
    }

    static func lateralRaise(seated: Bool, dumbbells: Bool) -> DemoMotion {
        let down = base(seated).with { $0.arms(pitch: -4, roll: 8, elbow: -14) }
        let up = down.with { $0.arms(pitch: -6, roll: 84, elbow: -16) }
        return DemoMotion(posture: seated ? .seated : .standing, keys: [down, up, up], times: [0, 0.42, 0.55, 1],
                          seconds: 2.6, props: props(seated, dumbbells ? [.dumbbells(neutral: true)] : []))
    }

    static func overheadPress(seated: Bool, dumbbells: Bool) -> DemoMotion {
        // Pitch -90 turns the upper arm so the elbow bends upward once the arm is out to the side.
        let down = base(seated).with { $0.arms(pitch: -80, roll: 80, elbow: -100) }
        let up = down.with { $0.arms(pitch: 0, roll: 166, elbow: -10) }
        return DemoMotion(posture: seated ? .seated : .standing, keys: [down, up, up], times: [0, 0.45, 0.55, 1],
                          seconds: 2.6, props: props(seated, dumbbells ? [.dumbbells(neutral: false)] : []))
    }

    static func chestPress(seated: Bool) -> DemoMotion {
        let back = base(seated).with { $0.arms(pitch: -8, roll: 58, yaw: 18, elbow: -96) }
        let out = back.with { $0.arms(pitch: -86, roll: 10, elbow: -6) }
        return DemoMotion(posture: seated ? .seated : .standing, keys: [back, out, out], times: [0, 0.42, 0.52, 1],
                          seconds: 2.4, props: props(seated))
    }

    static func row(seated: Bool) -> DemoMotion {
        let reach = base(seated).with {
            $0.arms(pitch: -80, roll: 8, elbow: -6)
            $0.spine(pitch: 12)
        }
        let pull = base(seated).with {
            $0.arms(pitch: 22, roll: 14, elbow: -105)
            $0.spine(pitch: -4)
        }
        return DemoMotion(posture: seated ? .seated : .standing, keys: [reach, pull, pull], times: [0, 0.42, 0.55, 1],
                          seconds: 2.6, props: props(seated))
    }

    static func pulldown() -> DemoMotion {
        let up = seated.with { $0.arms(pitch: -168, roll: 22, elbow: -10) }
        let down = seated.with {
            $0.arms(pitch: -45, roll: 34, elbow: -128)
            $0.spine(pitch: -6)
        }
        return DemoMotion(posture: .seated, keys: [up, down, down], times: [0, 0.42, 0.55, 1], seconds: 2.6, props: [.bench(back: false)])
    }

    static func pushdown() -> DemoMotion {
        let up = standing.with {
            $0.arms(pitch: 6, roll: 6, elbow: -95)
            $0.spine(pitch: 10)
        }
        let down = up.with { $0.arms(pitch: 4, roll: 6, elbow: -6) }
        return DemoMotion(posture: .standing, keys: [up, down, down], times: [0, 0.4, 0.52, 1], seconds: 2.2)
    }

    static func pullApart() -> DemoMotion {
        let front = standing.with { $0.arms(pitch: 0, roll: 90, yaw: -88, elbow: -5) }
        let open = standing.with {
            $0.arms(pitch: 0, roll: 90, yaw: -8, elbow: -5)
            $0.spine(pitch: -4)
        }
        return DemoMotion(posture: .standing, keys: [front, open, open], times: [0, 0.42, 0.55, 1], seconds: 2.4)
    }

    static func pallofPress() -> DemoMotion {
        let chest = standing.with {
            $0.arms(pitch: -30, roll: 10, yaw: -30, elbow: -112)
            $0.legs(hip: -8, knee: 14)
            $0.pelvis = SIMD3(0, -0.012, 0)
        }
        let out = chest.with { $0.arms(pitch: -86, roll: -8, elbow: -6) }
        return DemoMotion(posture: .standing, keys: [chest, out, out], times: [0, 0.4, 0.62, 1], seconds: 2.8)
    }

    // MARK: Push-ups and holds

    /// Hands on a wall or a counter, the body straight, leaning in as the elbows bend.
    /// The whole body leans from the feet (`root`); the ankles bend back so the feet stay flat.
    static func lean(_ degrees: Float) -> DemoPose {
        DemoPose().with {
            $0.angles[.root] = SIMD3(degrees, 0, 0)
            $0.legs(hip: 0, knee: 0, ankle: -degrees)
        }
    }

    /// Hands on a wall or a counter, the body straight, leaning in as the elbows bend.
    static func inclinePushUp(lean angles: (Float, Float), counter: Bool) -> DemoMotion {
        // Arms level with the shoulders on a wall, angled down to a counter.
        let drop: Float = counter ? 40 : 0
        let out = lean(angles.0).with { $0.arms(pitch: -(90 + angles.0) + drop, roll: 8, elbow: -6) }
        let inward = lean(angles.1).with { $0.arms(pitch: -(90 + angles.1) + drop + 40, roll: 30, elbow: -84) }
        return DemoMotion(posture: .standing, keys: [out, inward, inward], times: [0, 0.45, 0.55, 1], seconds: 2.6,
                          props: [counter ? .counter : .wall], plant: DemoPlant.none)
    }

    static func inclinePlank() -> DemoMotion {
        let angle: Float = 56
        let hold = lean(angle).with { $0.arms(pitch: -angle, roll: 6, elbow: -4) }
        let breath = hold.with { $0.spine(pitch: 2.5) }
        return DemoMotion(posture: .standing, keys: [hold, breath], seconds: 3.2, props: [.handBench], still: 0,
                          plant: DemoPlant.none)
    }

    // MARK: Legs

    static func legPress() -> DemoMotion {
        let bent = seated.with {
            $0.spine(pitch: -18)
            $0.legs(hip: -100, knee: 104)
        }
        let straight = bent.with { $0.legs(hip: -86, knee: 12) }
        return DemoMotion(posture: .seated, keys: [bent, straight, straight], times: [0, 0.45, 0.55, 1], seconds: 2.6,
                          props: [.bench(back: true)])
    }

    static func legExtension() -> DemoMotion {
        let bent = seated
        let straight = seated.with { $0.legs(hip: -90, knee: 8) }
        return DemoMotion(posture: .seated, keys: [bent, straight, straight], times: [0, 0.42, 0.55, 1], seconds: 2.4,
                          props: [.bench(back: false)])
    }

    static func legCurl() -> DemoMotion {
        let straight = seated.with { $0.legs(hip: -92, knee: 14) }
        let bent = seated.with { $0.legs(hip: -90, knee: 96) }
        return DemoMotion(posture: .seated, keys: [straight, bent, bent], times: [0, 0.42, 0.55, 1], seconds: 2.4,
                          props: [.bench(back: false)])
    }

    static func hipAbduction() -> DemoMotion {
        let closed = seated
        let open = seated.with { $0.legs(hip: -90, roll: 26, knee: 90) }
        return DemoMotion(posture: .seated, keys: [closed, open, open], times: [0, 0.42, 0.55, 1], seconds: 2.4,
                          props: [.bench(back: false)])
    }

    static func seatedCalfRaise() -> DemoMotion {
        let down = seated
        let up = seated.with { $0.legs(hip: -97, knee: 92, ankle: 24) }
        return DemoMotion(posture: .seated, keys: [down, up, up], times: [0, 0.4, 0.55, 1], seconds: 2.0, props: [.bench(back: false)])
    }

    static func calfRaise() -> DemoMotion {
        let down = standing
        let up = standing.with { $0.legs(hip: 0, knee: 0, ankle: 30) }
        return DemoMotion(posture: .standing, keys: [down, up, up], times: [0, 0.4, 0.55, 1], seconds: 2.0,
                          plant: .height)
    }

    static func sitToStand() -> DemoMotion {
        let sit = seated.with { $0.arms(pitch: -30, roll: 10, elbow: -30) }
        let lean = sit.with {
            $0.spine(pitch: 34)
            $0.arms(pitch: -55, roll: 10, elbow: -20)
        }
        let stand = standing
        return DemoMotion(posture: .seated, keys: [sit, lean, stand, stand, lean], times: [0, 0.2, 0.45, 0.6, 0.82, 1],
                          seconds: 3.8, props: [.bench(back: false)], still: 1, plant: .place)
    }

    static func squat(goblet: Bool, box: Bool) -> DemoMotion {
        let arms: (inout DemoPose) -> Void = goblet
            ? { $0.arms(pitch: -16, roll: 12, yaw: -34, elbow: -112) }
            : { $0.arms(pitch: -80, roll: 6, elbow: -10) }
        let top = standing.with(arms)
        let bottom = top.with {
            $0.legs(hip: -82, roll: 6, knee: 104, ankle: -22)
            $0.spine(pitch: 22)
        }
        return DemoMotion(posture: .standing, keys: [top, bottom, bottom], times: [0, 0.45, 0.55, 1], seconds: 3.0,
                          props: (goblet ? [.gobletDumbbell] : []) + (box ? [.squatBox] : []))
    }

    static func sideLegRaise() -> DemoMotion {
        let rest = standing.with { $0.arm(.left, pitch: -10, roll: 34, elbow: -24) }
        let up = rest.with {
            $0.leg(.right, hip: 0, roll: 28, knee: 0)
            $0.spine(roll: 4)
        }
        return DemoMotion(posture: .standing, keys: [rest, up, up], times: [0, 0.42, 0.55, 1], seconds: 2.6)
    }

    static func stepUp() -> DemoMotion {
        let onStep = standing.with {
            $0.leg(.right, hip: -64, knee: 72, ankle: -8)
            $0.spine(pitch: 6)
        }
        let up = standing.with {
            $0.leg(.right, hip: -4, knee: 4)
            $0.leg(.left, hip: 14, knee: 40)
            $0.spine(pitch: 4)
        }
        return DemoMotion(posture: .standing, keys: [onStep, up, up], times: [0, 0.45, 0.58, 1], seconds: 3.0,
                          props: [.step])
    }

    static func seatedMarch() -> DemoMotion {
        let rest = seated
        let left = seated.with {
            $0.leg(.left, hip: -116, knee: 92)
            $0.arm(.left, pitch: 12, roll: 10, elbow: -60)
            $0.arm(.right, pitch: -40, roll: 10, elbow: -60)
        }
        let right = seated.with {
            $0.leg(.right, hip: -116, knee: 92)
            $0.arm(.right, pitch: 12, roll: 10, elbow: -60)
            $0.arm(.left, pitch: -40, roll: 10, elbow: -60)
        }
        return DemoMotion(posture: .seated, keys: [rest, left, rest, right], seconds: 2.6, props: [.bench(back: false)])
    }

    // MARK: Lying

    static func bridge() -> DemoMotion {
        // Feet flat on the floor; the hips rise and the shins come upright with the feet still.
        let down = DemoPose().with {
            $0.legs(hip: -42, knee: 112, ankle: 26)
            $0.arms(pitch: 14, roll: 12, elbow: 0)
        }
        let up = DemoPose().with {
            $0.pelvis = SIMD3(0, 0, 0.14)
            $0.spine(pitch: -25)
            $0.angles[.neck] = SIMD3(16, 0, 0)
            $0.legs(hip: -2, knee: 90, ankle: 2)
            $0.arms(pitch: -6, roll: 12, elbow: 0)
        }
        return DemoMotion(posture: .supine, keys: [down, up, up], times: [0, 0.4, 0.62, 1], seconds: 2.8)
    }

    static func deadBug() -> DemoMotion {
        let table = DemoPose().with {
            $0.legs(hip: -90, knee: 90)
            $0.arms(pitch: -90, roll: 6, elbow: -5)
        }
        let a = table.with {
            $0.arm(.left, pitch: -168, roll: 6, elbow: -5)
            $0.leg(.right, hip: -22, knee: 6)
        }
        let b = table.with {
            $0.arm(.right, pitch: -168, roll: 6, elbow: -5)
            $0.leg(.left, hip: -22, knee: 6)
        }
        return DemoMotion(posture: .supine, keys: [table, a, table, b], seconds: 5.0)
    }

    // MARK: Cardio

    static func walk() -> DemoMotion {
        let leftStep = standing.with {
            $0.leg(.left, hip: -24, knee: 6)
            $0.leg(.right, hip: 18, knee: 12)
            $0.arm(.left, pitch: 22, roll: 6, elbow: -28)
            $0.arm(.right, pitch: -24, roll: 6, elbow: -28)
            $0.pelvis = SIMD3(0, -0.012, 0)
        }
        let passRight = standing.with {
            $0.leg(.left, hip: -4, knee: 4)
            $0.leg(.right, hip: -12, knee: 48)
            $0.arms(pitch: 0, roll: 6, elbow: -28)
            $0.pelvis = SIMD3(0, 0.008, 0)
        }
        let rightStep = standing.with {
            $0.leg(.right, hip: -24, knee: 6)
            $0.leg(.left, hip: 18, knee: 12)
            $0.arm(.right, pitch: 22, roll: 6, elbow: -28)
            $0.arm(.left, pitch: -24, roll: 6, elbow: -28)
            $0.pelvis = SIMD3(0, -0.012, 0)
        }
        let passLeft = standing.with {
            $0.leg(.right, hip: -4, knee: 4)
            $0.leg(.left, hip: -12, knee: 48)
            $0.arms(pitch: 0, roll: 6, elbow: -28)
            $0.pelvis = SIMD3(0, 0.008, 0)
        }
        return DemoMotion(posture: .standing, keys: [leftStep, passRight, rightStep, passLeft], seconds: 1.3,
                          cyclic: true, still: 0, plant: .height)
    }

    static func cycle() -> DemoMotion {
        func pedal(_ phase: Int) -> DemoPose {
            // Four points round the crank; the right leg is half a turn behind the left.
            let hips: [Float] = [-104, -92, -76, -92]
            let knees: [Float] = [112, 78, 44, 78]
            return seated.with {
                $0.spine(pitch: -22)
                $0.arms(pitch: -26, roll: 14, elbow: -24)
                $0.leg(.left, hip: hips[phase], knee: knees[phase])
                $0.leg(.right, hip: hips[(phase + 2) % 4], knee: knees[(phase + 2) % 4])
            }
        }
        return DemoMotion(posture: .seated, keys: (0..<4).map(pedal), seconds: 1.6, cyclic: true, props: [.bench(back: true)],
                          still: 0)
    }

    // MARK: Mobility

    static func catCow() -> DemoMotion {
        let round = seated.with {
            $0.spine(pitch: 20)
            $0.angles[.neck] = SIMD3(18, 0, 0)
        }
        let arch = seated.with {
            $0.spine(pitch: -12)
            $0.angles[.neck] = SIMD3(-14, 0, 0)
        }
        return DemoMotion(posture: .seated, keys: [round, arch], seconds: 4.4, props: [.bench(back: false)], still: 0)
    }

    static func trunkRotation() -> DemoMotion {
        let crossed: (inout DemoPose) -> Void = { $0.arms(pitch: -42, roll: 2, yaw: -72, elbow: -112) }
        let left = seated.with(crossed).with { $0.spine(yaw: 30) }
        let right = seated.with(crossed).with { $0.spine(yaw: -30) }
        return DemoMotion(posture: .seated, keys: [left, right], seconds: 4.4, props: [.bench(back: false)], still: 0)
    }

    static func chestStretch() -> DemoMotion {
        // Pitch -90 makes roll swing the upper arm round level with the shoulder (past 90 is
        // behind it) with the forearm pointing up: forearms on the door frame.
        let side = standing.with { $0.arms(pitch: -90, roll: 94, elbow: -92) }
        let open = standing.with {
            $0.arms(pitch: -90, roll: 114, elbow: -92)
            $0.spine(pitch: -6)
            $0.pelvis = SIMD3(0, 0, 0.025)
        }
        return DemoMotion(posture: .standing, keys: [side, open], seconds: 4.4, still: 1)
    }

    static func calfStretch() -> DemoMotion {
        let lean = standing.with {
            $0.leg(.left, hip: -28, knee: 28)
            $0.leg(.right, hip: 16, knee: 0, ankle: -8)
            $0.spine(pitch: 14)
            $0.arms(pitch: -78, roll: 8, elbow: -12)
            $0.pelvis = SIMD3(0, -0.02, 0.02)
        }
        let deeper = lean.with {
            $0.leg(.left, hip: -30, knee: 38)
            $0.spine(pitch: 18)
            $0.pelvis = SIMD3(0, -0.035, 0.05)
        }
        return DemoMotion(posture: .standing, keys: [lean, deeper], seconds: 4.4, props: [.wall], still: 1)
    }

    static func hipFlexorStretch() -> DemoMotion {
        let lunge = standing.with {
            $0.leg(.left, hip: -46, knee: 72)
            $0.leg(.right, hip: 28, knee: 18)
            $0.spine(pitch: -4)
            $0.arms(pitch: 6, roll: 30, elbow: -70)
            $0.pelvis = SIMD3(0, -0.08, 0)
        }
        let deeper = lunge.with {
            $0.leg(.left, hip: -46, knee: 84)
            $0.leg(.right, hip: 36, knee: 18)
            $0.pelvis = SIMD3(0, -0.1, 0.04)
        }
        return DemoMotion(posture: .standing, keys: [lunge, deeper], seconds: 4.4, still: 1)
    }

    static func hamstringStretch() -> DemoMotion {
        let sit = seated.with {
            $0.leg(.right, hip: -90, knee: 6)
            $0.spine(pitch: 10)
            $0.arms(pitch: -58, roll: 8, elbow: -12)
        }
        let reach = sit.with {
            $0.spine(pitch: 34)
            $0.arms(pitch: -76, roll: 8, elbow: -6)
        }
        return DemoMotion(posture: .seated, keys: [sit, reach], seconds: 4.4, props: [.bench(back: false)], still: 1)
    }

    static func ankleCircles() -> DemoMotion {
        let ankle: [SIMD3<Float>] = [SIMD3(22, 0, 0), SIMD3(0, 0, -18), SIMD3(-20, 0, 0), SIMD3(0, 0, 18)]
        let keys = ankle.map { a in
            seated.with {
                $0.leg(.right, hip: -94, knee: 44)
                $0.angles[.ankleR] = a
            }
        }
        return DemoMotion(posture: .seated, keys: keys, seconds: 3.2, cyclic: true, props: [.bench(back: false)], still: 0)
    }

    static func breathe(seated isSeated: Bool) -> DemoMotion {
        let rest = isSeated ? seated : standing
        let inhale = rest.with {
            $0.spine(pitch: -3)
            $0.angles[.neck] = SIMD3(-5, 0, 0)
            $0.pelvis = rest.pelvis + SIMD3(0, 0.006, 0)
        }
        return DemoMotion(posture: isSeated ? .seated : .standing, keys: [rest, inhale], seconds: 5.0,
                          props: isSeated ? [.bench(back: false)] : [], still: 1)
    }
}
