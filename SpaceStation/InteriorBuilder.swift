import Foundation
import RealityKit
import UIKit

/// Animated pieces of the interior that the rig drives every frame.
final class InteriorRefs {
    var targets: [ModelEntity] = []
    var targetBases: [SIMD3<Float>] = []
    var freeSpots: [SIMD3<Float>] = []   // where a target can go after a hit
    var blinkers: [Entity] = []          // small LEDs, toggled on a phase
    var spinners: [(Entity, Float)] = [] // things that rotate in place (door wheel, targets)
    var floaters: [(Entity, SIMD3<Float>, Float)] = []
    var holoHolder = Entity()            // mini station goes here when loaded
    var earth: ModelEntity?
    let scoreHolder = Entity()

    func showScore(_ score: Int) {
        for child in Array(scoreHolder.children) { child.removeFromParent() }
        let text = textEnt("TARGETS  \(score)", size: 0.16,
                           unlitMat(UIColor(red: 1, green: 0.62, blue: 0.15, alpha: 1)))
        text.position = [0, 0, 0.04]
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

/// Builds the whole station interior in world space (user starts at the
/// origin, facing -Z, floor at y = 0). Hub centre is at (0, 0, -1).
enum InteriorBuilder {
    static let hub = SIMD3<Float>(0, 0, -1)
    static let hubRadius: Float = 4.2
    static let wallHeight: Float = 3.3
    static let corridorLength: Float = 8
    static let corridorEndZ: Float = hub.z - hubRadius - corridorLength

    // Shared materials
    private static let hull = pbrMat(UIColor(white: 0.62, alpha: 1), rough: 0.42, metal: 0.75)
    private static let hullAlt = pbrMat(UIColor(white: 0.5, alpha: 1), rough: 0.48, metal: 0.75)
    private static let dark = pbrMat(UIColor(white: 0.16, alpha: 1), rough: 0.55, metal: 0.6)
    private static let floorMat = pbrMat(UIColor(white: 0.28, alpha: 1), rough: 0.6, metal: 0.7)
    private static let brass = pbrMat(UIColor(red: 0.72, green: 0.57, blue: 0.28, alpha: 1), rough: 0.3, metal: 0.85)
    private static let orange = pbrMat(UIColor(red: 0.9, green: 0.45, blue: 0.12, alpha: 1), rough: 0.45, metal: 0.3)
    private static let stripWarm = unlitMat(UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1))
    private static let stripCyan = unlitMat(UIColor(red: 0.45, green: 0.9, blue: 1, alpha: 1))
    private static let screenCyan = unlitMat(UIColor(red: 0.15, green: 0.75, blue: 0.95, alpha: 1))
    private static let screenAmber = unlitMat(UIColor(red: 1, green: 0.62, blue: 0.15, alpha: 1))
    private static let ledRed = unlitMat(.red)
    private static let ledGreen = unlitMat(UIColor(red: 0.3, green: 1, blue: 0.45, alpha: 1))

    /// The closest clear patch of floor: the open ring around the holo table
    /// (inside the consoles), or the lane down the corridor.
    static func nearestStandingPoint(to p: SIMD3<Float>) -> SIMD3<Float> {
        let offset = SIMD2<Float>(p.x - hub.x, p.z - hub.z)
        let distance = simd_length(offset)
        let direction = distance > 0.001 ? offset / distance : [0, 1]
        let ring = direction * min(max(distance, 1.0), 2.5)
        let inHub = SIMD3<Float>(hub.x + ring.x, 0, hub.z + ring.y)
        let inCorridor = SIMD3<Float>(min(max(p.x, -0.8), 0.8), 0,
                                      min(max(p.z, corridorEndZ + 0.9), hub.z - 2))
        let floor = SIMD3<Float>(p.x, 0, p.z)
        return simd_distance(floor, inHub) <= simd_distance(floor, inCorridor) ? inHub : inCorridor
    }

    static func build() -> (root: Entity, refs: InteriorRefs) {
        let root = Entity()
        root.name = "Interior"
        let refs = InteriorRefs()

        buildHub(root: root, refs: refs)
        buildCorridor(root: root, refs: refs)
        buildConsoles(root: root, refs: refs)
        buildHoloTable(root: root, refs: refs)
        buildProps(root: root, refs: refs)
        buildOutside(root: root, refs: refs)
        buildTargets(root: root, refs: refs)

        return (root, refs)
    }

    // MARK: - Hub shell

    private static func buildHub(root: Entity, refs: InteriorRefs) {
        let c = hub, r = hubRadius, h = wallHeight

        // Floor and ceiling discs, with trim rings and radial light strips.
        root.addChild(cylEnt(0.1, r + 0.25, floorMat, at: [c.x, -0.05, c.z]))
        root.addChild(cylEnt(0.1, r + 0.25, dark, at: [c.x, h + 0.05, c.z]))
        for ringR in [Float(1.2), 2.4, 3.6] {
            let ring = torusEnt(ringR, 0.022, brass)
            ring.position = [c.x, 0.012, c.z]
            ring.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            root.addChild(ring)
        }
        for i in 0..<8 {
            let a = Float(i) * .pi / 4
            let strip = boxEnt([0.07, 0.012, 2.9], stripCyan,
                               at: [c.x + sin(a) * 2.15, 0.008, c.z + cos(a) * 2.15], rotY: a)
            root.addChild(strip)
        }
        // Ceiling light ring + the hub's main light.
        let ceilRing = torusEnt(1.5, 0.05, stripWarm)
        ceilRing.position = [c.x, h - 0.06, c.z]
        ceilRing.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        root.addChild(ceilRing)
        let hubLight = Entity()
        hubLight.components.set(PointLightComponent(color: .white, intensity: 2600, attenuationRadius: 11))
        hubLight.position = [c.x, h - 0.5, c.z]
        root.addChild(hubLight)

        // Wall panels. Skipped segments: corridor mouth (-Z), three
        // portholes (left / -X side), airlock (+Z, behind the user).
        let segments = 18
        for i in 0..<segments {
            let a = Float(i) * 2 * .pi / Float(segments)
            let dir = SIMD3<Float>(sin(a), 0, cos(a))       // outward
            let pos = SIMD3<Float>(c.x + dir.x * r, h / 2, c.z + dir.z * r)
            let isCorridor = abs(dir.z + 1) < 0.2 && abs(dir.x) < 0.45
            let isAirlock = abs(dir.z - 1) < 0.2 && abs(dir.x) < 0.45
            let isPorthole = dir.x < -0.82
            if isCorridor || isAirlock { continue }
            if isPorthole {
                buildPorthole(root: root, at: pos, centre: c)
                continue
            }
            let panel = boxEnt([1.42, h, 0.12], i % 2 == 0 ? hull : hullAlt, at: pos)
            panel.look(at: [c.x, h / 2, c.z], from: pos, relativeTo: nil)
            root.addChild(panel)
            // Inset detail + a light slit on some panels.
            let inward = -dir
            let insetPos = pos + inward * 0.075
            let inset = boxEnt([0.9, 2.2, 0.03], dark, at: [insetPos.x, h / 2, insetPos.z])
            inset.look(at: [c.x, h / 2, c.z], from: insetPos, relativeTo: nil)
            root.addChild(inset)
            if i % 3 == 0 {
                let slitPos = pos + inward * 0.1
                let slit = boxEnt([0.05, 2.6, 0.02], stripWarm, at: [slitPos.x, h / 2, slitPos.z])
                slit.look(at: [c.x, h / 2, c.z], from: slitPos, relativeTo: nil)
                root.addChild(slit)
            }
            if i % 4 == 1 {
                let ledPos = pos + inward * 0.11 + SIMD3<Float>(0, 1.15, 0)
                let led = boxEnt([0.07, 0.07, 0.03], i % 8 == 1 ? ledRed : ledGreen, at: ledPos)
                led.look(at: [c.x, ledPos.y, c.z], from: ledPos, relativeTo: nil)
                root.addChild(led)
                refs.blinkers.append(led)
            }
        }

        buildAirlock(root: root, refs: refs, at: [c.x, 0, c.z + r])
    }

    private static func buildPorthole(root: Entity, at pos: SIMD3<Float>, centre: SIMD3<Float>) {
        let y: Float = 1.7
        let frame = torusEnt(0.58, 0.07, brass)
        frame.position = [pos.x, y, pos.z]
        frame.look(at: [centre.x, y, centre.z], from: frame.position, relativeTo: nil)
        root.addChild(frame)
        // Four bolts and a small label light under each porthole.
        for k in 0..<4 {
            let a = Float(k) * .pi / 2 + .pi / 4
            let bolt = ModelEntity(mesh: .generateSphere(radius: 0.035), materials: [brass])
            let local = SIMD3<Float>(cos(a) * 0.58, sin(a) * 0.58, 0)
            bolt.position = frame.position + frame.orientation.act(local)
            root.addChild(bolt)
        }
        let under = pos + (centre - pos) * 0.02
        root.addChild(boxEnt([0.3, 0.04, 0.03], stripCyan, at: [under.x, 0.92, under.z]))
    }

    private static func buildAirlock(root: Entity, refs: InteriorRefs, at wallPos: SIMD3<Float>) {
        // Door slab in the +Z wall gap, with cross brace, wheel and lights.
        let door = boxEnt([1.7, 2.7, 0.14], dark, at: [wallPos.x, 1.35, wallPos.z - 0.05])
        root.addChild(door)
        for s: Float in [-1, 1] {
            let brace = boxEnt([0.14, 2.6, 0.05], brass,
                               at: [wallPos.x, 1.35, wallPos.z - 0.14], rotZ: s * 0.55)
            root.addChild(brace)
        }
        let wheel = torusEnt(0.21, 0.03, ledRed)
        wheel.position = [wallPos.x + 0.55, 1.35, wallPos.z - 0.18]
        root.addChild(wheel)
        refs.spinners.append((wheel, 0.8))
        // Hazard stripes on the floor in front of the door.
        for i in 0..<7 {
            let stripeMat: RealityKit.Material = i % 2 == 0 ? unlitMat(UIColor(red: 0.95, green: 0.75, blue: 0.1, alpha: 1)) : dark
            root.addChild(boxEnt([0.24, 0.012, 0.5], stripeMat,
                                 at: [wallPos.x - 0.72 + Float(i) * 0.24, 0.008, wallPos.z - 0.75], rotY: 0.6))
        }
        let sign = textEnt("AIRLOCK 1", size: 0.14, unlitMat(UIColor(red: 1, green: 0.55, blue: 0.2, alpha: 1)))
        sign.position = [wallPos.x, 2.95, wallPos.z - 0.16]
        sign.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        root.addChild(sign)
    }

    // MARK: - Corridor

    private static func buildCorridor(root: Entity, refs: InteriorRefs) {
        let startZ = hub.z - hubRadius            // -5.2
        let length = corridorLength
        let midZ = startZ - length / 2
        let w: Float = 1.3                        // half width
        let h: Float = 2.7

        root.addChild(boxEnt([w * 2, 0.1, length], floorMat, at: [0, -0.05, midZ]))
        root.addChild(boxEnt([w * 2, 0.1, length], dark, at: [0, h + 0.05, midZ]))
        root.addChild(boxEnt([0.12, h, length], hull, at: [-w, h / 2, midZ]))
        root.addChild(boxEnt([0.12, h, length], hull, at: [w, h / 2, midZ]))

        // Ribs, ceiling light strips and wall pipes down the tunnel.
        for i in 0..<5 {
            let z = startZ - 0.6 - Float(i) * 1.7
            root.addChild(boxEnt([0.18, h, 0.18], brass, at: [-w + 0.05, h / 2, z]))
            root.addChild(boxEnt([0.18, h, 0.18], brass, at: [w - 0.05, h / 2, z]))
            root.addChild(boxEnt([w * 2, 0.18, 0.18], brass, at: [0, h - 0.05, z]))
            root.addChild(boxEnt([1.1, 0.03, 0.28], stripWarm, at: [0, h - 0.02, z - 0.8]))
            if i % 2 == 0 {
                let light = Entity()
                light.components.set(PointLightComponent(color: UIColor(red: 1, green: 0.93, blue: 0.8, alpha: 1),
                                                         intensity: 700, attenuationRadius: 5))
                light.position = [0, h - 0.4, z - 0.8]
                root.addChild(light)
            }
        }
        for side: Float in [-1, 1] {
            root.addChild(cylEnt(length, 0.045, brass, at: [side * (w - 0.16), h - 0.35, midZ], rotX: .pi / 2))
            root.addChild(cylEnt(length, 0.03, dark, at: [side * (w - 0.16), 0.4, midZ], rotX: .pi / 2))
        }
        // End wall built around a big round window onto space, flanked by beacons.
        let endZ = corridorEndZ
        root.addChild(boxEnt([0.45, h, 0.12], dark, at: [-1.075, h / 2, endZ]))
        root.addChild(boxEnt([0.45, h, 0.12], dark, at: [1.075, h / 2, endZ]))
        root.addChild(boxEnt([1.7, 0.7, 0.12], dark, at: [0, 0.35, endZ]))
        root.addChild(boxEnt([1.7, 0.32, 0.12], dark, at: [0, h - 0.16, endZ]))
        let frame = torusEnt(0.85, 0.08, brass)
        frame.position = [0, 1.55, endZ + 0.05]
        root.addChild(frame)
        for side: Float in [-1, 1] {
            let beacon = boxEnt([0.09, 0.09, 0.05], ledRed, at: [side * (w - 0.25), h - 0.3, endZ + 0.08])
            root.addChild(beacon)
            refs.blinkers.append(beacon)
        }
        let sign = textEnt("OBSERVATION", size: 0.11, stripWarm)
        sign.position = [0, h - 0.17, endZ + 0.08]
        root.addChild(sign)
    }

    // MARK: - Consoles, holo table, props, outside, targets

    private static func buildConsoles(root: Entity, refs: InteriorRefs) {
        let c = hub
        // Four console stations angled around the hub, facing the centre.
        let spots: [(Float, RealityKit.Material)] = [(0.7, screenCyan), (2.2, screenAmber), (3.9, screenCyan), (5.5, screenAmber)]
        for (a, screenMat) in spots {
            let dir = SIMD3<Float>(sin(a), 0, cos(a))
            let pos = SIMD3<Float>(c.x + dir.x * 3.1, 0, c.z + dir.z * 3.1)
            let station = Entity()
            station.position = pos
            station.look(at: [c.x, 0, c.z], from: pos, relativeTo: nil)
            root.addChild(station)

            station.addChild(boxEnt([1.5, 0.75, 0.55], dark, at: [0, 0.375, 0]))
            station.addChild(boxEnt([1.5, 0.06, 0.6], hull, at: [0, 0.78, 0]))
            let screen = boxEnt([1.3, 0.62, 0.04], screenMat, at: [0, 1.22, 0.16], rotX: -0.32)
            station.addChild(screen)
            station.addChild(boxEnt([1.34, 0.68, 0.03], dark, at: [0, 1.22, 0.19], rotX: -0.32))
            // Keyboard buttons: a grid of little glowing cubes.
            for row in 0..<3 {
                for col in 0..<7 {
                    let m = (row * 7 + col) % 5 == 0 ? ledRed : ((row + col) % 3 == 0 ? ledGreen : stripCyan)
                    station.addChild(boxEnt([0.09, 0.025, 0.09], m,
                                            at: [-0.54 + Float(col) * 0.18, 0.83, -0.12 + Float(row) * 0.15]))
                }
            }
            let led = boxEnt([0.06, 0.06, 0.03], ledGreen, at: [0.62, 1.05, 0.1])
            station.addChild(led)
            refs.blinkers.append(led)
        }

        // Score board on the corridor-side wall of the hub, right of the mouth.
        // Text reads along +Z, so that's the side turned to the room.
        func face(_ e: Entity, at position: SIMD3<Float>) {
            e.look(at: [c.x, position.y, c.z], from: position, relativeTo: nil, forward: .positiveZ)
            root.addChild(e)
        }
        face(boxEnt([1.15, 0.6, 0.05], dark, at: .zero), at: [2.55, 2.0, c.z - 3.35])
        face(refs.scoreHolder, at: [2.48, 2.12, c.z - 3.28])
        refs.showScore(0)
        face(textEnt("RIGHT PINCH: FIRE", size: 0.07, stripCyan), at: [2.48, 2.52, c.z - 3.24])
        face(textEnt("LEFT PINCH: TELEPORT", size: 0.07, stripCyan), at: [2.48, 2.4, c.z - 3.24])
    }

    private static func buildHoloTable(root: Entity, refs: InteriorRefs) {
        let c = hub
        root.addChild(cylEnt(0.85, 0.55, dark, at: [c.x, 0.425, c.z]))
        root.addChild(cylEnt(0.05, 0.75, brass, at: [c.x, 0.88, c.z]))
        let glowDisc = cylEnt(0.02, 0.62, stripCyan, at: [c.x, 0.92, c.z])
        root.addChild(glowDisc)
        let light = Entity()
        light.components.set(PointLightComponent(color: UIColor(red: 0.4, green: 0.85, blue: 1, alpha: 1),
                                                 intensity: 500, attenuationRadius: 3.5))
        light.position = [c.x, 1.5, c.z]
        root.addChild(light)
        refs.holoHolder.position = [c.x, 1.45, c.z]
        root.addChild(refs.holoHolder)
    }

    private static func buildProps(root: Entity, refs: InteriorRefs) {
        // Crate stacks in two corners.
        let crateSpots: [SIMD3<Float>] = [[-3.0, 0, 0.9], [3.1, 0, 0.2]]
        for base in crateSpots {
            root.addChild(boxEnt([0.8, 0.8, 0.8], orange, at: base + [0, 0.4, 0]))
            root.addChild(boxEnt([0.62, 0.62, 0.62], hull, at: base + [0.15, 1.11, 0.05], rotY: 0.4))
            root.addChild(boxEnt([0.5, 0.5, 0.5], dark, at: base + [-0.75, 0.25, 0.3], rotY: -0.3))
        }
        // Canisters with brass bands along the right wall.
        for i in 0..<3 {
            let p = SIMD3<Float>(3.45, 0, -2.6 + Float(i) * 0.75)
            root.addChild(cylEnt(1.15, 0.3, hull, at: p + [0, 0.575, 0]))
            root.addChild(cylEnt(0.06, 0.315, brass, at: p + [0, 0.9, 0]))
            root.addChild(cylEnt(0.06, 0.315, brass, at: p + [0, 0.25, 0]))
            let led = boxEnt([0.06, 0.06, 0.04], i == 1 ? ledRed : ledGreen, at: p + [-0.2, 1.0, 0.22])
            root.addChild(led)
            refs.blinkers.append(led)
        }
        // Zero-g floaters: a tool, a sphere and a cube drifting in the hub.
        let tool = Entity()
        tool.addChild(boxEnt([0.05, 0.05, 0.34], brass, at: [0, 0, 0]))
        tool.addChild(boxEnt([0.11, 0.11, 0.08], dark, at: [0, 0, -0.2]))
        tool.position = [-1.3, 1.9, -2.6]
        root.addChild(tool)
        refs.floaters.append((tool, tool.position, 0.7))
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.09), materials: [orange])
        ball.position = [1.6, 2.2, -3.2]
        root.addChild(ball)
        refs.floaters.append((ball, ball.position, 1.9))
        let cube = boxEnt([0.14, 0.14, 0.14], hull, at: [0.9, 1.5, 0.9], rotY: 0.5)
        root.addChild(cube)
        refs.floaters.append((cube, cube.position, 3.4))
    }

    private static func buildOutside(root: Entity, refs: InteriorRefs) {
        // Earth and stars, seen through the portholes and the corridor window.
        let earth = ModelEntity(mesh: .generateSphere(radius: 17),
                                materials: [pbrMat(UIColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1), rough: 0.85)])
        earth.position = [-30, -13, -16]
        earth.name = "InteriorEarth"
        root.addChild(earth)
        refs.earth = earth
        let starMat = unlitMat(.white)
        let starMesh = MeshResource.generateSphere(radius: 0.35)
        for _ in 0..<260 {
            let d = simd_normalize(SIMD3<Float>(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1)))
            let star = ModelEntity(mesh: starMesh, materials: [starMat])
            star.position = d * 85 + SIMD3<Float>(0, 0, -6)
            star.scale = .init(repeating: .random(in: 0.4...1.3))
            root.addChild(star)
        }
        let sun = DirectionalLight()
        sun.light.color = .white
        sun.light.intensity = 1800
        sun.look(at: .zero, from: [-6, 8, 4], relativeTo: nil)
        root.addChild(sun)
    }

    private static func buildTargets(root: Entity, refs: InteriorRefs) {
        let spots: [SIMD3<Float>] = [
            [0, 1.7, -8.6], [0.7, 2.0, -11.6], [-0.8, 1.4, -10.2],
            [-2.2, 1.9, -3.4], [2.4, 2.3, -4.4], [0, 2.5, -1.0],
        ]
        refs.freeSpots = [[-1.2, 2.4, -0.2], [1.5, 1.9, -2.6], [0.6, 1.2, -7.4], [-0.6, 2.0, -12.2]]
        let mats: [RealityKit.Material] = [
            unlitMat(UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 1)),
            unlitMat(UIColor(red: 0.3, green: 1, blue: 0.5, alpha: 1)),
            unlitMat(UIColor(red: 0.4, green: 0.8, blue: 1, alpha: 1)),
        ]
        for (i, p) in spots.enumerated() {
            let t = torusEnt(0.23, 0.035, mats[i % mats.count])
            t.name = "target"
            t.position = p
            root.addChild(t)
            refs.spinners.append((t, i % 2 == 0 ? 0.9 : -1.2))
            refs.targets.append(t)
            refs.targetBases.append(p)
        }
    }
}
