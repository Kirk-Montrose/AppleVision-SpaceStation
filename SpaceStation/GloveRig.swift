import RealityKit
import ARKit
import UIKit
import Metal
import simd

// Space-suit gloves fitted to your own hands. Each finger, the palm and the
// cuff are smooth surfaces rebuilt around the joints ARKit tracks, with
// creases at the knuckles and a woven-fabric texture.
@MainActor
final class GloveRig {
    let root = Entity()

    /// Raise or lower this if the gloves look too puffy or too slim.
    private let thickness: Float = 1.0

    private let left = Glove()
    private let right = Glove()
    private var dressed = false

    init() {
        root.addChild(left.root)
        root.addChild(right.root)
    }

    /// Adds the fabric texture. Safe to call more than once.
    func dress() async {
        guard !dressed else { return }
        dressed = true
        guard let weave = await Realism.weaveNormal() else { return }
        left.dress(weave)
        right.dress(weave)
    }

    func apply(_ anchor: HandAnchor) {
        let isLeft = anchor.chirality == .left
        let glove = isLeft ? left : right
        guard anchor.isTracked, let skeleton = anchor.handSkeleton else {
            glove.root.isEnabled = false
            return
        }
        glove.root.isEnabled = true

        func p(_ name: HandSkeleton.JointName) -> SIMD3<Float> {
            (anchor.originFromAnchorTransform * skeleton.joint(name).anchorFromJointTransform).translation
        }
        glove.pose(p, isLeft: isLeft, thickness: thickness)
    }
}

// MARK: - One glove

private enum Cloth { case fabric, rubber, shell, accent, metal }

@MainActor
private final class Glove {
    let root = Entity()
    private var surfaces: [(Surface, Cloth)] = []
    private var next = 0
    private let lamp: ModelEntity

    init() {
        lamp = ModelEntity(mesh: .generateSphere(radius: 0.0045),
                           materials: [unlitMat(UIColor(red: 0.35, green: 0.95, blue: 1, alpha: 1))])
        root.addChild(lamp)
        root.isEnabled = false
    }

    private func material(_ cloth: Cloth, weave: TextureResource?) -> PhysicallyBasedMaterial {
        var m: PhysicallyBasedMaterial
        switch cloth {
        case .fabric: m = pbrMat(UIColor(red: 0.82, green: 0.81, blue: 0.78, alpha: 1), rough: 0.88)
        case .rubber: m = pbrMat(UIColor(white: 0.23, alpha: 1), rough: 0.65)
        case .shell:  m = pbrMat(UIColor(white: 0.72, alpha: 1), rough: 0.3, metal: 0.35)
        case .accent: m = pbrMat(UIColor(red: 0.75, green: 0.3, blue: 0.07, alpha: 1), rough: 0.6)
        case .metal:  m = pbrMat(UIColor(white: 0.55, alpha: 1), rough: 0.25, metal: 0.95)
        }
        if let weave, cloth == .fabric || cloth == .accent {
            m.normal = .init(texture: Realism.tiled(weave))
        }
        return m
    }

    func dress(_ weave: TextureResource) {
        for (surface, cloth) in surfaces {
            surface.entity?.model?.materials = [material(cloth, weave: weave)]
        }
    }

    /// Reuses the surface in this slot, or makes it the first time.
    private func draw(_ cloth: Cloth, _ rings: [[SIMD3<Float>]]) {
        if next == surfaces.count {
            guard let surface = Surface(rows: rings.count, columns: rings[0].count,
                                        material: material(cloth, weave: nil)),
                  let entity = surface.entity else { return }
            root.addChild(entity)
            surfaces.append((surface, cloth))
        }
        surfaces[next].0.update(rings)
        next += 1
    }

