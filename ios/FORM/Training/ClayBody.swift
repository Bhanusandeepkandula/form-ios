import Foundation
import SceneKit
import simd

/// The exercise figure as one piece of soft clay: torso, neck, head, arms with mitten hands and
/// legs with feet blended into a single surface (smooth unions of rounded shapes), so no seam or
/// crease shows at a joint. The surface is built once from a distance field in an A-pose (arms
/// and legs a little out, so nothing touches) and bent by the same joint nodes the motions drive,
/// with each point weighted to the bones nearest it.
enum ClayBody {
    /// The bones, in the order of the mesh's bone indices.
    static let bones: [DemoJoint] = [.root, .spine, .neck, .shoulderL, .shoulderR, .elbowL, .elbowR,
                                     .hipL, .hipR, .kneeL, .kneeR, .ankleL, .ankleR]
    /// The pelvis is not a `DemoJoint`; it gets the last index.
    static let pelvisIndex = bones.count

    /// Arms out and legs apart in the pose the surface is built in, in radians.
    static let armSpread: Float = 0.7
    static let legSpread: Float = 0.1

    /// Each bone's transform in the build pose, in the figure's space (the parent of `.root`).
    static let bindTransforms: [simd_float4x4] = {
        func t(_ v: SIMD3<Float>) -> simd_float4x4 { DemoRig.translation(v) }
        func rz(_ a: Float) -> simd_float4x4 { simd_float4x4(simd_quatf(angle: a, axis: SIMD3(0, 0, 1))) }
        let root = matrix_identity_float4x4
        let pelvis = root * t(DemoRig.pelvisRest)
        let spine = pelvis * t(DemoRig.offset(.spine))
        let neck = spine * t(DemoRig.offset(.neck))
        let shoulderL = spine * t(DemoRig.offset(.shoulderL)) * rz(armSpread)
        let shoulderR = spine * t(DemoRig.offset(.shoulderR)) * rz(-armSpread)
        let elbowL = shoulderL * t(DemoRig.offset(.elbowL))
        let elbowR = shoulderR * t(DemoRig.offset(.elbowR))
        let hipL = pelvis * t(DemoRig.offset(.hipL)) * rz(legSpread)
        let hipR = pelvis * t(DemoRig.offset(.hipR)) * rz(-legSpread)
        let kneeL = hipL * t(DemoRig.offset(.kneeL)), kneeR = hipR * t(DemoRig.offset(.kneeR))
        let ankleL = kneeL * t(DemoRig.offset(.ankleL)), ankleR = kneeR * t(DemoRig.offset(.ankleR))
        return [root, spine, neck, shoulderL, shoulderR, elbowL, elbowR, hipL, hipR, kneeL, kneeR, ankleL, ankleR, pelvis]
    }()

    /// A joint's build-pose transform.
    static func bind(_ joint: DemoJoint) -> simd_float4x4 {
        bindTransforms[bones.firstIndex(of: joint) ?? 0]
    }

    // MARK: Shapes

    /// One rounded shape of the body and the bone it moves with.
    struct Shape {
        enum Kind { case cone(SIMD3<Float>, SIMD3<Float>, Float, Float), ellipsoid(SIMD3<Float>, SIMD3<Float>), torso }
        var kind: Kind
        var bone: Int

        func distance(_ p: SIMD3<Float>) -> Float {
            switch kind {
            case let .cone(a, b, ra, rb):
                let ba = b - a, pa = p - a
                let h = min(max(simd_dot(pa, ba) / simd_dot(ba, ba), 0), 1)
                return simd_length(pa - ba * h) - (ra + (rb - ra) * h)
            case let .ellipsoid(c, r):
                let q = p - c
                let k0 = simd_length(q / r), k1 = simd_length(q / (r * r))
                return k1 > 0 ? k0 * (k0 - 1) / k1 : -min(r.x, min(r.y, r.z))
            case .torso:
                return ClayBody.torso(p)
            }
        }
    }

