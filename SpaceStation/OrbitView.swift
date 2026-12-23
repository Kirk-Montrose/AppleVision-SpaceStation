import SwiftUI
import RealityKit
import CoreGraphics

struct OrbitView: View {
    @State private var updates: EventSubscription?
    @State private var dragStart: SIMD3<Float>?
    @State private var scaleStart: SIMD3<Float>?
    @State private var gloves = GloveRig()
    @State private var hands = HandTracker()

    private let earthRadius: Float = 40
    private let earthCenter: SIMD3<Float> = [0, -43, -10]
    private let eye: SIMD3<Float> = [0, 1.4, 0]

    var body: some View {
        RealityView { content in
            let world = Entity()
            content.add(world)
            content.add(gloves.root)
            addStars(to: world)
            addSun(to: world)

            let earth = await makeEarth()
            world.addChild(earth)
            if let glow = await makeAtmosphere() {
                world.addChild(glow)
            }

            // station.usdz ships inside the app bundle (SpaceStation folder).
            guard let station = try? await Entity(named: "station", in: .main) else {
                print("station.usdz is missing from the app bundle")
                return
            }
            // holder is what you grab and resize; bobber floats inside it.
            // The station is 2 m wide, centred, 3 m in front of you.
            let holder = Entity()
            holder.name = "StationHolder"
            let bobber = Entity()
            let fit = Entity()
            fit.addChild(station)
            bobber.addChild(fit)
            holder.addChild(bobber)

            let bounds = station.visualBounds(relativeTo: fit)
            let size = bounds.extents.max()
            let factor: Float = size > 0 ? 2.0 / size : 1
            fit.scale = .init(repeating: factor)
            fit.position = -bounds.center * factor

            holder.position = [0, 1.4, -3]
            holder.components.set(CollisionComponent(shapes: [
                .generateBox(size: bounds.extents * factor)
            ]))
            holder.components.set(InputTargetComponent())
            world.addChild(holder)

            // Hull plating, plus sunlight and Earth bounce on the metal
            await Realism.addPanels(to: station)
            if let light = await Realism.spaceLight() {
                world.addChild(light)
                let lit = ImageBasedLightReceiverComponent(imageBasedLight: light)
                holder.components.set(lit)
                gloves.root.components.set(lit)
            }

            let mainRing = station.findEntity(named: "MainRing")
            let upperRing = station.findEntity(named: "UpperRing")
            var time: Float = 0

            updates = content.subscribe(to: SceneEvents.Update.self) { event in
                let dt = Float(event.deltaTime)
                time += dt
                // Rings spin about their own Blender Z axis, which the
                // USD export kept as each ring's local Z.
                mainRing?.orientation *= simd_quatf(angle: 0.19 * dt, axis: [0, 0, 1])
                upperRing?.orientation *= simd_quatf(angle: -0.29 * dt, axis: [0, 0, 1])
                bobber.position.y = 0.03 * sin(time * 0.6)
                earth.orientation = simd_quatf(angle: 0.004 * dt, axis: [1, 0, 0]) * earth.orientation
            }
        }
        .task { await gloves.dress() }
        .task { await hands.trackHands { [gloves] in gloves.apply($0) } }
        .gesture(moveGesture)
        .simultaneousGesture(resizeGesture)
    }

    private var moveGesture: some Gesture {
        DragGesture()
            .targetedToAnyEntity()
            .onChanged { value in
                guard let parent = value.entity.parent else { return }
                let origin = dragStart ?? value.entity.position
                dragStart = origin
                let from = value.convert(value.startLocation3D, from: .local, to: parent)
                let to = value.convert(value.location3D, from: .local, to: parent)
                value.entity.position = origin + (to - from)
            }
            .onEnded { _ in dragStart = nil }
    }

