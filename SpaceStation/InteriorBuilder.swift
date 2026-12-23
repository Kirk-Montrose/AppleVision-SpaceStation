import Foundation
import RealityKit
import UIKit

/// Animated pieces of the interior that the rig drives every frame.
@MainActor
final class InteriorRefs {
    var targets: [Entity] = []
    var targetBases: [SIMD3<Float>] = []
    var freeSpots: [SIMD3<Float>] = []   // where a target can go after a hit
    var blinkers: [Entity] = []
    var spinners: [(Entity, Float)] = []
    var solids: [ModelEntity] = []       // surfaces a tap can land on
    let room = Entity()                  // everything lit by the room
    let holoHolder = Entity()            // miniature station over the table
    var earth: Entity?
    let glow = Entity()                  // Earth's air; see `updateGlow`
    var moon: OrbitingMoon?
    let scoreHolder = Entity()

    func showScore(_ score: Int) {
        for child in Array(scoreHolder.children) { child.removeFromParent() }
        let text = textEnt("TARGETS  \(score)", size: 0.13,
                           unlitMat(UIColor(red: 1, green: 0.62, blue: 0.15, alpha: 1)))
        text.position = [0, 0, 0.02]
        scoreHolder.addChild(text)
    }
}

/// RealityKit.Material / mesh helpers shared by the builder and the gun.
func pbrMat(_ color: UIColor, rough: Float = 0.5, metal: Float = 0.0) -> PhysicallyBasedMaterial {
    var m = PhysicallyBasedMaterial()
    m.baseColor = .init(tint: color)
    m.roughness = .init(floatLiteral: rough)
    m.metallic = .init(floatLiteral: metal)
    return m
}

func unlitMat(_ color: UIColor) -> UnlitMaterial {
    var m = UnlitMaterial()
    m.color = .init(tint: color)
    return m
}

func boxEnt(_ size: SIMD3<Float>, _ material: RealityKit.Material, at pos: SIMD3<Float>,
            rotY: Float = 0, rotX: Float = 0, rotZ: Float = 0) -> ModelEntity {
    let e = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(0.012, size.min() * 0.18)),
                        materials: [material])
    e.position = pos
    if rotY != 0 || rotX != 0 || rotZ != 0 {
        e.orientation = simd_quatf(angle: rotX, axis: [1, 0, 0])
            * simd_quatf(angle: rotY, axis: [0, 1, 0])
            * simd_quatf(angle: rotZ, axis: [0, 0, 1])
    }
    return e
}

func cylEnt(_ height: Float, _ radius: Float, _ material: RealityKit.Material, at pos: SIMD3<Float>,
            rotX: Float = 0, rotZ: Float = 0) -> ModelEntity {
    let e = ModelEntity(mesh: .generateCylinder(height: height, radius: radius), materials: [material])
    e.position = pos
    e.orientation = simd_quatf(angle: rotX, axis: [1, 0, 0]) * simd_quatf(angle: rotZ, axis: [0, 0, 1])
    return e
}

func textEnt(_ string: String, size: Float, _ material: RealityKit.Material) -> Entity {
    let mesh = MeshResource.generateText(string, extrusionDepth: size * 0.18,
                                         font: .systemFont(ofSize: CGFloat(size), weight: .bold),
                                         containerFrame: .zero, alignment: .center,
                                         lineBreakMode: .byWordWrapping)
    let e = ModelEntity(mesh: mesh, materials: [material])
    // Centre the text on its holder.
    let b = e.visualBounds(relativeTo: nil)
    e.position = -b.center
    let holder = Entity()
    holder.addChild(e)
    return holder
}


/// MeshResource has no generateTorus in this SDK, so build one from a
/// MeshDescriptor: a tube swept around a circle, with outward normals
/// and winding checked against the parametric surface.
func torusMesh(majorRadius: Float, minorRadius: Float) -> MeshResource {
    let majorSegments = 56, minorSegments = 14
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []
    for i in 0...majorSegments {
        let a = Float(i) / Float(majorSegments) * 2 * .pi
        let ca = cos(a), sa = sin(a)
        for j in 0...minorSegments {
            let b = Float(j) / Float(minorSegments) * 2 * .pi
            let cb = cos(b), sb = sin(b)
            let centre = SIMD3<Float>(ca * majorRadius, sa * majorRadius, 0)
            let normal = SIMD3<Float>(ca * cb, sa * cb, sb)
            positions.append(centre + normal * minorRadius)
            normals.append(normal)
        }
    }
    let ring = minorSegments + 1
    for i in 0..<majorSegments {
        for j in 0..<minorSegments {
            let a = UInt32(i * ring + j)
            let b = UInt32((i + 1) * ring + j)
            let c = UInt32((i + 1) * ring + j + 1)
            let d = UInt32(i * ring + j + 1)
            indices.append(contentsOf: [a, b, d, b, c, d])
        }
    }
    var desc = MeshDescriptor(name: "torus")
    desc.positions = MeshBuffers.Positions(positions)
    desc.normals = MeshBuffers.Normals(normals)
    desc.primitives = .triangles(indices)
    return (try? MeshResource.generate(from: [desc])) ?? .generateSphere(radius: minorRadius)
}