    /// The torso in the figure's space: a tapered capsule, flatter front to back, with flatter
    /// ends, the same outline as the old torso part.
    static func torso(_ p: SIMD3<Float>) -> Float {
        let spine = bind(.spine).columns.3
        var q = SIMD3<Float>(p.x - spine.x, p.y - spine.y, (p.z - spine.z) / 0.64)
        let top: Float = 0.2, bottom: Float = -0.03, topR: Float = 0.152, bottomR: Float = 0.13
        if q.y > top { q.y = top + (q.y - top) * topR / 0.085 }
        if q.y < bottom { q.y = bottom + (q.y - bottom) * bottomR / 0.09 }
        let d = Shape(kind: .cone(SIMD3(0, bottom, 0), SIMD3(0, top, 0), bottomR, topR), bone: 0).distance(q)
        return d * 0.64
    }

    /// Every shape, in the build pose.
    static let shapes: [Shape] = {
        func at(_ joint: DemoJoint, _ local: SIMD3<Float>) -> SIMD3<Float> {
            let v = bind(joint) * SIMD4(local, 1)
            return SIMD3(v.x, v.y, v.z)
        }
        func index(_ j: DemoJoint) -> Int { bones.firstIndex(of: j) ?? 0 }
        var list: [Shape] = [
            Shape(kind: .torso, bone: index(.spine)),
            Shape(kind: .cone(at(.neck, SIMD3(0, -0.03, 0)), at(.neck, SIMD3(0, 0.05, 0)), 0.048, 0.044), bone: index(.neck)),
            Shape(kind: .ellipsoid(at(.neck, DemoRig.headCentre), SIMD3(0.122, 0.128, 0.12)), bone: index(.neck)),
        ]
        for side in [DemoSide.left, .right] {
            let l = side == .left
            let shoulder: DemoJoint = l ? .shoulderL : .shoulderR, elbow: DemoJoint = l ? .elbowL : .elbowR
            let hip: DemoJoint = l ? .hipL : .hipR, knee: DemoJoint = l ? .kneeL : .kneeR, ankle: DemoJoint = l ? .ankleL : .ankleR
            list += [
                Shape(kind: .cone(at(shoulder, SIMD3(0, 0.01, 0)), at(shoulder, SIMD3(0, -DemoRig.upperArm, 0)), 0.056, 0.045), bone: index(shoulder)),
                Shape(kind: .cone(at(elbow, .zero), at(elbow, SIMD3(0, -0.11, 0)), 0.043, 0.036), bone: index(elbow)),
                // A mitten hand at the end of the forearm.
                Shape(kind: .ellipsoid(at(elbow, SIMD3(0, -DemoRig.forearm, 0.004)), SIMD3(0.04, 0.054, 0.044)), bone: index(elbow)),
                Shape(kind: .cone(at(hip, SIMD3(0, 0.01, 0)), at(hip, SIMD3(0, -DemoRig.thigh, 0)), 0.07, 0.054), bone: index(hip)),
                Shape(kind: .cone(at(knee, .zero), at(knee, SIMD3(0, -DemoRig.shin, 0)), 0.05, 0.042), bone: index(knee)),
                Shape(kind: .ellipsoid(at(ankle, DemoRig.footCentre), DemoRig.footRadii), bone: index(ankle)),
            ]
        }
        return list
    }()

    static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    /// The whole body's distance field: limbs blend at their joints, into the torso at the
    /// shoulders and hips, and the head flows out of the neck.
    static func field(_ p: SIMD3<Float>) -> Float {
        let s = shapes
        var body = smoothMin(smoothMin(s[0].distance(p), s[1].distance(p), 0.04), s[2].distance(p), 0.035)
        for side in 0..<2 {
            let o = 3 + side * 6
            let arm = smoothMin(smoothMin(s[o].distance(p), s[o + 1].distance(p), 0.02), s[o + 2].distance(p), 0.025)
            let leg = smoothMin(smoothMin(s[o + 3].distance(p), s[o + 4].distance(p), 0.02), s[o + 5].distance(p), 0.03)
            body = smoothMin(smoothMin(body, arm, 0.03), leg, 0.035)
        }
        return body
    }

