import SwiftUI
import SceneKit
import simd
import FormCore

/// What the 3D figure is shaped from: the same `BodySize` the 2D `BodyFigure` uses, plus the
/// upper arm. Missing values fall back to neutral proportions, never to an invented number.
struct MannequinBody: Equatable, Sendable {
    var size: BodySize
    var armCm: Double?
}

/// A stylised, unisex clay figure in 3D. The solid body is now; a faint ghost behind it is where
/// the person started, so progress shows as the ghost peeking out around the body. The selected
/// measuring site glows as a ring in the canvas accent (body fat tints the whole torso).
/// Drag sideways to turn it. One accessibility element; the 3D itself is hidden from VoiceOver.
///
///     Mannequin3DView(start: startBody, current: nowBody, highlight: .waist,
///                     accessibilityText: "Body model. Waist 84 cm, down 3 cm since you started.")
///         .frame(height: 320)
struct Mannequin3DView: View {
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let start: MannequinBody?
    let current: MannequinBody
    var highlight: BodySite? = nil
    let accessibilityText: String
    @State private var isVisible = true

    var body: some View {
        let now = MannequinShape(current)
        let was = start.map(MannequinShape.init).flatMap { $0.isClose(to: now) ? nil : $0 }
        MannequinSceneView(start: was, current: now, highlight: highlight, accent: UIColor(tone.accent),
                           reduceMotion: reduceMotion, isActive: isVisible)
            .onScrollVisibilityChange(threshold: 0.05) { isVisible = $0 }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .overlay(alignment: .bottomLeading) {
                if let was, was.reaches(beyond: now) {
                    Text("Faint shape is where you started")
                        .textStyle(.caption)
                        .foregroundStyle(tone.ink2)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(accessibilityText)
    }
}

/// Half widths and depths as fractions of standing height, from `BodyProportions` so the 3D figure
/// matches the 2D one.
struct MannequinShape: Equatable, Sendable {
    var shoulder: Float
    var chest: Float
    var waist: Float
    var hips: Float
    var arm: Float
    /// 0 at BMI 22, about 1 at BMI 42 (drives neck, head, knees and ankles).
    var fat: Float

    init(_ body: MannequinBody) {
        let p = BodyProportions(body.size)
        fat = Float((p.limb - 0.03) / 0.014)
        shoulder = Float(p.shoulder); chest = Float(p.chest); waist = Float(p.waist); hips = Float(p.hips)
        if let cm = body.armCm, let height = body.size.heightCm {
            // Circumference to radius, as a fraction of height, widened a little like the torso.
            let r = cm / min(max(height, 120), 220) / (2 * .pi) * 1.05
            arm = Float(min(max(r, 0.022), 0.075))
        } else {
            arm = Float(p.limb)
        }
    }

    func isClose(to other: MannequinShape) -> Bool {
        let a: [Float] = [shoulder, chest, waist, hips, arm]
        let b: [Float] = [other.shoulder, other.chest, other.waist, other.hips, other.arm]
        return zip(a, b).allSatisfy { abs($0 - $1) < 0.002 }
    }

    /// True when this body is wider than `other` somewhere, so its ghost shows around it.
    func reaches(beyond other: MannequinShape) -> Bool {
        let a: [Float] = [shoulder, chest, waist, hips, arm]
        let b: [Float] = [other.shoulder, other.chest, other.waist, other.hips, other.arm]
        return zip(a, b).contains { $0 - $1 >= 0.002 }
    }

    // Derived landmarks, in the 2D figure's terms.
    var neck: Float { 0.03 + fat * 0.008 }
    var kneeCenter: Float { max(0.045, hips * 0.5) }
    var kneeHalf: Float { 0.028 + fat * 0.012 }
    var ankleCenter: Float { kneeCenter * 0.9 }
    var ankleHalf: Float { 0.018 + fat * 0.006 }
    var armTop: Float { shoulder - 0.012 }
    var hand: Float { max(chest, waist, hips) + arm + 0.016 }
    var elbow: Float { (shoulder + hand) / 2 + 0.004 }
}

// MARK: - SceneKit view

private struct MannequinSceneView: UIViewRepresentable {
    let start: MannequinShape?
    let current: MannequinShape
    let highlight: BodySite?
    let accent: UIColor
    let reduceMotion: Bool
    let isActive: Bool

    func makeCoordinator() -> MannequinScene { MannequinScene() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        context.coordinator.attach(to: view)
        context.coordinator.update(start: start, current: current, highlight: highlight, accent: accent,
                                   reduceMotion: reduceMotion, isActive: isActive)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.update(start: start, current: current, highlight: highlight, accent: accent,
                                   reduceMotion: reduceMotion, isActive: isActive)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: MannequinScene) {
        view.isPlaying = false
        view.scene?.isPaused = true
    }
}

/// Owns the scene graph: lights, camera, shadow floor, the turntable and the figure.
@MainActor
private final class MannequinScene: NSObject, UIGestureRecognizerDelegate {
    private let scene = SCNScene()
    private let idle = SCNNode()          // slow sway, separate so dragging adds to it
    private let turntable = SCNNode()     // drag rotation
    private var figure = SCNNode()
    private weak var view: SCNView?

    private let clay = MannequinScene.clayMaterial()
    private let torsoClay = MannequinScene.clayMaterial()
    private let ghost = MannequinScene.ghostMaterial()
    private let ringCore = MannequinScene.glowMaterial(transparency: 1)
    private let ringHalo = MannequinScene.glowMaterial(transparency: 0.3)
    private var rings: [BodySite: [SCNNode]] = [:]

    private var shapes: (start: MannequinShape?, current: MannequinShape)?
    private var highlight: BodySite?
    private var reduceMotion: Bool?
    private var dragStart: Float = 0
    private var settleToken = 0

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
        camera.fieldOfView = 22
        camera.zNear = 0.1
        camera.zFar = 20
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3(0, 0.52, 3.1)
        cameraNode.simdLook(at: SIMD3(0, 0.49, 0))
        scene.rootNode.addChildNode(cameraNode)
        view.pointOfView = cameraNode

        addLights()

        // Invisible floor that only shows the shadow.
        let floor = SCNFloor()
        floor.reflectivity = 0
        floor.firstMaterial?.lightingModel = .shadowOnly
        let floorNode = SCNNode(geometry: floor)
        floorNode.castsShadow = false
        scene.rootNode.addChildNode(floorNode)

        turntable.eulerAngles.y = -0.35   // a three-quarter view shows it is 3D
        idle.addChildNode(turntable)
        scene.rootNode.addChildNode(idle)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    func update(start: MannequinShape?, current: MannequinShape, highlight newHighlight: BodySite?,
                accent: UIColor, reduceMotion newReduceMotion: Bool, isActive: Bool) {
        ringCore.diffuse.contents = accent
        ringHalo.diffuse.contents = accent
        torsoClay.emission.contents = accent

        if reduceMotion != newReduceMotion {
            reduceMotion = newReduceMotion
            // No idle sway: decorative motion that loops forever while visible.
            setIdle(on: false)
        }

        if shapes?.start != start || shapes?.current != current {
            shapes = (start, current)
            rebuild(start: start, current: current)
            highlight = newHighlight
            applyHighlight(animated: false)
        } else if highlight != newHighlight {
            highlight = newHighlight
            applyHighlight(animated: !newReduceMotion)
        }

        view?.isPlaying = isActive
        scene.isPaused = !isActive
    }

    // MARK: Building

    private func rebuild(start: MannequinShape?, current: MannequinShape) {
        figure.removeFromParentNode()
        figure = SCNNode()
        figure.addChildNode(MannequinBuilder.body(current, material: clay, torso: torsoClay))
        if let start {
            let shell = MannequinBuilder.body(start, material: ghost, torso: ghost)
            shell.enumerateHierarchy { node, _ in
                node.castsShadow = false
                node.renderingOrder = 5
            }
            figure.addChildNode(shell)
        }
        rings = [:]
        for site in [BodySite.waist, .chest, .hips, .arm] {
            rings[site] = MannequinBuilder.rings(for: site, in: current).map { spec in
                let node = MannequinBuilder.ring(spec, core: ringCore, halo: ringHalo)
                node.opacity = 0
                figure.addChildNode(node)
                return node
            }
        }
        turntable.addChildNode(figure)
    }

    private func applyHighlight(animated: Bool) {
        for (site, nodes) in rings {
            for node in nodes {
                node.removeAllActions()
                if site == highlight {
                    if animated {
                        node.opacity = 0
                        node.scale = SCNVector3(0.86, 0.86, 0.86)
                        let grow = SCNAction.scale(to: 1.08, duration: 0.18)
                        grow.timingMode = .easeOut
                        let back = SCNAction.scale(to: 0.98, duration: 0.12)
                        back.timingMode = .easeInEaseOut
                        let settle = SCNAction.scale(to: 1, duration: 0.1)
                        settle.timingMode = .easeInEaseOut
                        node.runAction(.group([.fadeIn(duration: 0.18), .sequence([grow, back, settle])]))
                    } else {
                        node.scale = SCNVector3(1, 1, 1)
                        node.opacity = 1
                    }
                } else if animated {
                    node.runAction(.fadeOut(duration: 0.12))
                } else {
                    node.opacity = 0
                }
            }
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.3 : 0
        torsoClay.emission.intensity = highlight == .bodyFat ? 0.32 : 0
        SCNTransaction.commit()
    }

    private func setIdle(on: Bool) {
        idle.removeAction(forKey: "idle")
        guard on else {
            idle.eulerAngles = SCNVector3(0, 0, 0)
            return
        }
        let amount: CGFloat = 0.1   // about 6 degrees each way
        func turn(_ by: CGFloat, _ seconds: TimeInterval) -> SCNAction {
            let a = SCNAction.rotateBy(x: 0, y: by, z: 0, duration: seconds)
            a.timingMode = .easeInEaseOut
            return a
        }
        idle.runAction(.repeatForever(.sequence([turn(amount, 4), turn(-2 * amount, 8), turn(amount, 4)])),
                       forKey: "idle")
    }

    private func addLights() {
        func light(_ type: SCNLight.LightType, intensity: CGFloat, temperature: CGFloat = 6500,
                   from position: SIMD3<Float>? = nil) -> SCNLight {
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
            return light
        }
        // Key: warm, high and to the front right; casts the soft contact shadow.
        let key = light(.directional, intensity: 950, temperature: 5600, from: SIMD3(1.1, 2.6, 1.8))
        key.castsShadow = true
        key.shadowMode = .deferred
        key.shadowColor = UIColor(white: 0, alpha: 0.32)
        key.shadowRadius = 10
        key.shadowSampleCount = 16
        key.shadowMapSize = CGSize(width: 1024, height: 1024)
        key.automaticallyAdjustsShadowProjection = true
        key.maximumShadowDistance = 6
        // Fill: cool and low from the left. Rim: from behind, for the clay edge glow.
        _ = light(.directional, intensity: 380, temperature: 7400, from: SIMD3(-2, 0.9, 1.4))
        _ = light(.directional, intensity: 750, temperature: 6000, from: SIMD3(0.6, 1.6, -2.4))
        _ = light(.ambient, intensity: 260)
    }

    nonisolated private static func clayMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.93, green: 0.92, blue: 0.9, alpha: 1)
        m.roughness.contents = 0.78
        m.metalness.contents = 0.0
        m.emission.contents = UIColor.black
        m.emission.intensity = 0
        return m
    }

    /// Draws only the ghost's far side, so it shows just where the start body reaches past the
    /// current one and never veils it or flickers where the two coincide.
    nonisolated private static func ghostMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.cullMode = .front
        m.transparency = 0.28
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        return m
    }