func torusEnt(_ majorRadius: Float, _ minorRadius: Float, _ material: RealityKit.Material) -> ModelEntity {
    ModelEntity(mesh: torusMesh(majorRadius: majorRadius, minorRadius: minorRadius), materials: [material])
}

/// Loads the interior modelled in Blender/interior.py and dresses it.
///
/// Its lighting is baked: each surface glows with a picture of itself already
/// lit, and only reflections are computed live. The user starts at the origin
/// facing -Z with the floor at y = 0; the hub centre is at (0, 0, -1).
@MainActor
enum InteriorBuilder {
    nonisolated static let hub = SIMD3<Float>(0, 0, -1)
    nonisolated static let corridorEndZ: Float = -13.2

    static func build() async -> (root: Entity, refs: InteriorRefs) {
        let root = Entity()
        let refs = InteriorRefs()
        let room = refs.room
        root.addChild(room)

        if let light = await Realism.interiorLight() {
            root.addChild(light)
            room.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        }
        if let model = try? await Entity(named: "interior", in: .main) {
            await dress(model, refs: refs)
            room.addChild(model)
        } else {
            print("interior.usdz is missing from the app bundle")
        }
        await addTargets(to: room, refs: refs)
        await addHologram(to: room, refs: refs)
        addSigns(to: room, refs: refs)
        await addSpace(to: root, refs: refs)
        return (root, refs)
    }

    /// The closest clear patch of floor: the open ring around the holo table
    /// (inside the furniture), or the lane down the corridor.
    static func nearestStandingPoint(to p: SIMD3<Float>) -> SIMD3<Float> {
        let offset = SIMD2<Float>(p.x - hub.x, p.z - hub.z)
        let distance = simd_length(offset)
        let direction = distance > 0.001 ? offset / distance : [0, 1]
        let ring = direction * min(max(distance, 1.0), 2.25)
        let inHub = SIMD3<Float>(hub.x + ring.x, 0, hub.z + ring.y)
        let inCorridor = SIMD3<Float>(min(max(p.x, -0.5), 0.5), 0,
                                      min(max(p.z, corridorEndZ + 0.8), hub.z - 2))
        let floor = SIMD3<Float>(p.x, 0, p.z)
        return simd_distance(floor, inHub) <= simd_distance(floor, inCorridor) ? inHub : inCorridor
    }

    /// Bounces a floating ball-shaped thing off the walls, floor and table.
    static func keepInside(_ position: SIMD3<Float>, velocity: SIMD3<Float>,
                           radius: Float) -> (SIMD3<Float>, SIMD3<Float>) {
        var p = position, v = velocity
        func bounce(_ n: SIMD3<Float>) {
            let into = simd_dot(v, n)
            if into < 0 { v -= n * into * 1.6 }
        }
        // Down the corridor
        let fits = abs(p.x) < 0.95 && p.y < 2.2
        if p.z < -4.75 && fits || p.z < -5.3 {
            let side = 1.0 - radius
            if abs(p.x) > side { p.x = side * (p.x < 0 ? -1 : 1); bounce([p.x < 0 ? 1 : -1, 0, 0]) }
            if p.y > 2.32 - radius { p.y = 2.32 - radius; bounce([0, -1, 0]) }
            if p.z < corridorEndZ + 0.1 + radius { p.z = corridorEndZ + 0.1 + radius; bounce([0, 0, 1]) }
        } else {
            let out = SIMD3<Float>(p.x - hub.x, 0, p.z - hub.z)
            let far = simd_length(out)
            // The dome closes in towards the top
            let wall = (p.y < 2.3 ? 4.15 : 4.15 - (p.y - 2.3) * 1.1) - radius
            if far > wall {
                let n = -out / far
                p = [hub.x - n.x * wall, p.y, hub.z - n.z * wall]
                bounce(n)
            }
            if p.y > 3.1 - radius { p.y = 3.1 - radius; bounce([0, -1, 0]) }
            if far < 0.76 + radius && p.y < 0.92 + radius {       // holo table
                if p.y > 0.8 || far < 0.01 {
                    p.y = 0.92 + radius
                    bounce([0, 1, 0])
                } else {
                    let n = out / far
                    p = [hub.x + n.x * (0.76 + radius), p.y, hub.z + n.z * (0.76 + radius)]
                    bounce(n)
                }
            }
        }
        if p.y < radius { p.y = radius; bounce([0, 1, 0]) }
        return (p, v)
    }