    static func gradient(_ p: SIMD3<Float>) -> SIMD3<Float> {
        let e: Float = 0.0015
        let g = SIMD3<Float>(field(p + SIMD3(e, 0, 0)) - field(p - SIMD3(e, 0, 0)),
                             field(p + SIMD3(0, e, 0)) - field(p - SIMD3(0, e, 0)),
                             field(p + SIMD3(0, 0, e)) - field(p - SIMD3(0, 0, e)))
        let l = simd_length(g)
        return l > 0 ? g / l : SIMD3(0, 1, 0)
    }

    // MARK: Mesh

    struct Mesh: Sendable {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var boneIndices: [SIMD4<UInt16>] = []
        var boneWeights: [SIMD4<Float>] = []
        var indices: [UInt32] = []
    }

    /// Built once, off the main thread when `prepare()` runs first.
    static let mesh: Mesh = makeMesh()

    /// Starts building the surface in the background so the first demo doesn't wait.
    static func prepare() {
        Task.detached(priority: .utility) { _ = ClayBody.mesh }
    }

    /// Surface nets over the distance field: one point per grid cell the surface passes
    /// through, pulled onto the surface, and a quad for every grid edge it crosses.
    static func makeMesh(cell h: Float = 0.0065) -> Mesh {
        let low = SIMD3<Float>(-0.46, -0.03, -0.15), high = SIMD3<Float>(0.46, 1.05, 0.15)
        let n = SIMD3<Int>(Int(((high - low) / h).x.rounded(.up)) + 1, Int(((high - low) / h).y.rounded(.up)) + 1,
                           Int(((high - low) / h).z.rounded(.up)) + 1)
        func point(_ i: Int, _ j: Int, _ k: Int) -> SIMD3<Float> { low + SIMD3(Float(i), Float(j), Float(k)) * h }
        func at(_ i: Int, _ j: Int, _ k: Int) -> Int { (k * n.y + j) * n.x + i }

        var values = [Float](repeating: 1, count: n.x * n.y * n.z)
        for k in 0..<n.z { for j in 0..<n.y { for i in 0..<n.x { values[at(i, j, k)] = field(point(i, j, k)) } } }

        var mesh = Mesh()
        var cellVertex = [Int32](repeating: -1, count: n.x * n.y * n.z)
        let corners: [SIMD3<Int>] = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(1, 1, 0),
                                     SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(0, 1, 1), SIMD3(1, 1, 1)]
        let edges: [(Int, Int)] = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        for k in 0..<(n.z - 1) {
            for j in 0..<(n.y - 1) {
                for i in 0..<(n.x - 1) {
                    var d = [Float](repeating: 0, count: 8)
                    var inside = 0
                    for c in 0..<8 {
                        d[c] = values[at(i + corners[c].x, j + corners[c].y, k + corners[c].z)]
                        if d[c] < 0 { inside += 1 }
                    }
                    guard inside > 0, inside < 8 else { continue }
                    var sum = SIMD3<Float>.zero, count: Float = 0
                    for (a, b) in edges where (d[a] < 0) != (d[b] < 0) {
                        let t = d[a] / (d[a] - d[b])
                        let pa = SIMD3<Float>(corners[a]), pb = SIMD3<Float>(corners[b])
                        sum += pa + (pb - pa) * t
                        count += 1
                    }
                    var p = point(i, j, k) + sum / count * h
                    for _ in 0..<2 { p -= gradient(p) * field(p) }
                    cellVertex[at(i, j, k)] = Int32(mesh.positions.count)
                    mesh.positions.append(p)
                    mesh.normals.append(gradient(p))
                }
            }
        }

