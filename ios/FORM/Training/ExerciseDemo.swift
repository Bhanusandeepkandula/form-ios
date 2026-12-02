import SwiftUI
import SceneKit
import simd
import FormCore

// The exercise demonstration at the top of an exercise's detail: a clay figure doing the
// movement in a slow loop while the view circles it, the worked muscles glowing (warm for the
// main ones, blue for the helpers), with a legend underneath.

/// Glow colours for the worked muscles.
enum ExerciseDemoGlow {
    /// In the 3D scene: muscles the exercise mainly works.
    static let primaryScene = SIMD3<Float>(1, 0.353, 0.235)        // #FF5A3C
    /// In the 3D scene: muscles that help.
    static let secondaryScene = SIMD3<Float>(0.235, 0.486, 1)      // #3C7CFF
    /// Legend icons: the same hues at a contrast that holds on the card.
    static var primary: Color { Color(light: 0xE5482A, dark: 0xFF7A5C) }
    static var secondary: Color { Color(light: 0x2F6AE6, dark: 0x7AA6FF) }
}

// MARK: - Card

/// About 300 pt of 3D figure with the muscle legend under it. One accessibility element: the
/// exercise and the muscles it works. Holds a still mid-rep pose with Reduce Motion; pauses in
/// Low Power Mode and when scrolled away.
struct ExerciseDemoCard: View {
    let exercise: Exercise
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = true

    var body: some View {
        VStack(spacing: Space.xs) {
            ExerciseDemoSceneView(exercise: exercise, still: reduceMotion,
                                  isActive: isVisible && !LowPowerMode.shared.isOn)
                .frame(height: 300)
                .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
                .onAppear { isVisible = true }
                .onDisappear { isVisible = false }
            ExerciseMuscleLegend(exercise: exercise)
                .padding(.horizontal, Space.s)
                .padding(.bottom, Space.m)
        }
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.elevated))
        .tone(.panel)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Self.accessibilityText(exercise))
        .accessibilityIdentifier("exercise.demo")
    }

    /// "Seated chest press demonstration. Works chest; also triceps and shoulders."
    static func accessibilityText(_ exercise: Exercise) -> String {
        func list(_ muscles: [MuscleGroup]) -> String {
            let names = muscles.map { $0.title.lowercased() }
            guard names.count > 1 else { return names.first ?? "" }
            return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
        let primary = exercise.primaryMuscles
        let secondary = exercise.secondaryMuscles.filter { !primary.contains($0) }
        var text = "\(exercise.name) demonstration."
        if !primary.isEmpty {
            text += " Works \(list(primary))"
            if !secondary.isEmpty { text += "; also \(list(secondary))" }
            text += "."
        }
        return text
    }
}

/// The worked muscles in a row, main ones first: an icon in the glow colour over the name.
struct ExerciseMuscleLegend: View {
    let exercise: Exercise
    @Environment(\.surfaceTone) private var tone

    private struct Item: Identifiable {
        let muscle: MuscleGroup
        let isPrimary: Bool
        var id: MuscleGroup { muscle }
    }