    nonisolated private static func glowMaterial(transparency: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.transparency = transparency
        if transparency < 1 {
            m.blendMode = .alpha
            m.writesToDepthBuffer = false
        }
        return m
    }

    // MARK: Drag

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        // Only sideways drags turn the figure; vertical ones scroll the page.
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in: pan.view)
        return abs(v.x) > abs(v.y)
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard let view else { return }
        let perPoint: Float = 0.012
        switch gesture.state {
        case .began:
            turntable.removeAllActions()
            dragStart = turntable.eulerAngles.y
            settleToken += 1
            view.preferredFramesPerSecond = 60
        case .changed:
            turntable.eulerAngles.y = dragStart + Float(gesture.translation(in: view).x) * perPoint
        case .ended, .cancelled, .failed:
            if reduceMotion != true {
                // Inertia: glide on in the release direction and ease to a stop.
                let velocity = Float(gesture.velocity(in: view).x)
                let glide = min(max(velocity * perPoint * 0.2, -1.6), 1.6)
                let target = turntable.eulerAngles.y + glide
                let action = SCNAction.rotateTo(x: 0, y: CGFloat(target), z: 0, duration: 0.9, usesShortestUnitArc: false)
                action.timingMode = .easeOut
                turntable.runAction(action)
            }
            if gesture.state == .ended { Haptics.tap() }
            settleToken += 1
            let token = settleToken
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.settleToken == token else { return }
                self.view?.preferredFramesPerSecond = 30
            }
        default:
            break
        }
    }
}

