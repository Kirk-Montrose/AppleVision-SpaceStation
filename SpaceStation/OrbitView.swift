import SwiftUI
import RealityKit

struct OrbitView: View {
    @State private var updates: EventSubscription?
    @State private var handUpdates: EventSubscription?
    @State private var dragStart: SIMD3<Float>?
    @State private var scaleStart: SIMD3<Float>?
    @State private var gloves = GloveRig()
    @State private var hands = HandTracker()

    private let earthRadius: Float = 40
    private let earthCenter: SIMD3<Float> = [0, -48, -45]
    private let eye: SIMD3<Float> = [0, 1.4, 0]

    var body: some View {
        RealityView { content in
            let world = Entity()
            content.add(world)
            content.add(gloves.root)
            if let stars = Realism.stars(radius: 150, count: 1600) { world.addChild(stars) }
            addSun(to: world)
            handUpdates = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated {
                    hands.refresh(dt: Float(event.deltaTime))
                    gloves.apply(hands.left, isLeft: true)
                    gloves.apply(hands.right, isLeft: false)
                }
            }

            let earth = await Realism.earth(centre: earthCenter, radius: earthRadius, eye: eye, latitude: 28, longitude: 15)
            world.addChild(earth)
            if let glow = await Realism.atmosphere(centre: earthCenter, radius: earthRadius, eye: eye) {
                world.addChild(glow)
            }

            // Rises over the horizon, crosses behind the station and sets again
            let moon = OrbitingMoon(around: earthCenter, radius: 8, distance: 105,
                                    peak: [0, 0.72, -0.7], across: [-1, 0, 0], start: -0.42)
            world.addChild(moon.root)
            await moon.load()

            // station.usdz ships inside the app bundle (SpaceStation folder).
            guard let station = try? await Entity(named: "station", in: .main) else {
                print("station.usdz is missing from the app bundle")
                return
            }
            // holder is what you grab and resize; bobber floats inside it.
            // The station is 2.4 m wide, just above eye level, 3 m in front of you.
            let holder = Entity()
            holder.name = "StationHolder"
            let bobber = Entity()
            // Lean towards you, so you look down onto the rings
            bobber.orientation = simd_quatf(angle: 0.42, axis: [1, 0, 0])
            let fit = Entity()
            fit.addChild(station)
            bobber.addChild(fit)
            holder.addChild(bobber)

            let bounds = station.visualBounds(relativeTo: fit)
            let size = bounds.extents.max()
            let factor: Float = size > 0 ? 2.4 / size : 1
            fit.scale = .init(repeating: factor)
            fit.position = -bounds.center * factor

            holder.position = [0, 2.1, -3]
            holder.components.set(CollisionComponent(shapes: [
                .generateBox(size: bounds.extents * factor)
            ]))
            holder.components.set(InputTargetComponent())
            world.addChild(holder)

            // Sunlight and Earth bounce on the metal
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
                moon.update(dt: dt)
                bobber.position.y = 0.03 * sin(time * 0.6)
                earth.orientation *= simd_quatf(angle: 0.004 * dt, axis: [0, 1, 0])
            }
        }
        .task { await gloves.dress() }
        .task { await hands.trackHands() }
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

    private func addSun(to world: Entity) {
        let sun = DirectionalLight()
        sun.light.intensity = 5000
        sun.look(at: .zero, from: [-4, 6, 3], relativeTo: nil)
        world.addChild(sun)
    }
}