    private var items: [Item] {
        let primary = exercise.primaryMuscles
        return primary.map { Item(muscle: $0, isPrimary: true) }
            + exercise.secondaryMuscles.filter { !primary.contains($0) }.map { Item(muscle: $0, isPrimary: false) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.xs) {
            ForEach(items) { item in
                VStack(spacing: Space.xxs) {
                    Image(systemName: item.muscle.demoSymbol)
                        .textStyle(.sectionTitle)
                        .foregroundStyle(item.isPrimary ? ExerciseDemoGlow.primary : ExerciseDemoGlow.secondary)
                        .frame(height: 28)
                    Text(item.muscle.title)
                        .textStyle(.caption)
                        .foregroundStyle(tone.ink2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

extension MuscleGroup {
    /// SF Symbols has no anatomy, so each muscle gets the movement that works it.
    var demoSymbol: String {
        switch self {
        case .chest: "figure.arms.open"
        case .back: "figure.rower"
        case .shoulders: "figure.strengthtraining.functional"
        case .biceps: "dumbbell.fill"
        case .triceps: "figure.strengthtraining.traditional"
        case .core: "figure.core.training"
        case .glutes: "figure.step.training"
        case .quads: "figure.stairs"
        case .hamstrings: "figure.flexibility"
        case .calves: "shoe.fill"
        case .hips: "figure.pilates"
        case .heart: "heart.fill"
        case .fullBody: "figure.mixed.cardio"
        }
    }
}

// MARK: - SceneKit view

/// A frozen moment, for the debug gallery: where in the loop and which way the figure faces.
struct DemoFreeze: Equatable {
    var phase: Float
    var angle: Float
}

struct ExerciseDemoSceneView: UIViewRepresentable {
    let exercise: Exercise
    var still = false
    var isActive = true
    var freeze: DemoFreeze? = nil

    func makeCoordinator() -> ExerciseDemoScene { ExerciseDemoScene() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        context.coordinator.attach(to: view)
        context.coordinator.update(exercise: exercise, still: still, isActive: isActive, freeze: freeze)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.update(exercise: exercise, still: still, isActive: isActive, freeze: freeze)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: ExerciseDemoScene) {
        view.isPlaying = false
        view.scene?.isPaused = true
    }
}

/// Owns the scene: lights and camera, a turntable that circles the figure, the jointed figure,
/// its props and a soft shadow.
@MainActor
final class ExerciseDemoScene {
    private let scene = SCNScene()
    private let turntable = SCNNode()
    private let cameraNode = SCNNode()
    private var stage = SCNNode()
    private var body: DemoBody.Built?
    private weak var view: SCNView?
    private var built: (id: String, still: Bool, freeze: DemoFreeze?)?

    /// Seconds for one turn of the view.
    private static let orbitSeconds: TimeInterval = 26

    func attach(to view: SCNView) {
        self.view = view
        view.scene = scene
        view.backgroundColor = .clear
        view.isOpaque = false
        scene.background.contents = UIColor.clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true

        let camera = SCNCamera()
        camera.fieldOfView = 24
        camera.zNear = 0.1
        camera.zFar = 20
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)
        view.pointOfView = cameraNode

        addLights()
        scene.rootNode.addChildNode(turntable)
    }

    func update(exercise: Exercise, still: Bool, isActive: Bool, freeze: DemoFreeze?) {
        if built?.id != exercise.id || built?.still != still || built?.freeze != freeze {
            built = (exercise.id, still, freeze)
            build(exercise, still: still || freeze != nil, freeze: freeze)
        }
        let playing = isActive && !still && freeze == nil
        scene.isPaused = !playing
        view?.isPlaying = playing
    }

    // MARK: Building

    private func build(_ exercise: Exercise, still: Bool, freeze: DemoFreeze?) {
        stage.removeFromParentNode()
        stage = SCNNode()
        turntable.removeAllActions()

        let motion = DemoMotions.motion(for: exercise)
        let homes = motion.homes()
        let base = DemoRig.base(motion.posture)
        let posture = SCNNode()
        posture.simdTransform = base
        stage.addChildNode(posture)

        let glow = DemoGlowMap(exercise: exercise)
        let figure = DemoBody.build(in: posture, glow: glow)
        body = figure

        // The props and the framing come from the pose itself.
        let times = motion.keyTimes
        let first = motion.sample(at: times[0], homes: homes)
        let firstFrame = DemoRig.solve(first, base: base)
        let peakTime = times[min(1, motion.keys.count - 1)]
        let peakFrame = DemoRig.solve(motion.sample(at: peakTime, homes: homes), base: base)
        DemoProps.add(motion.props, first: firstFrame, peak: peakFrame, figure: figure, to: stage)

        // Frame every moment of the loop so nothing leaves the picture.
        let frames = stride(from: Float(0), to: 1, by: 1 / 12).map { DemoRig.solve(motion.sample(at: $0, homes: homes), base: base) }
        var points = frames.flatMap(\.outline)
        points += DemoProps.outline(motion.props, first: firstFrame, peak: peakFrame)
        let low = points.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let high = points.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        let centre = SIMD3<Float>((low.x + high.x) / 2, 0, (low.z + high.z) / 2)
        stage.simdPosition = -centre
        let reach = points.map { simd_length(SIMD2($0.x - centre.x, $0.z - centre.z)) }.max() ?? 0.4
        addShadow(under: firstFrame, centre: centre)
        frame(bottom: max(0, low.y), top: high.y, reach: reach, posture: motion.posture)

        turntable.addChildNode(stage)
        turntable.simdEulerAngles = SIMD3(0, freeze?.angle ?? motion.startAngle, 0)

        let restPhase = freeze?.phase ?? times[min(motion.still, motion.keys.count - 1)]
        apply(motion.sample(at: restPhase, homes: homes))
        if still {
            for material in figure.glowMaterials { material.emission.intensity = 0.85 }
            return
        }
        animate(motion, homes: homes)
        for material in figure.glowMaterials {
            material.emission.intensity = 0.85
            let pulse = CABasicAnimation(keyPath: "emission.intensity")
            pulse.fromValue = 0.55
            pulse.toValue = 1.0
            pulse.duration = 1.2
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            material.addAnimation(pulse, forKey: "pulse")
        }
        let turn = SCNAction.rotateBy(x: 0, y: -2 * .pi, z: 0, duration: Self.orbitSeconds)
        turntable.runAction(.repeatForever(turn), forKey: "orbit")
    }

    /// Fits the figure's whole loop, circling, in the view: the camera looks a little down at a
    /// standing figure and more steeply at one lying down.
    private func frame(bottom: Float, top: Float, reach: Float, posture: DemoPosture) {
        let elevation: Float = switch posture {
        case .standing: 0.12
        case .seated: 0.16
        case .supine: 0.3
        }
        let halfFOV = Float(24 * Double.pi / 360)
        let aspect: Float = 1.15
        let height = top - bottom
        let fitHeight = (height / 2 + 0.06) / tan(halfFOV) * cos(elevation) + reach * sin(elevation)
        let fitWidth = (reach + 0.06) / tan(atan(tan(halfFOV) * aspect)) + reach
        let distance = max(fitHeight + reach * 0.6, fitWidth, 2.2)
        let target = SIMD3<Float>(0, bottom + height / 2, 0)
        cameraNode.simdPosition = target + SIMD3(0, sin(elevation), cos(elevation)) * distance
        cameraNode.simdLook(at: target)
    }

    private func addShadow(under frame: DemoRig.Frame, centre: SIMD3<Float>) {
        let footprint = frame.outline.map { SIMD2($0.x - centre.x, $0.z - centre.z) }
        let width = (footprint.map { abs($0.x) }.max() ?? 0.2) * 2 + 0.3
        let depth = (footprint.map { abs($0.y) }.max() ?? 0.2) * 2 + 0.3
        let plane = SCNPlane(width: CGFloat(width), height: CGFloat(depth))
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = DemoTextures.shadow
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        plane.firstMaterial = m
        let node = SCNNode(geometry: plane)
        node.simdEulerAngles = SIMD3(-.pi / 2, 0, 0)
        node.simdPosition = SIMD3(centre.x + 0.03, 0.002, centre.z)
        node.renderingOrder = -1
        node.castsShadow = false
        stage.addChildNode(node)
    }

    // MARK: Motion

    private func apply(_ sample: DemoSample) {
        guard let body else { return }
        for (joint, node) in body.joints {
            node.simdOrientation = sample.rotations[joint] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        }
        body.pelvis.simdPosition = DemoRig.pelvisRest + sample.pelvis
    }

    /// One keyframe track per joint, sampled at 30 per second from the motion with the feet
    /// planted, so the loop runs on SceneKit's clock with no per-frame work.
    private func animate(_ motion: DemoMotion, homes: [DemoSide: SIMD3<Float>]) {
        guard let body else { return }
        let count = max(24, Int(motion.seconds * 30))
        let samples = (0...count).map { motion.sample(at: Float($0) / Float(count), homes: homes) }
        let keyTimes = (0...count).map { NSNumber(value: Double($0) / Double(count)) }

        func track(_ keyPath: String, _ values: [NSValue]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: keyPath)
            a.values = values
            a.keyTimes = keyTimes
            a.duration = motion.seconds
            a.repeatCount = .infinity
            a.calculationMode = .linear
            a.isRemovedOnCompletion = false
            return a
        }

        for (joint, node) in body.joints {
            var previous: simd_quatf?
            var moves = false
            let values: [NSValue] = samples.map { sample in
                var q = sample.rotations[joint] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
                if let p = previous {
                    if simd_dot(p.vector, q.vector) < 0 { q = simd_quatf(vector: -q.vector) }
                    if simd_distance(p.vector, q.vector) > 0.0005 { moves = true }
                }
                previous = q
                return NSValue(scnVector4: SCNVector4(q.imag.x, q.imag.y, q.imag.z, q.real))
            }
            node.removeAllAnimations()
            if moves { node.addAnimation(track("orientation", values), forKey: "demo") }
        }

        let positions = samples.map { DemoRig.pelvisRest + $0.pelvis }
        body.pelvis.removeAllAnimations()
        if positions.contains(where: { simd_distance($0, positions[0]) > 0.0005 }) {
            let values = positions.map { NSValue(scnVector3: SCNVector3($0.x, $0.y, $0.z)) }
            body.pelvis.addAnimation(track("position", values), forKey: "demo")
        }
    }

    // MARK: Lights

    /// The 3D body model's lighting, without its shadow map: a soft blob under the figure is
    /// enough and much lighter.
    private func addLights() {
        func light(_ type: SCNLight.LightType, intensity: CGFloat, temperature: CGFloat = 6500,
                   from position: SIMD3<Float>? = nil) {
            let light = SCNLight()
            light.type = type
            light.intensity = intensity
            light.temperature = temperature
            let node = SCNNode()
            node.light = light
            if let position {
                node.simdPosition = position
                node.simdLook(at: SIMD3(0, 0.5, 0))
            }
            scene.rootNode.addChildNode(node)
        }
        light(.directional, intensity: 950, temperature: 5600, from: SIMD3(1.1, 2.6, 1.8))
        light(.directional, intensity: 380, temperature: 7400, from: SIMD3(-2, 0.9, 1.4))
        light(.directional, intensity: 750, temperature: 6000, from: SIMD3(0.6, 1.6, -2.4))
        light(.ambient, intensity: 300)
    }
}

// MARK: - Rig

/// The figure's proportions (metres, for a figure about 1 m tall) and its forward kinematics.
/// A toy's build: a big round head on the shoulders, thick rounded limbs, ball hands.
enum DemoRig {
    static let ankleHeight: Float = 0.05
    static let shin: Float = 0.19
    static let thigh: Float = 0.2
    static let pelvisRest = SIMD3<Float>(0, ankleHeight + shin + thigh + 0.04, 0)
    static let upperArm: Float = 0.15
    static let forearm: Float = 0.15
    static let handRadius: Float = 0.046
    static let headCentre = SIMD3<Float>(0, 0.115, 0)
    static let headRadius: Float = 0.125
    /// The foot, in the ankle's frame.
    static let footCentre = SIMD3<Float>(0, -0.02, 0.028)
    static let footRadii = SIMD3<Float>(0.05, 0.03, 0.072)

    /// Where a joint sits in its parent (the pelvis for the spine and hips).
    static func offset(_ joint: DemoJoint) -> SIMD3<Float> {
        switch joint {
        case .root: .zero
        case .spine: SIMD3(0, 0.04, 0)
        case .neck: SIMD3(0, 0.26, 0)
        case .shoulderL: SIMD3(0.15, 0.2, 0)
        case .shoulderR: SIMD3(-0.15, 0.2, 0)
        case .elbowL, .elbowR: SIMD3(0, -upperArm, 0)
        case .hipL: SIMD3(0.078, -0.04, 0)
        case .hipR: SIMD3(-0.078, -0.04, 0)
        case .kneeL, .kneeR: SIMD3(0, -thigh, 0)
        case .ankleL, .ankleR: SIMD3(0, -shin, 0)
        }
    }

    /// Lying down turns the figure onto its back, head away from the camera, resting on the floor.
    static func base(_ posture: DemoPosture) -> simd_float4x4 {
        guard posture == .supine else { return matrix_identity_float4x4 }
        return translation(SIMD3(0, 0.112, 0.5)) * simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)))
    }

    /// SceneKit's order: roll (z), then yaw (y), then pitch (x). Degrees in.
    static func quaternion(_ degrees: SIMD3<Float>) -> simd_quatf {
        let r = degrees * (.pi / 180)
        return simd_quatf(angle: r.x, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: r.y, axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: r.z, axis: SIMD3(0, 0, 1))
    }

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    struct Frame {
        var joints: [DemoJoint: simd_float4x4]
        var pelvis: simd_float4x4

        func point(_ joint: DemoJoint, _ local: SIMD3<Float>) -> SIMD3<Float> {
            let p = (joints[joint] ?? matrix_identity_float4x4) * SIMD4(local, 1)
            return SIMD3(p.x, p.y, p.z)
        }

        func hand(_ side: DemoSide) -> SIMD3<Float> {
            point(side == .left ? .elbowL : .elbowR, SIMD3(0, -DemoRig.forearm, 0))
        }

        func ankle(_ side: DemoSide) -> SIMD3<Float> { point(side == .left ? .ankleL : .ankleR, .zero) }

        /// The ankle's spot on the floor plan with the height of the lowest point of the sole.
        func sole(_ side: DemoSide) -> SIMD3<Float> {
            let joint: DemoJoint = side == .left ? .ankleL : .ankleR
            let heel = point(joint, SIMD3(0, -0.04, -0.027))
            let middle = point(joint, SIMD3(0, -0.05, 0.028))
            let toe = point(joint, SIMD3(0, -0.04, 0.083))
            let a = self.ankle(side)
            return SIMD3(a.x, min(heel.y, middle.y, toe.y), a.z)
        }

        /// Points around the figure's extremes, for framing.
        var outline: [SIMD3<Float>] {
            let head = point(.neck, DemoRig.headCentre)
            let r = DemoRig.headRadius
            var points = [head + SIMD3(0, r, 0), head + SIMD3(r, 0, 0), head - SIMD3(r, 0, 0),
                          head + SIMD3(0, 0, r), head - SIMD3(0, 0, r)]
            for side in [DemoSide.left, .right] {
                points += [hand(side), point(side == .left ? .elbowL : .elbowR, .zero)]
                points += [point(side == .left ? .ankleL : .ankleR, SIMD3(0, -0.05, 0.1)), sole(side)]
                points.append(point(side == .left ? .kneeL : .kneeR, .zero))
            }
            points += [point(.spine, SIMD3(0.15, 0.2, 0)), point(.spine, SIMD3(-0.15, 0.2, 0)),
                       point(.spine, SIMD3(0, -0.1, -0.1)), point(.spine, SIMD3(0, 0.28, 0))]
            return points
        }
    }

    /// World transforms of every joint for a sample.
    static func solve(_ sample: DemoSample, base: simd_float4x4) -> Frame {
        func local(_ joint: DemoJoint) -> simd_float4x4 {
            translation(offset(joint)) * simd_float4x4(sample.rotations[joint] ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        }
        var j: [DemoJoint: simd_float4x4] = [:]
        let root = base * local(.root)
        j[.root] = root
        let pelvis = root * translation(pelvisRest + sample.pelvis)
        let spine = pelvis * local(.spine)
        j[.spine] = spine
        j[.neck] = spine * local(.neck)
        for (shoulder, elbow) in [(DemoJoint.shoulderL, DemoJoint.elbowL), (.shoulderR, .elbowR)] {
            let s = spine * local(shoulder)
            j[shoulder] = s
            j[elbow] = s * local(elbow)
        }
        for (hip, knee, ankle) in [(DemoJoint.hipL, DemoJoint.kneeL, DemoJoint.ankleL), (.hipR, .kneeR, .ankleR)] {
            let h = pelvis * local(hip)
            j[hip] = h
            let k = h * local(knee)
            j[knee] = k
            j[ankle] = k * local(ankle)
        }
        return Frame(joints: j, pelvis: pelvis)
    }
}

// MARK: - Sampling

struct DemoSample {
    var rotations: [DemoJoint: simd_quatf]
    var pelvis: SIMD3<Float>
}

extension DemoMotion {
    var keyTimes: [Float] { times ?? (0...keys.count).map { Float($0) / Float(keys.count) } }

    /// Where the circling view starts: three-quarter on, so the figure reads as 3D at once, and
    /// nearer side on when a wall or counter would stand in front.
    var startAngle: Float {
        if props.contains(where: { [.wall, .counter, .handBench].contains($0) }) { return -1.15 }
        return posture == .supine ? -0.85 : -0.6
    }

    /// Where each sole rests in the first key, the lowest on the floor. A foot within a few
    /// centimetres of the floor counts as on it, so a walk keeps both feet down.
    func homes() -> [DemoSide: SIMD3<Float>] {
        guard planting != .none else { return [:] }
        let frame = DemoRig.solve(raw(at: keyTimes[0]), base: matrix_identity_float4x4)
        let left = frame.sole(.left), right = frame.sole(.right)
        let floor = min(left.y, right.y)
        func home(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let y = p.y - floor
            return SIMD3(p.x, y < 0.03 ? 0 : y, p.z)
        }
        return [.left: home(left), .right: home(right)]
    }

    /// The pose `phase` of the way through the loop (0 to 1), with the feet planted.
    func sample(at phase: Float, homes: [DemoSide: SIMD3<Float>]) -> DemoSample {
        var s = raw(at: phase)
        guard planting != .none, let homeL = homes[.left], let homeR = homes[.right] else { return s }
        let frame = DemoRig.solve(s, base: matrix_identity_float4x4)
        let left = frame.sole(.left), right = frame.sole(.right)
        // The foot that would sink furthest below its home carries the weight.
        let needL = homeL.y - left.y, needR = homeR.y - right.y
        let (need, home, sole) = needL >= needR ? (needL, homeL, left) : (needR, homeR, right)
        s.pelvis.y += need
        if planting == .place { s.pelvis.z += home.z - sole.z }
        return s
    }

    /// Reps ease in and out of each key; cycles run as one smooth curve through them.
    private func raw(at phase: Float) -> DemoSample {
        let t = keyTimes
        let n = keys.count
        let p = phase - floor(phase)
        var i = 0
        while i < n - 1 && p >= t[i + 1] { i += 1 }
        let u = min(max((p - t[i]) / max(t[i + 1] - t[i], 0.0001), 0), 1)
        let a = keys[i], b = keys[(i + 1) % n]
        var rotations: [DemoJoint: simd_quatf] = [:]
        if cyclic {
            let before = keys[(i + n - 1) % n], after = keys[(i + 2) % n]
            for joint in DemoJoint.allCases {
                rotations[joint] = DemoRig.quaternion(catmullRom(before.angle(joint), a.angle(joint), b.angle(joint), after.angle(joint), u))
            }
            return DemoSample(rotations: rotations, pelvis: catmullRom(before.pelvis, a.pelvis, b.pelvis, after.pelvis, u))
        }
        let e = u * u * (3 - 2 * u)
        for joint in DemoJoint.allCases {
            rotations[joint] = simd_slerp(DemoRig.quaternion(a.angle(joint)), DemoRig.quaternion(b.angle(joint)), e)
        }
        return DemoSample(rotations: rotations, pelvis: simd_mix(a.pelvis, b.pelvis, SIMD3(repeating: e)))
    }

    private func catmullRom(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                            _ t: Float) -> SIMD3<Float> {
        let t2 = t * t, t3 = t2 * t
        let a = 2 * p1
        let b = (p2 - p0) * t
        let c = (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
        let d = (3 * p1 - p0 - 3 * p2 + p3) * t3
        return 0.5 * (a + b + c + d)
    }
}

// MARK: - Body

/// A rounded tube along y: hemispherical (or flattened) caps on a tapered middle, with an
/// elliptical cross-section. `box` squares the section off a little for the torso.
struct DemoCapsule {
    var top: Float
    var bottom: Float
    var topRadius: Float
    var bottomRadius: Float
    var topCap: Float
    var bottomCap: Float
    var depth: Float = 1
    var box: Float = 0

    /// `t` runs 0 at the bottom pole to 1 at the top; `theta` 0 faces forward (+z), a quarter
    /// turn faces +x.
    func point(_ t: Float, _ theta: Float) -> SIMD3<Float> {
        let length = top - bottom
        let s = t * (bottomCap + length + topCap)
        var y: Float, r: Float
        if s < bottomCap {
            let phi = -Float.pi / 2 + s / bottomCap * .pi / 2
            y = bottom + bottomCap * sin(phi)
            r = bottomRadius * cos(phi)
        } else if s < bottomCap + length {
            y = bottom + (s - bottomCap)
            r = bottomRadius + (topRadius - bottomRadius) * (y - bottom) / max(length, 0.0001)
        } else {
            let phi = min((s - bottomCap - length) / topCap, 1) * .pi / 2
            y = top + topCap * sin(phi)
            r = topRadius * cos(phi)
        }
        let square = 1 + box * pow(sin(2 * theta), 2)
        return SIMD3(r * square * sin(theta), y, r * depth * square * cos(theta))
    }

    func normal(_ t: Float, _ theta: Float) -> SIMD3<Float> {
        let h: Float = 0.002
        let tc = min(max(t, h * 2), 1 - h * 2)
        let alongT = point(tc + h, theta) - point(tc - h, theta)
        let around = point(tc, theta + h) - point(tc, theta - h)
        return simd_normalize(simd_cross(around, alongT))
    }

    /// The `t` whose ring is nearest the height `y`.
    func t(atHeight y: Float) -> Float {
        var best: Float = 0.5, bestGap = Float.infinity
        for i in 0...200 {
            let t = Float(i) / 200
            let gap = abs(point(t, 0).y - y)
            if gap < bestGap { bestGap = gap; best = t }
        }
        return best
    }
}

/// The figure's rounded parts that can glow, each a `DemoCapsule` in its joint's frame.
enum DemoPart: CaseIterable, Hashable {
    case torso, upperArmL, upperArmR, forearmL, forearmR, thighL, thighR, shinL, shinR

    var side: DemoSide? {
        switch self {
        case .upperArmL, .forearmL, .thighL, .shinL: .left
        case .upperArmR, .forearmR, .thighR, .shinR: .right
        case .torso: nil
        }
    }

    var shape: DemoCapsule {
        switch self {
        case .torso:
            DemoCapsule(top: 0.2, bottom: -0.03, topRadius: 0.152, bottomRadius: 0.13, topCap: 0.085, bottomCap: 0.09,
                        depth: 0.64, box: 0.06)
        case .upperArmL, .upperArmR:
            DemoCapsule(top: 0, bottom: -DemoRig.upperArm, topRadius: 0.056, bottomRadius: 0.046, topCap: 0.056, bottomCap: 0.046)
        case .forearmL, .forearmR:
            // Narrower than the upper arm's end at the elbow, so the two never share a surface.
            DemoCapsule(top: 0, bottom: -0.12, topRadius: 0.041, bottomRadius: 0.037, topCap: 0.041, bottomCap: 0.037)
        case .thighL, .thighR:
            DemoCapsule(top: 0, bottom: -DemoRig.thigh, topRadius: 0.07, bottomRadius: 0.056, topCap: 0.07, bottomCap: 0.056)
        case .shinL, .shinR:
            DemoCapsule(top: 0, bottom: -DemoRig.shin, topRadius: 0.05, bottomRadius: 0.044, topCap: 0.05, bottomCap: 0.044)
        }
    }

    var detail: (rings: Int, segments: Int) {
        switch self {
        case .torso: (34, 44)
        default: (28, 30)
        }
    }
}

/// Soft glow spots on the parts for the exercise's muscles, and the textures they make.
struct DemoGlowMap {
    struct Spot {
        var part: DemoPart
        var centre: SIMD3<Float>
        var size: Float
        var strength: Float
        var isPrimary: Bool
    }

    private(set) var spots: [Spot] = []

    init(exercise: Exercise) {
        let primary = exercise.primaryMuscles
        for muscle in primary { add(muscle, primary: true, strength: 1) }
        for muscle in exercise.secondaryMuscles where !primary.contains(muscle) { add(muscle, primary: false, strength: 1) }
    }

    func spots(on part: DemoPart) -> [Spot] { spots.filter { $0.part == part } }

    /// A spot on a part's surface at height `y` (in the part's frame) facing `angle` degrees
    /// round from the front; positive angles face the figure's left. `mirrored` adds the right
    /// side's twin.
    private mutating func spot(_ part: DemoPart, y: Float, angle: Float, size: Float, strength: Float, primary: Bool,
                               mirrored: Bool = true) {
        func place(_ part: DemoPart, _ degrees: Float) {
            let shape = part.shape
            let centre = shape.point(shape.t(atHeight: y), degrees * .pi / 180)
            spots.append(Spot(part: part, centre: centre, size: size, strength: strength, isPrimary: primary))
        }
        place(part, angle)
        guard mirrored else { return }
        switch part {
        case .torso: if angle != 0 && angle != 180 { place(part, -angle) }
        case .upperArmL: place(.upperArmR, -angle)
        case .forearmL: place(.forearmR, -angle)
        case .thighL: place(.thighR, -angle)
        case .shinL: place(.shinR, -angle)
        default: break
        }
    }

    private mutating func add(_ muscle: MuscleGroup, primary: Bool, strength s: Float) {
        switch muscle {
        case .chest:
            spot(.torso, y: 0.16, angle: 34, size: 0.085, strength: s, primary: primary)
        case .back:
            spot(.torso, y: 0.15, angle: 148, size: 0.09, strength: s, primary: primary)
            spot(.torso, y: 0.04, angle: 180, size: 0.08, strength: s * 0.8, primary: primary)
        case .shoulders:
            spot(.upperArmL, y: -0.01, angle: 60, size: 0.075, strength: s, primary: primary)
            spot(.torso, y: 0.21, angle: 68, size: 0.055, strength: s * 0.7, primary: primary)
        case .biceps:
            spot(.upperArmL, y: -0.08, angle: 0, size: 0.08, strength: s, primary: primary)
            spot(.forearmL, y: -0.02, angle: 10, size: 0.05, strength: s * 0.6, primary: primary)
        case .triceps:
            spot(.upperArmL, y: -0.08, angle: 180, size: 0.075, strength: s, primary: primary)
        case .core:
            spot(.torso, y: 0.04, angle: 0, size: 0.09, strength: s, primary: primary)
            spot(.torso, y: 0.06, angle: 62, size: 0.065, strength: s * 0.75, primary: primary)
        case .glutes:
            spot(.torso, y: -0.06, angle: 136, size: 0.085, strength: s, primary: primary)
            spot(.thighL, y: 0.02, angle: 160, size: 0.06, strength: s * 0.7, primary: primary)
        case .quads:
            spot(.thighL, y: -0.1, angle: 10, size: 0.1, strength: s, primary: primary)
        case .hamstrings:
            spot(.thighL, y: -0.11, angle: 180, size: 0.1, strength: s, primary: primary)
        case .calves:
            spot(.shinL, y: -0.06, angle: 180, size: 0.08, strength: s, primary: primary)
        case .hips:
            spot(.torso, y: -0.04, angle: 84, size: 0.075, strength: s, primary: primary)
            spot(.thighL, y: -0.02, angle: 90, size: 0.06, strength: s * 0.7, primary: primary)
        case .heart:
            spot(.torso, y: 0.15, angle: 14, size: 0.07, strength: s, primary: primary, mirrored: false)
            spot(.torso, y: 0.14, angle: 38, size: 0.08, strength: s * 0.6, primary: primary)
        case .fullBody:
            for m in [MuscleGroup.quads, .hamstrings, .glutes, .calves, .shoulders, .back] {
                add(m, primary: primary, strength: s * 0.4)
            }
        }
    }

    /// Diffuse (clay tinted at the spots) and emission (the glow alone) for one part, in the
    /// part's mesh texture layout: columns round from the front, rows down from the top.
    @MainActor
    func textures(for part: DemoPart) -> (diffuse: CGImage, emission: CGImage)? {
        let spots = spots(on: part)
        guard !spots.isEmpty else { return nil }
        let shape = part.shape
        let width = 64, height = 64
        var diffuse = [UInt8](repeating: 255, count: width * height * 4)
        var emission = [UInt8](repeating: 255, count: width * height * 4)
        let clay = DemoTextures.clay
        for row in 0..<height {
            let t = 1 - (Float(row) + 0.5) / Float(height)
            for column in 0..<width {
                let theta = (Float(column) + 0.5) / Float(width) * 2 * .pi
                let p = shape.point(t, theta)
                var warm: Float = 0, cool: Float = 0
                for spot in spots {
                    let d = simd_distance(p, spot.centre) / spot.size
                    let w = exp(-2.2 * d * d) * spot.strength
                    if spot.isPrimary { warm = max(warm, w) } else { cool = max(cool, w) }
                }
                let total = min(warm + cool, 1)
                let hue = total > 0
                    ? (ExerciseDemoGlow.primaryScene * warm + ExerciseDemoGlow.secondaryScene * cool) / max(warm + cool, 0.0001)
                    : clay
                let tint = clay + (hue - clay) * (total * 0.8)
                let glow = hue * total
                let i = (row * width + column) * 4
                for c in 0..<3 {
                    diffuse[i + c] = UInt8(min(max(tint[c], 0), 1) * 255)
                    emission[i + c] = UInt8(min(max(glow[c], 0), 1) * 255)
                }
            }
        }
        guard let d = DemoTextures.image(diffuse, width: width, height: height),
              let e = DemoTextures.image(emission, width: width, height: height) else { return nil }
        return (d, e)
    }
}

@MainActor
enum DemoTextures {
    /// The clay colour, sRGB 0 to 1.
    static let clay = SIMD3<Float>(0.93, 0.92, 0.9)

    static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        let data = Data(bytes) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A round, soft-edged shadow: black fading to clear.
    static let shadow: CGImage? = {
        let size = 128
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Float(x) + 0.5) / Float(size) * 2 - 1
                let dy = (Float(y) + 0.5) / Float(size) * 2 - 1
                let r = min(sqrt(dx * dx + dy * dy), 1)
                let fall = 1 - r * r * (3 - 2 * r)
                let alpha = UInt8(fall * fall * 0.26 * 255)
                // Premultiplied black: only alpha.
                bytes[(y * size + x) * 4 + 3] = alpha
            }
        }
        let data = Data(bytes) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()
}

@MainActor
enum DemoBody {
    struct Built {
        var joints: [DemoJoint: SCNNode]
        var pelvis: SCNNode
        var hands: [DemoSide: SCNNode]
        var glowMaterials: [SCNMaterial]
    }