    private var resizeGesture: some Gesture {
        MagnifyGesture()
            .targetedToAnyEntity()
            .onChanged { value in
                let origin = scaleStart ?? value.entity.scale
                scaleStart = origin
                let size = min(max(origin.x * Float(value.magnification), 0.25), 4)
                value.entity.scale = .init(repeating: size)
            }
            .onEnded { _ in scaleStart = nil }
    }

    private func makeEarth() async -> Entity {
        let earth = ModelEntity(mesh: .generateSphere(radius: earthRadius),
                                materials: [await Realism.earthMaterial()])
        earth.position = earthCenter
        // Turn the poles to the sides so the texture pinch stays out of view
        earth.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        return earth
    }

    /// A soft blue band that follows Earth's horizon as seen from where you stand.
    private func makeAtmosphere() async -> Entity? {
        let toCenter = earthCenter - eye
        let distance = simd_length(toCenter)
        let axis = toCenter / distance
        let side = simd_normalize(simd_cross(axis, [1, 0, 0]))
        let up = simd_cross(axis, side)

        let limb = asin(earthRadius / distance)
        let tangent = sqrt(distance * distance - earthRadius * earthRadius)
        let inner: Float = -0.07   // radians over the planet
        let outer: Float = 0.05    // radians out into space
        let rows = 24
        let segments = 180

        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        for row in 0...rows {
            let u = Float(row) / Float(rows)
            let angle = limb + inner + (outer - inner) * u
            var reach = tangent
            if angle < limb {
                // Stay just in front of the surface
                let s = distance * sin(angle)
                let inside = max(earthRadius * earthRadius - s * s, 0)
                reach = distance * cos(angle) - sqrt(inside) - 0.15
            }
            for i in 0...segments {
                let turn = Float(i) / Float(segments) * 2 * .pi
                let across = side * cos(turn) + up * sin(turn)
                let ray = axis * cos(angle) + across * sin(angle)
                positions.append(eye + ray * reach)
                uvs.append([u, 0.5])
            }
        }
        let stride = UInt32(segments + 1)
        for row in 0..<UInt32(rows) {
            for i in 0..<UInt32(segments) {
                let a = row * stride + i
                let b = a + stride
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }

        var descriptor = MeshDescriptor(name: "atmosphere")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)

        guard let image = glowImage(peak: -inner / (outer - inner)),
              let mesh = try? MeshResource.generate(from: [descriptor]),
              let texture = try? await TextureResource(image: image,
                                                       options: .init(semantic: .color))
        else { return nil }

        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        material.blending = .transparent(opacity: 1.0)
        material.faceCulling = .none
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// Gradient that is brightest at the horizon and fades out on both sides.
    private func glowImage(peak: Float) -> CGImage? {
        let width = 256
        var pixels: [UInt8] = []
        for _ in 0..<4 {
            for x in 0..<width {
                let u = Float(x) / Float(width - 1)
                let t = u < peak ? u / peak : (1 - u) / (1 - peak)
                let alpha = t * t * 0.9
                // premultiplied colour
                pixels += [UInt8(90 * alpha), UInt8(170 * alpha),
                           UInt8(255 * alpha), UInt8(255 * alpha)]
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: 4, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    private func addSun(to world: Entity) {
        let sun = DirectionalLight()
        sun.light.intensity = 5000
        sun.look(at: .zero, from: [-4, 6, 3], relativeTo: nil)
        world.addChild(sun)
    }

    private func addStars(to world: Entity) {
        let mesh = MeshResource.generateSphere(radius: 0.12)
        let material = UnlitMaterial(color: .white)
        for _ in 0..<700 {
            let star = ModelEntity(mesh: mesh, materials: [material])
            let direction = simd_normalize(SIMD3<Float>(.random(in: -1...1),
                                                        .random(in: -1...1),
                                                        .random(in: -1...1)))
            star.position = direction * 150
            star.scale = .init(repeating: .random(in: 0.3...1.0))
            world.addChild(star)
        }
    }
}