    func pose(_ p: (HandSkeleton.JointName) -> SIMD3<Float>, isLeft: Bool, thickness: Float) {
        next = 0
        let wrist = p(.wrist)
        // 0.09 m is a typical wrist-to-middle-knuckle distance
        let size = simd_distance(wrist, p(.middleFingerKnuckle)) / 0.09 * thickness

        // Direction out of the back of the hand
        var back = simd_cross(p(.indexFingerKnuckle) - wrist, p(.littleFingerKnuckle) - wrist)
        if !isLeft { back = -back }
        back = simd_length(back) > 0 ? simd_normalize(back) : [0, 1, 0]

        let fingers: [([HandSkeleton.JointName], Float)] = [
            ([.indexFingerMetacarpal, .indexFingerKnuckle, .indexFingerIntermediateBase,
              .indexFingerIntermediateTip, .indexFingerTip], 1.0),
            ([.middleFingerMetacarpal, .middleFingerKnuckle, .middleFingerIntermediateBase,
              .middleFingerIntermediateTip, .middleFingerTip], 1.02),
            ([.ringFingerMetacarpal, .ringFingerKnuckle, .ringFingerIntermediateBase,
              .ringFingerIntermediateTip, .ringFingerTip], 0.96),
            ([.littleFingerMetacarpal, .littleFingerKnuckle, .littleFingerIntermediateBase,
              .littleFingerIntermediateTip, .littleFingerTip], 0.87),
        ]
        for (names, width) in fingers {
            let q = names.map(p)
            let r = [0.0128, 0.0122, 0.0108, 0.0098, 0.0092].map { Float($0) * size * width }
            let start = simd_mix(q[0], q[1], SIMD3(repeating: 0.65))
            draw(.fabric, Shape.tube([start, q[1], q[2], q[3], q[4]], r, up: back, creases: 0.09))
            // Grip pad over the fingertip
            draw(.rubber, Shape.tube([simd_mix(q[3], q[4], SIMD3(repeating: 0.35)), q[4]],
                                     [r[4] * 1.07, r[4] * 1.05], up: back))
        }

        let thumb = [wrist, p(.thumbKnuckle), p(.thumbIntermediateBase),
                     p(.thumbIntermediateTip), p(.thumbTip)]
        let tr = [0.022, 0.0195, 0.0132, 0.0118, 0.0102].map { Float($0) * size }
        draw(.fabric, Shape.tube(thumb, tr, up: back, creases: 0.07))
        draw(.rubber, Shape.tube([simd_mix(thumb[3], thumb[4], SIMD3(repeating: 0.3)), thumb[4]],
                                 [tr[4] * 1.07, tr[4] * 1.05], up: back))

        // Palm: one soft shell from the wrist to the knuckles
        let meta = fingers.map { p($0.0[0]) }
        let knuckle = fingers.map { p($0.0[1]) }
        var palm: [[SIMD3<Float>]] = []
        let steps = 14
        for i in 0...steps {
            let t = -0.3 + 1.3 * Float(i) / Float(steps)
            let a = simd_mix(meta[0], knuckle[0], SIMD3(repeating: t))
            let b = simd_mix(meta[3], knuckle[3], SIMD3(repeating: t))
            let across = simd_length(b - a) > 0 ? simd_normalize(b - a) : [1, 0, 0]
            let end: Float = i == 0 || i == steps ? 0.55 : 1
            let halfWidth = max(simd_length(b - a) / 2 + 0.0105 * size, 0.029 * size) * end
            let halfDepth = (0.019 - 0.006 * t) * size * end
            palm.append(Shape.ring(centre: (a + b) / 2, across: across * halfWidth,
                                   depth: back * halfDepth, square: 0.6))
        }
        // The left hand is a mirror image, so flip its rings to keep them facing out
        if isLeft { palm = palm.map { Array($0.reversed()) } }
        draw(.fabric, Shape.capped(palm))

        // Hard shell on the back of the hand, and a guard over the knuckles
        let middle = simd_mix(wrist, p(.middleFingerKnuckle), SIMD3(repeating: 0.55)) + back * 0.0165 * size
        let forward = simd_normalize(p(.middleFingerKnuckle) - wrist)
        draw(.shell, Shape.tube([middle - forward * 0.021 * size, middle + forward * 0.021 * size],
                                [0.015 * size, 0.0175 * size], up: back, flatten: 0.3))
        let lift = back * 0.0115 * size
        draw(.shell, Shape.tube(knuckle.map { $0 + lift }, [Float](repeating: 0.0065 * size, count: 4),
                                up: back, flatten: 0.6))
        lamp.position = middle + back * 0.0065 * size

        // Cuff, bellows and locking ring
        var arm = p(.forearmArm) - wrist
        arm = simd_length(arm) > 0.01 ? simd_normalize(arm) : -forward
        func along(_ d: Float) -> SIMD3<Float> { wrist + arm * d }
        draw(.fabric, Shape.tube([along(0.004), along(0.04), along(0.085)],
                                 [0.031 * size, 0.034 * size, 0.04 * size], up: back, ribs: 0.055))
        draw(.accent, Shape.tube([along(0.008), along(0.019)],
                                 [0.0335 * size, 0.0345 * size], up: back, rounded: 0.15))
        draw(.metal, Shape.tube([along(0.082), along(0.1)],
                                [0.043 * size, 0.043 * size], up: back, rounded: 0.12))
        draw(.rubber, Shape.tube([along(0.099), along(0.108)],
                                 [0.039 * size, 0.039 * size], up: back, rounded: 0.12))
    }
}