// MARK: - Geometry

/// Builds the figure from lofted cross-sections (torso, arms, legs) and scaled spheres (head,
/// feet). Coordinates follow the 2D figure: `y2d` runs 0 at the top of the head to 1 at the
/// soles, widths are fractions of height. World y is `1 - y2d`, z points forward.
@MainActor
private enum MannequinBuilder {
    struct RingSpec { var center: SIMD3<Float>; var halfWidth: Float; var halfDepth: Float }

    /// One cross-section: y2d, centre x, centre z, half width, half depth.
    static func k(_ y2d: Float, _ x: Float, _ z: Float, _ w: Float, _ d: Float) -> SIMD8<Float> {
        SIMD8(y2d, x, z, w, d, 0, 0, 0)
    }

    static func body(_ s: MannequinShape, material: SCNMaterial, torso torsoMaterial: SCNMaterial) -> SCNNode {
        let root = SCNNode()
        let S = s.shoulder, C = s.chest, W = s.waist, P = s.hips, A = s.arm

        // Torso, neck base to crotch, slightly squared sections.
        let torso = SCNNode(geometry: loft([
            k(0.135, 0, 0, s.neck * 0.3, s.neck * 0.3),
            k(0.150, 0, 0, s.neck * 1.05, s.neck),
            k(0.172, 0, 0, S * 0.62, 0.055 + s.fat * 0.01),
            k(0.200, 0, 0, S * 0.97, C * 0.6),
            k(0.235, 0, 0.004, max(C, S * 0.92), C * 0.66),
            k(0.280, 0, 0.008, C, C * 0.70),
            k(0.340, 0, 0.004, (C + W) / 2, (C * 0.70 + W * 0.80) / 2),
            k(0.400, 0, 0, W, W * 0.80),
            k(0.455, 0, -0.004, (W + P) / 2, (W * 0.80 + P * 0.70) / 2),
            k(0.500, 0, -0.008, P, P * 0.70),
            k(0.530, 0, -0.005, P * 0.86, P * 0.6),
            k(0.548, 0, 0, P * 0.4, P * 0.32),
        ], segments: 32, steps: 7, power: 0.85, material: torsoMaterial))
        root.addChildNode(torso)

        // Neck and head.
        let neck = SCNNode(geometry: shaped(SCNCapsule(capRadius: CGFloat(s.neck), height: 0.085), material))
        neck.simdPosition = SIMD3(0, 1 - 0.135, 0)
        root.addChildNode(neck)
        let head = SCNNode(geometry: shaped(SCNSphere(radius: 1), material))
        head.simdScale = SIMD3(0.052 + s.fat * 0.006, 0.062, 0.064)
        head.simdPosition = SIMD3(0, 1 - 0.065, 0.004)
        root.addChildNode(head)

        for side: Float in [1, -1] {
            // Arm: shoulder cap, elbow, wrist, then a hand flattened towards the thigh.
            let top = s.armTop, elbow = s.elbow, hand = s.hand
            func ax(_ t: Float) -> Float { (top + (elbow - top) * t) * side }
            func hx(_ t: Float) -> Float { (elbow + (hand - elbow) * t) * side }
            let arm = SCNNode(geometry: loft([
                k(0.172, (top - 0.004) * side, 0, A * 0.5, A * 0.5),
                k(0.190, top * side, 0, A * 1.18, A * 1.12),
                k(0.240, ax(0.3), 0, A * 1.08, A),
                k(0.300, ax(0.62), 0, A * 0.98, A * 0.95),
                k(0.370, elbow * side, 0, A * 0.78, A * 0.8),
                k(0.430, hx(0.45), 0.004, A * 0.8, A * 0.78),
                k(0.505, hx(0.92), 0.006, A * 0.55, A * 0.5),
                k(0.535, hand * side, 0.006, A * 0.38, A * 0.75),
                k(0.570, hand * side, 0.006, A * 0.32, A * 0.6),
                k(0.585, hand * side, 0.004, 0.003, 0.003),
            ], segments: 20, steps: 6, power: 1, material: material))
            root.addChildNode(arm)

            // Leg: thigh from inside the hips, knee, calf, ankle.
            let gap: Float = 0.008
            let thighX = (P + gap) / 2, thighR = (P - gap) / 2
            let knee = s.kneeCenter, kh = s.kneeHalf, ankle = s.ankleCenter, ah = s.ankleHalf
            let leg = SCNNode(geometry: loft([
                k(0.480, thighX * side, -0.004, thighR * 0.9, thighR * 0.9),
                k(0.530, thighX * side, 0, thighR, thighR * 1.02),
                k(0.620, (thighX + knee) / 2 * side, 0.002, (thighR + kh) / 2 * 1.02, (thighR + kh) / 2),
                k(0.720, knee * side, 0.004, kh, kh * 1.08),
                k(0.800, knee * 0.96 * side, -0.004, kh * 1.02, kh * 1.18),
                k(0.880, (knee * 0.96 + ankle) / 2 * side, 0, (kh + ah) / 2, (kh * 1.18 + ah) / 2),
                k(0.940, ankle * side, 0, ah, ah * 1.05),
                k(0.975, ankle * side, 0, ah * 0.9, ah * 0.9),
                k(0.985, ankle * side, 0, 0.004, 0.004),
            ], segments: 22, steps: 6, power: 1, material: material))
            root.addChildNode(leg)

            let foot = SCNNode(geometry: shaped(SCNSphere(radius: 1), material))
            foot.simdScale = SIMD3(ah * 1.3, 0.022, 0.062)
            foot.simdPosition = SIMD3(ankle * side, 0.022, 0.028)
            root.addChildNode(foot)
        }
        return root
    }