        // Quads across every crossed grid edge, wound to face out.
        func quad(_ cells: [SIMD3<Int>]) {
            let v = cells.map { cellVertex[at($0.x, $0.y, $0.z)] }
            guard v.allSatisfy({ $0 >= 0 }) else { return }
            var tri: [[Int32]] = [[v[0], v[1], v[2]], [v[0], v[2], v[3]]]
            let a = mesh.positions[Int(v[0])], b = mesh.positions[Int(v[1])], c = mesh.positions[Int(v[2])]
            let facing = simd_cross(b - a, c - a)
            if simd_dot(facing, mesh.normals[Int(v[0])] + mesh.normals[Int(v[2])]) < 0 { tri = tri.map { [$0[0], $0[2], $0[1]] } }
            for t in tri { mesh.indices += t.map { UInt32($0) } }
        }
        for k in 1..<(n.z - 1) {
            for j in 1..<(n.y - 1) {
                for i in 1..<(n.x - 1) {
                    let here = values[at(i, j, k)] < 0
                    if here != (values[at(i + 1, j, k)] < 0) {
                        quad([SIMD3(i, j - 1, k - 1), SIMD3(i, j, k - 1), SIMD3(i, j, k), SIMD3(i, j - 1, k)])
                    }
                    if here != (values[at(i, j + 1, k)] < 0) {
                        quad([SIMD3(i - 1, j, k - 1), SIMD3(i, j, k - 1), SIMD3(i, j, k), SIMD3(i - 1, j, k)])
                    }
                    if here != (values[at(i, j, k + 1)] < 0) {
                        quad([SIMD3(i - 1, j - 1, k), SIMD3(i, j - 1, k), SIMD3(i, j, k), SIMD3(i - 1, j, k)])
                    }
                }
            }
        }

        // Weights: the nearer a shape's surface, the more its bone moves the point. The torso
        // splits between pelvis and spine by height, so a hip hinge bends the waist, not the seat.
        let spineY = bind(.spine).columns.3.y
        for p in mesh.positions {
            var weights: [Int: Float] = [:]
            let distances = shapes.map { $0.distance(p) }
            let nearest = distances.min() ?? 0
            for (shape, d) in zip(shapes, distances) {
                let w = exp(-(d - nearest) / 0.012)
                guard w > 0.01 else { continue }
                if case .torso = shape.kind {
                    let up = min(max((p.y - (spineY - 0.05)) / 0.11, 0), 1)
                    let s = up * up * (3 - 2 * up)
                    weights[shape.bone, default: 0] += w * s
                    weights[pelvisIndex, default: 0] += w * (1 - s)
                } else {
                    weights[shape.bone, default: 0] += w
                }
            }
            let top = weights.sorted { $0.value > $1.value }.prefix(4)
            let total = top.reduce(0) { $0 + $1.value }
            var bi = SIMD4<UInt16>(repeating: 0), bw = SIMD4<Float>(repeating: 0)
            for (slot, entry) in top.enumerated() {
                bi[slot] = UInt16(entry.key)
                bw[slot] = entry.value / total
            }
            mesh.boneIndices.append(bi)
            mesh.boneWeights.append(bw)
        }
        return mesh
    }

    // MARK: Scene

    /// The skinned clay node for joints already built and placed in `parent`, with the muscle
    /// glow as texture coordinates into a small warm by cool colour square.
    @MainActor
    static func node(joints: [DemoJoint: SCNNode], pelvis: SCNNode, glow: DemoGlowMap) -> (SCNNode, [SCNMaterial]) {
        let mesh = self.mesh
        let positions = mesh.positions.map { SCNVector3($0.x, $0.y, $0.z) }
        let normals = mesh.normals.map { SCNVector3($0.x, $0.y, $0.z) }
        var sources = [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)]

        let material = DemoBody.clay()
        var glowMaterials: [SCNMaterial] = []
        let spots = glow.spots.map { spot -> (SIMD3<Float>, DemoGlowMap.Spot) in
            let v = bind(spot.part.joint) * SIMD4(spot.centre, 1)
            return (SIMD3(v.x, v.y, v.z), spot)
        }
        if !spots.isEmpty, let square = DemoGlowMap.colourSquare() {
            let uvs = mesh.positions.map { p -> CGPoint in
                var warm: Float = 0, cool: Float = 0
                for (centre, spot) in spots {
                    let d = simd_distance(p, centre) / spot.size
                    let w = exp(-2.2 * d * d) * spot.strength
                    if spot.isPrimary { warm = max(warm, w) } else { cool = max(cool, w) }
                }
                return CGPoint(x: CGFloat(min(warm, 1)), y: CGFloat(min(cool, 1)))
            }
            sources.append(SCNGeometrySource(textureCoordinates: uvs))
            material.diffuse.contents = square.diffuse
            material.emission.contents = square.emission
            material.emission.intensity = 0.85
            for property in [material.diffuse, material.emission] {
                property.wrapS = .clamp
                property.wrapT = .clamp
            }
            glowMaterials.append(material)
        }
        let element = SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: sources, elements: [element])
        geometry.firstMaterial = material

        let indexData = mesh.boneIndices.withUnsafeBufferPointer { Data(buffer: $0) }
        let weightData = mesh.boneWeights.withUnsafeBufferPointer { Data(buffer: $0) }
        let boneIndices = SCNGeometrySource(data: indexData, semantic: .boneIndices, vectorCount: mesh.boneIndices.count,
                                            usesFloatComponents: false, componentsPerVector: 4, bytesPerComponent: 2,
                                            dataOffset: 0, dataStride: MemoryLayout<SIMD4<UInt16>>.stride)
        let boneWeights = SCNGeometrySource(data: weightData, semantic: .boneWeights, vectorCount: mesh.boneWeights.count,
                                            usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                                            dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let boneNodes = bones.map { joints[$0] ?? SCNNode() } + [pelvis]
        let inverse = bindTransforms.map { NSValue(scnMatrix4: SCNMatrix4(simd_inverse($0))) }
        let skinner = SCNSkinner(baseGeometry: geometry, bones: boneNodes, boneInverseBindTransforms: inverse,
                                 boneWeights: boneWeights, boneIndices: boneIndices)
        let node = SCNNode(geometry: geometry)
        node.skinner = skinner
        return (node, glowMaterials)
    }
}