    static func clay() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.93, green: 0.92, blue: 0.9, alpha: 1)
        m.roughness.contents = 0.78
        m.metalness.contents = 0.0
        return m
    }

    static func build(in parent: SCNNode, glow: DemoGlowMap) -> Built {
        let clay = clay()
        var glowMaterials: [SCNMaterial] = []
        var joints: [DemoJoint: SCNNode] = [:]
        for joint in DemoJoint.allCases {
            let node = SCNNode()
            node.simdPosition = DemoRig.offset(joint)
            joints[joint] = node
        }
        func joint(_ j: DemoJoint) -> SCNNode { joints[j] ?? SCNNode() }

        let pelvis = SCNNode()
        pelvis.simdPosition = DemoRig.pelvisRest
        parent.addChildNode(joint(.root))
        joint(.root).addChildNode(pelvis)
        pelvis.addChildNode(joint(.spine))
        joint(.spine).addChildNode(joint(.neck))
        for side in [DemoSide.left, .right] {
            let l = side == .left
            joint(.spine).addChildNode(joint(l ? .shoulderL : .shoulderR))
            joint(l ? .shoulderL : .shoulderR).addChildNode(joint(l ? .elbowL : .elbowR))
            pelvis.addChildNode(joint(l ? .hipL : .hipR))
            joint(l ? .hipL : .hipR).addChildNode(joint(l ? .kneeL : .kneeR))
            joint(l ? .kneeL : .kneeR).addChildNode(joint(l ? .ankleL : .ankleR))
        }

        func attach(_ part: DemoPart, to node: SCNNode) {
            let detail = part.detail
            let geometry = mesh(part.shape, rings: detail.rings, segments: detail.segments)
            if let textures = glow.textures(for: part) {
                let m = DemoBody.clay()
                m.diffuse.contents = textures.diffuse
                m.emission.contents = textures.emission
                m.emission.intensity = 0.85
                geometry.firstMaterial = m
                glowMaterials.append(m)
            } else {
                geometry.firstMaterial = clay
            }
            node.addChildNode(SCNNode(geometry: geometry))
        }
        attach(.torso, to: joint(.spine))
        attach(.upperArmL, to: joint(.shoulderL))
        attach(.upperArmR, to: joint(.shoulderR))
        attach(.forearmL, to: joint(.elbowL))
        attach(.forearmR, to: joint(.elbowR))
        attach(.thighL, to: joint(.hipL))
        attach(.thighR, to: joint(.hipR))
        attach(.shinL, to: joint(.kneeL))
        attach(.shinR, to: joint(.kneeR))

        let headShape = SCNSphere(radius: CGFloat(DemoRig.headRadius))
        headShape.segmentCount = 48
        headShape.firstMaterial = clay
        let head = SCNNode(geometry: headShape)
        head.simdPosition = DemoRig.headCentre
        joint(.neck).addChildNode(head)

        var hands: [DemoSide: SCNNode] = [:]
        for side in [DemoSide.left, .right] {
            let l = side == .left
            let ball = SCNSphere(radius: CGFloat(DemoRig.handRadius))
            ball.segmentCount = 24
            ball.firstMaterial = clay
            let hand = SCNNode(geometry: ball)
            hand.simdPosition = SIMD3(0, -DemoRig.forearm, 0)
            joint(l ? .elbowL : .elbowR).addChildNode(hand)
            hands[side] = hand

            let footShape = SCNSphere(radius: 1)
            footShape.segmentCount = 24
            footShape.firstMaterial = clay
            let foot = SCNNode(geometry: footShape)
            foot.simdPosition = DemoRig.footCentre
            foot.simdScale = DemoRig.footRadii
            joint(l ? .ankleL : .ankleR).addChildNode(foot)
        }
        return Built(joints: joints, pelvis: pelvis, hands: hands, glowMaterials: glowMaterials)
    }

    static func mesh(_ shape: DemoCapsule, rings: Int, segments: Int) -> SCNGeometry {
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for i in 0...rings {
            let t = Float(i) / Float(rings)
            for j in 0...segments {
                let u = Float(j) / Float(segments)
                let theta = u * 2 * .pi
                let p = shape.point(t, theta)
                let n = shape.normal(t, theta)
                positions.append(SCNVector3(p.x, p.y, p.z))
                normals.append(SCNVector3(n.x, n.y, n.z))
                // v runs down from the image's top row, so the top of the part is the top row.
                uvs.append(CGPoint(x: CGFloat(u), y: CGFloat(1 - t)))
            }
        }
        var indices: [UInt16] = []
        let row = segments + 1
        for i in 0..<rings {
            for j in 0..<segments {
                let a = UInt16(i * row + j), b = a + 1
                let c = UInt16((i + 1) * row + j), d = c + 1
                indices += [a, b, c, b, d, c]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals),
                                     SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
}

// MARK: - Props

@MainActor
enum DemoProps {
    private static func dark() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.17, green: 0.17, blue: 0.19, alpha: 1)
        m.roughness.contents = 0.42
        m.metalness.contents = 0.05
        return m
    }

    private static func furniture() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.74, green: 0.76, blue: 0.82, alpha: 1)
        m.roughness.contents = 0.85
        m.metalness.contents = 0.0
        return m
    }

    /// A rounded block standing on the floor (or at `bottom`), centred on `x`, `z`.
    private static func block(x: Float, z: Float, width: Float, height: Float, depth: Float, bottom: Float = 0,
                              material: SCNMaterial) -> SCNNode {
        let chamfer = min(0.03, min(width, height, depth) / 2.2)
        let box = SCNBox(width: CGFloat(width), height: CGFloat(height), length: CGFloat(depth), chamferRadius: CGFloat(chamfer))
        box.chamferSegmentCount = 4
        box.firstMaterial = material
        let node = SCNNode(geometry: box)
        node.simdPosition = SIMD3(x, bottom + height / 2, z)
        return node
    }

    /// A dumbbell along x: a short handle and two rounded black weights.
    static func dumbbell() -> SCNNode {
        let node = SCNNode()
        let material = dark()
        let handle = SCNCylinder(radius: 0.012, height: 0.13)
        handle.firstMaterial = material
        let bar = SCNNode(geometry: handle)
        bar.simdEulerAngles = SIMD3(0, 0, .pi / 2)
        node.addChildNode(bar)
        for side: Float in [-1, 1] {
            // Built 100 times larger so the path's curve stays smooth, then scaled down.
            let path = UIBezierPath(ovalIn: CGRect(x: -3.6, y: -3.6, width: 7.2, height: 7.2))
            path.flatness = 0.02
            let shape = SCNShape(path: path, extrusionDepth: 4.2)
            shape.chamferRadius = 1.3
            shape.chamferMode = .both
            shape.firstMaterial = material
            let weight = SCNNode(geometry: shape)
            weight.simdScale = SIMD3(repeating: 0.01)
            weight.simdEulerAngles = SIMD3(0, .pi / 2, 0)
            weight.simdPosition = SIMD3(side * 0.075, 0, 0)
            node.addChildNode(weight)
        }
        return node
    }

    static func add(_ props: [DemoProp], first: DemoRig.Frame, peak: DemoRig.Frame, figure: DemoBody.Built, to stage: SCNNode) {
        let wood = furniture()
        for prop in props {
            switch prop {
            case .dumbbells(let neutral):
                for side in [DemoSide.left, .right] {
                    let bell = dumbbell()
                    if neutral { bell.simdEulerAngles = SIMD3(0, .pi / 2, 0) }
                    figure.hands[side]?.addChildNode(bell)
                }
            case .gobletDumbbell:
                // Upright between the hands, carried by the chest.
                guard let spine = figure.joints[.spine], let spineWorld = first.joints[.spine] else { continue }
                let middle = (first.hand(.left) + first.hand(.right)) / 2
                let local = spineWorld.inverse * SIMD4(middle, 1)
                let bell = dumbbell()
                bell.simdEulerAngles = SIMD3(0, 0, .pi / 2)
                bell.simdPosition = SIMD3(local.x, local.y + 0.01, local.z + 0.01)
                spine.addChildNode(bell)
            case .bench(let back):
                let seat = first.point(.spine, .zero)
                let hips = (first.point(.hipL, .zero) + first.point(.hipR, .zero)) / 2
                let top = hips.y - 0.07
                stage.addChildNode(block(x: seat.x, z: seat.z + 0.02, width: 0.3, height: top, depth: 0.3, material: wood))
                if back {
                    stage.addChildNode(block(x: seat.x, z: seat.z - 0.19, width: 0.3, height: 0.34, depth: 0.06,
                                             bottom: top - 0.02, material: wood))
                }
            case .squatBox:
                let hips = (peak.point(.hipL, .zero) + peak.point(.hipR, .zero)) / 2
                let top = hips.y - 0.075
                stage.addChildNode(block(x: hips.x, z: hips.z - 0.04, width: 0.34, height: top, depth: 0.28, material: wood))
            case .step:
                let foot = first.sole(.right)
                stage.addChildNode(block(x: foot.x, z: foot.z + 0.03, width: 0.2, height: max(foot.y, 0.04), depth: 0.26,
                                         material: wood))
            case .handBench:
                let hands = (first.hand(.left) + first.hand(.right)) / 2
                let top = hands.y - DemoRig.handRadius
                stage.addChildNode(block(x: hands.x, z: hands.z + 0.02, width: 0.44, height: top, depth: 0.24, material: wood))
            case .wall:
                // See-through, and drawn after the figure, so the figure shows through it when
                // the view comes round in front.
                let hands = (first.hand(.left) + first.hand(.right)) / 2
                let wall = block(x: hands.x, z: hands.z + DemoRig.handRadius + 0.012, width: 0.9, height: 1.1, depth: 0.024,
                                 material: furniture())
                wall.opacity = 0.42
                wall.renderingOrder = 10
                stage.addChildNode(wall)
            case .counter:
                let hands = (first.hand(.left) + first.hand(.right)) / 2
                let top = hands.y - DemoRig.handRadius
                stage.addChildNode(block(x: hands.x, z: hands.z + 0.11, width: 0.56, height: top, depth: 0.3, material: wood))
            }
        }
    }

    /// Points around the props, for framing.
    static func outline(_ props: [DemoProp], first: DemoRig.Frame, peak: DemoRig.Frame) -> [SIMD3<Float>] {
        var points: [SIMD3<Float>] = []
        let hands = (first.hand(.left) + first.hand(.right)) / 2
        for prop in props {
            switch prop {
            case .wall:
                let z = hands.z + DemoRig.handRadius
                points += [SIMD3(hands.x, 1.1, z), SIMD3(hands.x + 0.45, 0, z), SIMD3(hands.x - 0.45, 0, z)]
            case .counter:
                points += [SIMD3(hands.x + 0.28, hands.y, hands.z + 0.26), SIMD3(hands.x - 0.28, hands.y, hands.z + 0.26)]
            case .handBench:
                points += [SIMD3(hands.x + 0.22, hands.y, hands.z + 0.14), SIMD3(hands.x - 0.22, hands.y, hands.z + 0.14)]
            case .bench(let back):
                let seat = first.point(.spine, .zero)
                points += [SIMD3(seat.x + 0.15, 0, seat.z + 0.17), SIMD3(seat.x - 0.15, 0, seat.z - 0.13)]
                if back { points.append(SIMD3(seat.x, seat.y + 0.2, seat.z - 0.22)) }
            default:
                break
            }
        }
        return points
    }
}