    static func rings(for site: BodySite, in s: MannequinShape) -> [RingSpec] {
        switch site {
        case .waist: [RingSpec(center: SIMD3(0, 1 - 0.40, 0), halfWidth: s.waist, halfDepth: s.waist * 0.80)]
        case .chest: [RingSpec(center: SIMD3(0, 1 - 0.28, 0.008), halfWidth: s.chest, halfDepth: s.chest * 0.70)]
        case .hips: [RingSpec(center: SIMD3(0, 1 - 0.50, -0.008), halfWidth: s.hips, halfDepth: s.hips * 0.70)]
        case .arm:
            [Float(1), -1].map { side -> RingSpec in
                let x = (s.armTop + (s.elbow - s.armTop) * 0.46) * side
                return RingSpec(center: SIMD3(x, 1 - 0.27, 0), halfWidth: s.arm * 1.03, halfDepth: s.arm)
            }
        case .bodyFat: []
        }
    }

    /// A thin accent ring just outside the surface with a soft translucent halo around it.
    static func ring(_ spec: RingSpec, core: SCNMaterial, halo: SCNMaterial) -> SCNNode {
        let rx = spec.halfWidth * 1.07 + 0.006
        let rz = spec.halfDepth * 1.07 + 0.006
        let node = SCNNode()
        node.simdPosition = spec.center
        for (pipe, material, order) in [(Float(0.0042), core, 20), (Float(0.011), halo, 21)] {
            let torus = SCNTorus(ringRadius: CGFloat(rx), pipeRadius: CGFloat(pipe))
            torus.ringSegmentCount = 64
            torus.pipeSegmentCount = 12
            torus.materials = [material]
            let child = SCNNode(geometry: torus)
            child.simdScale = SIMD3(1, 1, rz / rx)
            child.castsShadow = false
            child.renderingOrder = order
            node.addChildNode(child)
        }
        return node
    }

