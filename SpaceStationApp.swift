import SwiftUI
import RealityKit

@main
struct SpaceStationApp: App {
    var body: some Scene {
        WindowGroup {
            LaunchView()
        }
        .defaultSize(width: 400, height: 250)

        ImmersiveSpace(id: "orbit") {
            OrbitView()
        }
        .immersionStyle(selection: .constant(.full), in: .full)
    }
}

struct LaunchView: View {
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissImmersiveSpace) private var dismissSpace
    @State private var inOrbit = false

    var body: some View {
        VStack(spacing: 24) {
            Text("Space Station").font(.largeTitle)
            Button(inOrbit ? "Return home" : "Go to orbit") {
                Task {
                    if inOrbit {
                        await dismissSpace()
                        inOrbit = false
                    } else if case .opened = await openSpace(id: "orbit") {
                        inOrbit = true
                    }
                }
            }
        }
        .padding()
    }
}

struct OrbitView: View {
    @State private var updates: EventSubscription?

    var body: some View {
        RealityView { content in
            let world = Entity()
            content.add(world)
            addStars(to: world)
            addSun(to: world)

            let earth = await makeEarth()
            world.addChild(earth)

            guard let station = try? await Entity(named: "station") else {
                print("station.usdz is missing from the app target")
                return
            }
            // Fit the station to 2 m wide, 3 m in front of you
            let size = station.visualBounds(relativeTo: nil).extents.max()
            let holder = Entity()
            holder.addChild(station)
            holder.scale = .init(repeating: 2.0 / size)
            holder.position = [0, 1.4, -3]
            world.addChild(holder)

            let mainRing = station.findEntity(named: "MainRing")
            let upperRing = station.findEntity(named: "UpperRing")
            var time: Float = 0

            updates = content.subscribe(to: SceneEvents.Update.self) { event in
                let dt = Float(event.deltaTime)
                time += dt
                // Rings spin about their own Blender Z axis
                mainRing?.orientation *= simd_quatf(angle: 0.19 * dt, axis: [0, 0, 1])
                upperRing?.orientation *= simd_quatf(angle: -0.29 * dt, axis: [0, 0, 1])
                holder.position.y = 1.4 + 0.03 * sin(time * 0.6)
                earth.orientation = simd_quatf(angle: 0.004 * dt, axis: [1, 0, 0]) * earth.orientation
            }
        }
    }

    private func makeEarth() async -> Entity {
        var material = PhysicallyBasedMaterial()
        if let texture = try? await TextureResource(named: "earth") {
            material.baseColor = .init(texture: .init(texture))
        } else {
            material.baseColor = .init(tint: .blue)
        }
        material.roughness = 0.8

        let earth = ModelEntity(mesh: .generateSphere(radius: 40), materials: [material])
        earth.position = [0, -43, -10]
        // Turn the poles to the sides so the texture pinch stays out of view
        earth.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        return earth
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