// MARK: - Geometry

private enum Shape {
    static let around = 24

    /// A closed cross-section. square < 1 flattens the sides.
    static func ring(centre: SIMD3<Float>, across: SIMD3<Float>, depth: SIMD3<Float>,
                     square: Float = 1) -> [SIMD3<Float>] {
        (0...around).map { i in
            let a = Float(i % around) / Float(around) * 2 * .pi
            let c = cos(a), s = sin(a)
            let x = copysign(pow(abs(c), square), c)
            let y = copysign(pow(abs(s), square), s)
            return centre + across * x + depth * y
        }
    }

    /// Closes both ends of a loft with a single point.
    static func capped(_ rings: [[SIMD3<Float>]]) -> [[SIMD3<Float>]] {
        func point(_ r: [SIMD3<Float>]) -> [SIMD3<Float>] {
            let mid = r.dropLast().reduce(SIMD3<Float>.zero, +) / Float(around)
            return r.map { _ in mid }
        }
        return [point(rings[0])] + rings + [point(rings[rings.count - 1])]
    }

    private static func spline(_ p: [SIMD3<Float>], _ i: Int, _ t: Float) -> SIMD3<Float> {
        let p1 = p[i], p2 = p[i + 1]
        let p0: SIMD3<Float> = i > 0 ? p[i - 1] : p1 * 2 - p2
        let p3: SIMD3<Float> = i + 2 < p.count ? p[i + 2] : p2 * 2 - p1
        let t2: Float = t * t
        let t3: Float = t2 * t
        let a: SIMD3<Float> = p1 * 2
        let b: SIMD3<Float> = (p2 - p0) * t
        let cTerm0: SIMD3<Float> = p0 * 2
        let cTerm1: SIMD3<Float> = p1 * 5
        let cTerm2: SIMD3<Float> = p2 * 4
        let cVec: SIMD3<Float> = (cTerm0 - cTerm1 + cTerm2 - p3) * t2
        let dTerm0: SIMD3<Float> = p1 * 3
        let dTerm1: SIMD3<Float> = p2 * 3
        let dVec: SIMD3<Float> = (dTerm0 - p0 - dTerm1 + p3) * t3
        return (a + b + cVec + dVec) * 0.5
    }

    /// A smooth tube through the points, with rounded ends.
    static func tube(_ points: [SIMD3<Float>], _ radii: [Float], up: SIMD3<Float>,
                     creases: Float = 0, ribs: Float = 0, flatten: Float = 0.92,
                     rounded: Float = 0.9) -> [[SIMD3<Float>]] {
        let perSegment = 10
        var centres: [SIMD3<Float>] = []
        var widths: [Float] = []
        for i in 0..<(points.count - 1) {
            for s in 0..<perSegment {
                let t = Float(s) / Float(perSegment)
                centres.append(spline(points, i, t))
                var r = radii[i] + (radii[i + 1] - radii[i]) * t
                // Folds where the cloth bunches at a joint
                let near: Float
                if i > 0 && t < 0.3 {
                    near = t
                } else if i < points.count - 2 && t > 0.7 {
                    near = 1 - t
                } else {
                    near = 1
                }
                if near < 0.3 {
                    let creaseCos: Float = cos(near * 28)
                    let creaseFade: Float = 1 - near / 0.3
                    r *= 1 + creases * creaseCos * creaseFade
                }
                let ribPhase: Float = (Float(i) + t) * 6 * Float.pi
                r *= 1 + ribs * sin(ribPhase)
                widths.append(r)
            }
        }
        centres.append(points[points.count - 1])
        widths.append(radii[radii.count - 1])

        var rings: [[SIMD3<Float>]] = []
        var tangents: [SIMD3<Float>] = []
        for i in centres.indices {
            let d = centres[min(i + 1, centres.count - 1)] - centres[max(i - 1, 0)]
            tangents.append(simd_length(d) > 0 ? simd_normalize(d) : [0, 0, 1])
        }
        func frame(_ i: Int) -> (SIMD3<Float>, SIMD3<Float>) {
            var side = simd_cross(tangents[i], up)
            if simd_length(side) < 0.1 { side = simd_cross(tangents[i], [1, 0, 0]) }
            side = simd_normalize(side)
            return (side, simd_cross(side, tangents[i]))
        }
        // Rounded cap: k = 0 is the pole, k = 4 meets the tube
        func cap(_ i: Int, _ k: Int, _ direction: Float) -> [SIMD3<Float>] {
            let angle = Float(k) / 5 * .pi / 2
            let (side, top) = frame(i)
            let radius = widths[i] * max(sin(angle), 0.001)
            let out = tangents[i] * (direction * widths[i] * rounded * cos(angle))
            return ring(centre: centres[i] + out, across: side * radius, depth: top * radius * flatten)
        }
        for k in 0..<5 { rings.append(cap(0, k, -1)) }
        for i in centres.indices {
            let (side, top) = frame(i)
            rings.append(ring(centre: centres[i], across: side * widths[i], depth: top * widths[i] * flatten))
        }
        for k in stride(from: 4, through: 0, by: -1) { rings.append(cap(centres.count - 1, k, 1)) }
        return rings
    }
}