    // MARK: - Materials

    private static let glows: [String: UIColor] = [
        "void": UIColor(white: 0.03, alpha: 1),      // gaps between plates
        "lamp": UIColor(red: 1, green: 0.96, blue: 0.9, alpha: 1),
        "warm": UIColor(red: 1, green: 0.86, blue: 0.66, alpha: 1),
        "sky": UIColor(red: 0.86, green: 0.94, blue: 1, alpha: 1),
        "cyan": UIColor(red: 0.42, green: 0.9, blue: 1, alpha: 1),
        "amber": UIColor(red: 1, green: 0.62, blue: 0.2, alpha: 1),
        "green": UIColor(red: 0.35, green: 1, blue: 0.5, alpha: 1),
        "red": UIColor(red: 1, green: 0.25, blue: 0.2, alpha: 1),
        "grow": UIColor(red: 1, green: 0.8, blue: 0.93, alpha: 1),
    ]
    private static let roughness: [String: Float] = [
        "deck": 0.95, "deck2": 0.95, "dark": 0.25, "panel": 0.38, "panel2": 0.4, "arch": 0.3, "orange": 0.35,
        "teal": 0.42, "key": 0.45, "fabric": 0.6, "leaf": 0.8, "leaf2": 0.8, "soil": 1,
    ]

    /// Parts are named "bucket_material" by the Blender script.
    private static func dress(_ model: Entity, refs: InteriorRefs) async {
        var baked: [String: TextureResource] = [:]
        for bucket in ["hub", "floor", "hall"] {
            baked[bucket] = try? await TextureResource(named: "bake-\(bucket)")
        }
        var screens: [TextureResource?] = []
        for i in 0..<4 { screens.append(try? await TextureResource(named: "screen\(i)")) }

        func material(bucket: String, paint: String) -> RealityKit.Material {
            if bucket.hasPrefix("Screen"), let index = Int(bucket.dropFirst(6)), let picture = screens[index] {
                var m = UnlitMaterial()
                m.color = .init(texture: .init(picture))
                return m
            }
            if let glow = glows[paint] { return unlitMat(glow) }
            guard let texture = baked[bucket] else {
                return pbrMat(UIColor(red: 0.6, green: 0.08, blue: 0.05, alpha: 1), rough: 0.4)
            }
            let metal = paint == "steel" || paint == "copper"
            var m = pbrMat(metal ? UIColor(white: 0.3, alpha: 1) : .black,
                           rough: metal ? 0.38 : roughness[paint] ?? 0.6, metal: metal ? 1 : 0)
            m.emissiveColor = .init(texture: .init(texture))
            m.emissiveIntensity = metal ? 0.8 : 1
            return m
        }

        func visit(_ entity: Entity, _ inherited: [String]) {
            let split = entity.name.split(separator: "_", maxSplits: 1).map(String.init)
            let known = split.count == 2 && (baked[split[0]] != nil || split[0] == "glow"
                || ["Blink", "Screen", "Spin"].contains { split[0].hasPrefix($0) })
            let name = known ? split : inherited
            if name.count == 2, let part = entity as? ModelEntity, var mesh = part.model {
                mesh.materials = mesh.materials.map { _ in material(bucket: name[0], paint: name[1]) }
                part.model = mesh
                if baked[name[0]] != nil { refs.solids.append(part) }
            }
            if known, split != inherited {
                if split[0].hasPrefix("Blink") { refs.blinkers.append(entity) }
                if split[0] == "SpinWheel" { refs.spinners.append((entity, 0.5)) }
            }
            for child in entity.children { visit(child, name) }
        }
        visit(model, [])
    }

    // MARK: - Things that move