// MARK: - Debug gallery

#if DEBUG
/// Debug only: exercises' demos frozen at a few moments (start, halfway up, the peak, the peak
/// from the side), for checking poses in screenshots. Shown in place of the exercise library
/// with the `-demoGallery <first index>` launch argument.
struct ExerciseDemoGallery: View {
    let start: Int

    static var requestedStart: Int? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoGallery"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }

    var body: some View {
        let list = Array(ExerciseLibrary.all.dropFirst(start).prefix(6))
        VStack(alignment: .leading, spacing: Space.xxs) {
            ForEach(list, id: \.id) { exercise in
                let motion = DemoMotions.motion(for: exercise)
                let peak = motion.keyTimes[min(1, motion.keys.count - 1)]
                let angle = motion.startAngle
                let moments: [DemoFreeze] = [DemoFreeze(phase: 0, angle: angle), DemoFreeze(phase: peak / 2, angle: angle),
                                             DemoFreeze(phase: peak, angle: angle), DemoFreeze(phase: peak, angle: angle - 1.2)]
                Text("\(exercise.id)").textStyle(.caption)
                HStack(spacing: Space.xxs) {
                    ForEach(Array(moments.enumerated()), id: \.offset) { _, moment in
                        ExerciseDemoSceneView(exercise: exercise, freeze: moment)
                            .aspectRatio(1.18, contentMode: .fit)
                            .background(Palette.elevated)
                    }
                }
            }
        }
        .padding(.horizontal, Space.xs)
    }
}
#endif