// MARK: - A mesh we can reshape every frame

private struct Vertex {
    var position: SIMD3<Float> = .zero
    var normal: SIMD3<Float> = .zero
    var tangent: SIMD3<Float> = .zero
    var bitangent: SIMD3<Float> = .zero
    var uv: SIMD2<Float> = .zero
}

@MainActor
private final class Surface {
    private let mesh: LowLevelMesh
    private let rows: Int
    private let columns: Int
    private(set) var entity: ModelEntity?

    init?(rows: Int, columns: Int, material: RealityKit.Material) {
        self.rows = rows
        self.columns = columns
        var d = LowLevelMesh.Descriptor()
        d.vertexCapacity = rows * columns
        d.indexCapacity = (rows - 1) * (columns - 1) * 6
        d.indexType = .uint32
        d.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
            .init(semantic: .tangent, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.tangent)!),
            .init(semantic: .bitangent, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.bitangent)!),
            .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.uv)!),
        ]
        d.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        guard let mesh = try? LowLevelMesh(descriptor: d) else { return nil }
        self.mesh = mesh

        mesh.withUnsafeMutableIndices { raw in
            let out = raw.bindMemory(to: UInt32.self)
            var n = 0
            for r in 0..<(rows - 1) {
                for c in 0..<(columns - 1) {
                    let a = UInt32(r * columns + c), b = a + UInt32(columns)
                    for index in [a, b, a + 1, a + 1, b, b + 1] {
                        out[n] = index
                        n += 1
                    }
                }
            }
        }
        guard let resource = try? MeshResource(from: mesh) else { return nil }
        entity = ModelEntity(mesh: resource, materials: [material])
    }

    func update(_ rings: [[SIMD3<Float>]]) {
        guard rings.count == rows, rings[0].count == columns else { return }
        var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var high = -low
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let out = raw.bindMemory(to: Vertex.self)
            for r in 0..<rows {
                for c in 0..<columns {
                    let p = rings[r][c]
                    let left = rings[r][c == 0 ? columns - 2 : c - 1]
                    let right = rings[r][c == columns - 1 ? 1 : c + 1]
                    let du = right - left
                    let dv = rings[min(r + 1, rows - 1)][c] - rings[max(r - 1, 0)][c]
                    var n = simd_cross(dv, du)
                    if simd_length_squared(n) < 1e-14 {
                        // The pole of a cap: point away from the neighbouring ring
                        let other = rings[r == 0 ? 1 : rows - 2]
                        n = p - other.dropLast().reduce(SIMD3<Float>.zero, +) / Float(columns - 1)
                    }
                    var v = Vertex()
                    v.position = p
                    v.normal = simd_length_squared(n) > 0 ? simd_normalize(n) : [0, 1, 0]
                    v.tangent = simd_length_squared(du) > 0 ? simd_normalize(du) : [1, 0, 0]
                    v.bitangent = simd_cross(v.normal, v.tangent)
                    v.uv = [Float(c) / Float(columns - 1) * 3, Float(r) / Float(rows - 1) * 6]
                    out[r * columns + c] = v
                    low = simd_min(low, p)
                    high = simd_max(high, p)
                }
            }
        }
        mesh.parts.replaceAll([
            LowLevelMesh.Part(indexCount: (rows - 1) * (columns - 1) * 6, topology: .triangle,
                              bounds: BoundingBox(min: low, max: high))
        ])
    }
}