    private static func addTargets(to room: Entity, refs: InteriorRefs) async {
        guard let model = try? await Entity(named: "target", in: .main) else { return }
        refs.freeSpots = [[-1.4, 2.4, 0.3], [1.5, 1.9, -2.4], [0.4, 1.3, -7.2], [-0.4, 1.7, -12.0]]
        let spots: [SIMD3<Float>] = [
            [0, 1.6, -8.6], [0.5, 1.75, -11.4], [-0.5, 1.35, -10.2],
            [-2.2, 2.0, -3.0], [2.1, 2.3, -3.4], [0.2, 2.5, -2.4],
        ]
        let tints = [UIColor(red: 1, green: 0.55, blue: 0.15, alpha: 1),
                     UIColor(red: 0.35, green: 1, blue: 0.55, alpha: 1),
                     UIColor(red: 0.4, green: 0.85, blue: 1, alpha: 1)]
        for (i, spot) in spots.enumerated() {
            let target = model.clone(recursive: true)
            target.recolour(partsNamed: "tint", unlitMat(tints[i % tints.count]))
            let holder = Entity()
            holder.addChild(target)
            holder.position = spot
            holder.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.25)]))
            holder.components.set(InputTargetComponent())
            room.addChild(holder)
            refs.spinners.append((holder, i % 2 == 0 ? 0.5 : -0.7))
            refs.targets.append(holder)
            refs.targetBases.append(spot)
        }
    }

    private static func addHologram(to room: Entity, refs: InteriorRefs) async {
        refs.holoHolder.position = [hub.x, 1.17, hub.z]
        room.addChild(refs.holoHolder)
        guard let model = try? await Entity(named: "station", in: .main) else { return }
        let bounds = model.visualBounds(relativeTo: nil)
        let scale = 0.72 / max(bounds.extents.max(), 0.001)
        let holder = Entity()
        holder.addChild(model)
        holder.scale = .init(repeating: scale)
        holder.position = -bounds.center * scale
        refs.holoHolder.addChild(holder)
    }

    private static func addSigns(to room: Entity, refs: InteriorRefs) {
        // Text reads along +Z, so that's the side turned to the room.
        func face(_ e: Entity, degrees: Float, out: Float, y: Float) {
            let a = degrees * .pi / 180
            e.look(at: [hub.x, y, hub.z], from: [hub.x + sin(a) * out, y, hub.z - cos(a) * out],
                   relativeTo: nil, forward: .positiveZ)
            room.addChild(e)
        }
        let dark = pbrMat(UIColor(white: 0.03, alpha: 1), rough: 0.25)
        for degrees: Float in [-30, 30] {
            face(boxEnt([1.3, 0.24, 0.03], dark, at: .zero), degrees: degrees, out: 4.2, y: 1.84)
        }
        face(refs.scoreHolder, degrees: 30, out: 4.18, y: 1.84)
        refs.showScore(0)
        let cyan = unlitMat(UIColor(red: 0.45, green: 0.9, blue: 1, alpha: 1))
        face(textEnt("TAP YOUR LEFT HAND", size: 0.085, cyan), degrees: -30, out: 4.17, y: 1.88)
        face(textEnt("TO SWITCH TOOLS", size: 0.06, cyan), degrees: -30, out: 4.17, y: 1.77)
    }

    private static let earthCentre = SIMD3<Float>(-45, -34, -45)
    private static let earthRadius: Float = 40

    /// The glow hugs Earth's edge as seen from one spot, so it's rebuilt for
    /// each place you stand. `eye` is in station space.
    static func updateGlow(_ refs: InteriorRefs, eye: SIMD3<Float>) async {
        guard let air = await Realism.atmosphere(centre: earthCentre, radius: earthRadius, eye: eye) else { return }
        refs.glow.children.removeAll()
        refs.glow.addChild(air)
    }

    /// Earth and stars, seen through the windows. Not lit by the room.
    private static func addSpace(to root: Entity, refs: InteriorRefs) async {
        let centre = earthCentre, radius = earthRadius
        let earth = await Realism.earth(centre: centre, radius: radius, eye: [0, 1.5, -4], latitude: 22, longitude: -80, glowing: true)
        root.addChild(earth)
        refs.earth = earth
        // Circles Earth face-on to the windows, so it stays in view for longer
        let peak = SIMD3<Float>(-30, 44, 15)
        let moon = OrbitingMoon(around: centre, radius: 5, distance: 56,
                                peak: peak, across: simd_cross(peak, -centre))
        if let light = await Realism.spaceLight() {     // the room's lamps don't reach out here
            root.addChild(light)
            moon.root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light))
        }
        root.addChild(moon.root)
        refs.moon = moon
        root.addChild(refs.glow)
        await updateGlow(refs, eye: [0, 1.5, 0])
        if let stars = Realism.stars(radius: 160, count: 1600) { root.addChild(stars) }
    }
}

extension Entity {
    /// Swaps the material on every part whose name ends with `suffix`.
    func recolour(partsNamed suffix: String, _ material: RealityKit.Material, inside: Bool = false) {
        let match = inside || name.hasSuffix(suffix)
        if match, let part = self as? ModelEntity, var mesh = part.model {
            mesh.materials = mesh.materials.map { _ in material }
            part.model = mesh
        }
        for child in children { child.recolour(partsNamed: suffix, material, inside: match) }
    }
}
