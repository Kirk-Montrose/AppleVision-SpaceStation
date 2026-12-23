import SwiftUI
import RealityKit
import UIKit

// A cute little 3D space station used as the app's loader / splash:
// a round white hub with a face (eyes, rosy cheeks, an "o" mouth), a
// tilted coral ring with gems spinning around it, solar-panel wings,
// a blinking antenna and equator lights, and a tiny Earth floating
// alongside. It bobs, sways and blinks while it waits for you.
// Built from the shared primitive helpers in InteriorBuilder.swift.
// (Materials are only ever locals here — naming the bare `Material`
// type in a file that imports SwiftUI is what caused the earlier
// 42-error clash, so this file never writes it.)

struct StationLoaderView: View {
    @State private var rig = CuteStationRig()

    var body: some View {
        RealityView { content in
            rig.attach(to: &content)
        }
        .frame(width: 320, height: 250)
    }
}

@MainActor
final class CuteStationRig {
    private let root = Entity()
    private let station = Entity()
    private var ring = Entity()
    private var earth = Entity()
    private var blinkers: [(ModelEntity, Float)] = []
    private var time: Float = 0
    private var built = false
    private var subscription: EventSubscription?

    func attach(to content: inout RealityViewContent) {
        guard !built else { return }
        built = true
        build()
        content.add(root)
        subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                self?.tick(delta: Float(event.deltaTime))
            }
        }
    }

    /// Adds e to parent. The box/cylinder helpers already carry their own
    /// position, so only move e when a real position is given.
    private func add(_ e: Entity, to parent: Entity, at pos: SIMD3<Float>) {
        if pos != .zero { e.position = pos }
        parent.addChild(e)
    }

    private func build() {
        let white = pbrMat(UIColor(white: 0.96, alpha: 1), rough: 0.35)
        let grey = pbrMat(UIColor(white: 0.55, alpha: 1), rough: 0.4, metal: 0.6)
        let coral = pbrMat(UIColor(red: 1.0, green: 0.55, blue: 0.45, alpha: 1), rough: 0.4)
        let navy = pbrMat(UIColor(red: 0.12, green: 0.2, blue: 0.55, alpha: 1), rough: 0.3, metal: 0.3)
        let panelBlue = pbrMat(UIColor(red: 0.3, green: 0.55, blue: 1.0, alpha: 1), rough: 0.25, metal: 0.3)
        let orange = pbrMat(UIColor(red: 0.98, green: 0.6, blue: 0.15, alpha: 1), rough: 0.45)
        let windowDark = pbrMat(UIColor(red: 0.05, green: 0.12, blue: 0.3, alpha: 1), rough: 0.1, metal: 0.2)
        let windowGlow = unlitMat(UIColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 1))
        let black = pbrMat(UIColor(white: 0.05, alpha: 1), rough: 0.3)
        let pink = unlitMat(UIColor(red: 1.0, green: 0.65, blue: 0.75, alpha: 1))
        let warmGlow = unlitMat(UIColor(red: 1.0, green: 0.8, blue: 0.4, alpha: 1))
        let cyanGlow = unlitMat(UIColor(red: 0.4, green: 1.0, blue: 0.95, alpha: 1))
        let redGlow = unlitMat(UIColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1))

        root.addChild(station)

        // Round hub body + belly.
        add(ModelEntity(mesh: .generateSphere(radius: 0.088), materials: [white]), to: station, at: [0, 0, 0])
        add(cylEnt(0.07, 0.056, white, at: [0, -0.095, 0]), to: station, at: .zero)
        // Glass dome on top.
        let dome = ModelEntity(mesh: .generateSphere(radius: 0.046), materials: [windowGlow])
        dome.scale = [1, 0.75, 1]
        add(dome, to: station, at: [0, 0.082, 0])

        // Big front window.
        add(cylEnt(0.014, 0.054, windowDark, at: [0, 0.002, 0.07], rotX: .pi / 2), to: station, at: .zero)
        add(cylEnt(0.014, 0.042, windowGlow, at: [0, 0.002, 0.073], rotX: .pi / 2), to: station, at: .zero)

        // Face: eyes, cheeks, little "o" mouth.
        for side: Float in [-1, 1] {
            add(ModelEntity(mesh: .generateSphere(radius: 0.0085), materials: [black]),
                to: station, at: [side * 0.027, 0.032, 0.082])
            let cheek = ModelEntity(mesh: .generateSphere(radius: 0.011), materials: [pink])
            cheek.scale = [1, 0.8, 0.4]
            add(cheek, to: station, at: [side * 0.052, -0.008, 0.07])
        }
        add(torusEnt(0.013, 0.0035, black), to: station, at: [0, -0.012, 0.086])

        // Tilted spinning ring with gems.
        let ringHolder = Entity()
        ringHolder.orientation = simd_quatf(angle: 1.12, axis: [1, 0, 0]) * simd_quatf(angle: 0.25, axis: [0, 0, 1])
        station.addChild(ringHolder)
        ring = torusEnt(0.168, 0.015, coral)
        ringHolder.addChild(ring)
        let gemMats = [cyanGlow, warmGlow, pink]
        for i in 0..<6 {
            let a = Float(i) / 6 * 2 * .pi
            let gem = ModelEntity(mesh: .generateSphere(radius: 0.011), materials: [gemMats[i % 3]])
            gem.position = [cos(a) * 0.168, sin(a) * 0.168, 0]
            ring.addChild(gem)
        }

        // Solar wings.
        for side: Float in [-1, 1] {
            add(cylEnt(0.1, 0.008, grey, at: [side * 0.125, 0.02, 0], rotZ: .pi / 2), to: station, at: .zero)
            add(boxEnt([0.115, 0.078, 0.006], navy, at: [side * 0.215, 0.02, 0]), to: station, at: .zero)
            add(boxEnt([0.1, 0.06, 0.002], panelBlue, at: [side * 0.215, 0.02, 0.004]), to: station, at: .zero)
        }

        // Antenna with a blinking tip.
        add(cylEnt(0.075, 0.004, grey, at: [0.045, 0.135, 0], rotZ: -0.35), to: station, at: .zero)
        let tip = ModelEntity(mesh: .generateSphere(radius: 0.011), materials: [redGlow])
        add(tip, to: station, at: [0.058, 0.17, 0])
        blinkers.append((tip, 0))

        // Landing pods.
        for side: Float in [-1, 1] {
            add(ModelEntity(mesh: .generateSphere(radius: 0.027), materials: [orange]),
                to: station, at: [side * 0.045, -0.14, 0])
        }

        // Equator lights that chase around the hub.
        for i in 0..<8 {
            let a = Float(i) / 8 * 2 * .pi
            let led = ModelEntity(mesh: .generateSphere(radius: 0.006),
                                  materials: [i % 2 == 0 ? warmGlow : cyanGlow])
            led.position = [cos(a) * 0.089, -0.028, sin(a) * 0.089]
            station.addChild(led)
            blinkers.append((led, Float(i) * 0.55))
        }

        // Tiny Earth floating alongside, with blob continents.
        earth.position = [0.21, -0.15, 0.04]
        root.addChild(earth)
        let ocean = pbrMat(UIColor(red: 0.15, green: 0.4, blue: 0.95, alpha: 1), rough: 0.35)
        let land = pbrMat(UIColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1), rough: 0.5)
        earth.addChild(ModelEntity(mesh: .generateSphere(radius: 0.046), materials: [ocean]))
        for p in [SIMD3<Float>(0.02, 0.03, 0.032), SIMD3<Float>(-0.033, -0.012, 0.03), SIMD3<Float>(0.012, -0.035, 0.026)] {
            let blob = ModelEntity(mesh: .generateSphere(radius: 0.016), materials: [land])
            blob.position = p
            earth.addChild(blob)
        }

        // Stars sprinkled around.
        let starMat = unlitMat(.white)
        for _ in 0..<42 {
            let v = SIMD3<Float>(Float.random(in: -1...1), Float.random(in: -1...1), Float.random(in: -1...1))
            guard simd_length(v) > 0.2 else { continue }
            let star = ModelEntity(mesh: .generateSphere(radius: Float.random(in: 0.002...0.0038)), materials: [starMat])
            star.position = simd_normalize(v) * Float.random(in: 0.4...0.55)
            root.addChild(star)
        }

        // Soft light so the PBR surfaces read in a window.
        let key = Entity()
        key.components.set(PointLightComponent(color: .white, intensity: 50, attenuationRadius: 3))
        key.position = [0.25, 0.3, 0.45]
        root.addChild(key)
        let fill = Entity()
        fill.components.set(PointLightComponent(color: UIColor(red: 0.5, green: 0.8, blue: 1, alpha: 1), intensity: 18, attenuationRadius: 3))
        fill.position = [-0.35, -0.15, 0.3]
        root.addChild(fill)
    }

    private func tick(delta: Float) {
        time += delta
        // Bob and sway like it's floating.
        station.position.y = 0.03 + sin(time * 1.5) * 0.013
        station.orientation = simd_quatf(angle: sin(time * 0.35) * 0.32, axis: [0, 1, 0])
            * simd_quatf(angle: sin(time * 0.55) * 0.05, axis: [1, 0, 0])
        // Ring spins around its own axis, gems and all.
        ring.orientation = simd_quatf(angle: time * 0.9, axis: [0, 0, 1])
        // Tiny Earth turns.
        earth.orientation = simd_quatf(angle: time * 0.5, axis: [0, 1, 0])
        // Lights blink in sequence.
        for (led, phase) in blinkers {
            led.isEnabled = sin(time * 3.2 + phase) > -0.1
        }
    }
}