extension DemoPart {
    /// The joint the part used to hang from.
    var joint: DemoJoint {
        switch self {
        case .torso: .spine
        case .upperArmL: .shoulderL
        case .upperArmR: .shoulderR
        case .forearmL: .elbowL
        case .forearmR: .elbowR
        case .thighL: .hipL
        case .thighR: .hipR
        case .shinL: .kneeL
        case .shinR: .kneeR
        }
    }
}

extension DemoGlowMap {
    /// Diffuse and emission for every mix of warm (across) and cool (down) glow, 0 to 1, by the
    /// same rule the part textures used.
    @MainActor
    static func colourSquare() -> (diffuse: CGImage, emission: CGImage)? {
        let size = 32
        var diffuse = [UInt8](repeating: 255, count: size * size * 4)
        var emission = [UInt8](repeating: 255, count: size * size * 4)
        let clay = DemoTextures.clay
        for row in 0..<size {
            let cool = Float(row) / Float(size - 1)
            for column in 0..<size {
                let warm = Float(column) / Float(size - 1)
                let total = min(warm + cool, 1)
                let hue = total > 0
                    ? (ExerciseDemoGlow.primaryScene * warm + ExerciseDemoGlow.secondaryScene * cool) / max(warm + cool, 0.0001)
                    : clay
                let tint = clay + (hue - clay) * (total * 0.8)
                let glow = hue * total
                let i = (row * size + column) * 4
                for c in 0..<3 {
                    diffuse[i + c] = UInt8(min(max(tint[c], 0), 1) * 255)
                    emission[i + c] = UInt8(min(max(glow[c], 0), 1) * 255)
                }
            }
        }
        guard let d = DemoTextures.image(diffuse, width: size, height: size),
              let e = DemoTextures.image(emission, width: size, height: size) else { return nil }
        return (d, e)
    }
}