    private static func shaped(_ geometry: SCNGeometry, _ material: SCNMaterial) -> SCNGeometry {
        if let sphere = geometry as? SCNSphere { sphere.segmentCount = 36 }
        if let capsule = geometry as? SCNCapsule { capsule.radialSegmentCount = 24 }
        geometry.materials = [material]
        return geometry
    }

    /// A smooth tube through the given cross-sections (Catmull-Rom between them), capped at both
    /// ends. Sections run top to bottom. `power` below 1 squares the sections off a little.
    static func loft(_ keys: [SIMD8<Float>], segments: Int, steps: Int, power: Float,
                     material: SCNMaterial) -> SCNGeometry {
        var sections: [SIMD8<Float>] = []
        for i in 0..<(keys.count - 1) {
            let p0 = keys[max(i - 1, 0)], p1 = keys[i], p2 = keys[i + 1], p3 = keys[min(i + 2, keys.count - 1)]
            for step in 0..<steps {
                sections.append(catmullRom(p0, p1, p2, p3, Float(step) / Float(steps)))
            }
        }
        sections.append(keys[keys.count - 1])

        func shape(_ v: Float) -> Float { power == 1 ? v : (v < 0 ? -1 : 1) * pow(abs(v), power) }
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(sections.count * segments + 2)
        for s in sections {
            let w = max(s[3], 0.0005), d = max(s[4], 0.0005)
            for j in 0..<segments {
                let angle = Float(j) / Float(segments) * 2 * .pi
                positions.append(SIMD3(s[1] + w * shape(cos(angle)), 1 - s[0], s[2] + d * shape(sin(angle))))
            }
        }
        let first = sections[0], last = sections[sections.count - 1]
        let topPole = positions.count
        positions.append(SIMD3(first[1], 1 - first[0] + min(first[3], first[4]) * 0.5, first[2]))
        let bottomPole = positions.count
        positions.append(SIMD3(last[1], 1 - last[0] - min(last[3], last[4]) * 0.5, last[2]))

        // Rings run top to bottom and angles turn from +x towards +z, so (a, b, c) faces outwards.
        var triangles: [(Int, Int, Int)] = []
        for r in 0..<(sections.count - 1) {
            for j in 0..<segments {
                let a = r * segments + j, b = r * segments + (j + 1) % segments
                let c = a + segments, d = b + segments
                triangles.append((a, b, c))
                triangles.append((b, d, c))
            }
        }
        let lastRing = (sections.count - 1) * segments
        for j in 0..<segments {
            triangles.append((topPole, (j + 1) % segments, j))
            triangles.append((bottomPole, lastRing + j, lastRing + (j + 1) % segments))
        }

        // Smooth normals: area-weighted face normals summed per vertex.
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for (a, b, c) in triangles {
            let n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += n; normals[b] += n; normals[c] += n
        }
        let vertices = positions.map { SCNVector3($0.x, $0.y, $0.z) }
        let normalVectors = normals.map { n -> SCNVector3 in
            let u = simd_length(n) > 0 ? simd_normalize(n) : SIMD3<Float>(0, 1, 0)
            return SCNVector3(u.x, u.y, u.z)
        }
        let indices = triangles.flatMap { [UInt32($0.0), UInt32($0.1), UInt32($0.2)] }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normalVectors)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [material]
        return geometry
    }

    private static func catmullRom(_ p0: SIMD8<Float>, _ p1: SIMD8<Float>, _ p2: SIMD8<Float>, _ p3: SIMD8<Float>,
                                   _ t: Float) -> SIMD8<Float> {
        let t2 = t * t, t3 = t2 * t
        let a: SIMD8<Float> = p1 * 2
        let b: SIMD8<Float> = (p2 - p0) * t
        let c: SIMD8<Float> = (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2
        let d: SIMD8<Float> = (p1 * 3 - p0 - p2 * 3 + p3) * t3
        return (a + b + c + d) * 0.5
    }
}
