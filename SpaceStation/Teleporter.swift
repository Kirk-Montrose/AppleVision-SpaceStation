import Foundation
import RealityKit
import UIKit

/// The jump itself: an arc from the teleporter to the floor, a landing
/// marker, and a quick blink while the station moves. visionOS can't move the
/// player, so the station moves around them instead.
@MainActor
final class Teleporter {
    /// Arc, marker and blink. Lives in player space, not the station.
    let root = Entity()
    /// Called at the moment the station moves, with the player's floor position.
    var onArrive: ((SIMD3<Float>) -> Void)?
    private(set) var isAiming = false

    private let station: Entity
    private let marker = Entity()
    private let pulse: ModelEntity
    private var dots: [ModelEntity] = []
    private let blackout: ModelEntity
    private var aim: SIMD3<Float>?          // station space
    private var time: Float = 0
    private var isLoading = true
    private var jump: (destination: SIMD3<Float>, elapsed: Float, moved: Bool)?

    private let fadeOut: Float = 0.12
    private let hold: Float = 0.05
    private let fadeIn: Float = 0.2
    private let throwSpeed: Float = 7.5

    init(station: Entity) {
        self.station = station
        let glow = unlitMat(UIColor(red: 0.45, green: 0.95, blue: 1, alpha: 1))
        let flat = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])

        for (radius, thickness) in [(Float(0.3), Float(0.012)), (0.22, 0.005)] {
            let ring = torusEnt(radius, thickness, glow)
            ring.orientation = flat
            marker.addChild(ring)
        }
        let disc = cylEnt(0.004, 0.3, unlitMat(UIColor(red: 0.45, green: 0.35, blue: 1, alpha: 1)), at: .zero)
        disc.components.set(OpacityComponent(opacity: 0.35))
        marker.addChild(disc)
        pulse = torusEnt(0.3, 0.006, glow)
        pulse.orientation = flat
        marker.addChild(pulse)
        root.addChild(marker)

        let dot = MeshResource.generateSphere(radius: 0.011)
        for _ in 0..<36 {
            let e = ModelEntity(mesh: dot, materials: [glow])
            dots.append(e)
            root.addChild(e)
        }

        var black = unlitMat(.black)
        black.faceCulling = .none           // seen from inside
        blackout = ModelEntity(mesh: .generateSphere(radius: 0.25), materials: [black])
        root.addChild(blackout)
        hideAim()
    }

    /// Lifts the blackout once the station has loaded.
    func reveal() {
        isLoading = false
        jump = (.zero, fadeOut, true)
    }

    /// Jump to a floor point given in station space.
    func teleport(to point: SIMD3<Float>) {
        // If a jump is already under way this one replaces it.
        let elapsed = jump.map { min($0.elapsed, fadeOut) } ?? 0
        jump = (point, elapsed, false)
        cancelAim()
    }

    /// Follow the arc of something thrown from the tool, to where it lands.
    func aim(from start: SIMD3<Float>, along direction: SIMD3<Float>, dt: Float) {
        let velocity = direction * throwSpeed
        let gravity: Float = 9.8
        // Time until it reaches the floor
        let flight = (velocity.y + (velocity.y * velocity.y + 2 * gravity * max(start.y, 0)).squareRoot()) / gravity
        let landing = start + SIMD3<Float>(velocity.x, 0, velocity.z) * flight

        let wanted = InteriorBuilder.nearestStandingPoint(to: station.convert(position: landing, from: nil))
        let smoothed = aim.map { simd_mix($0, wanted, SIMD3(repeating: 1 - exp(-dt * 18))) } ?? wanted
        // Smoothing can cut a corner, so make sure it's still a clear spot.
        let point = InteriorBuilder.nearestStandingPoint(to: smoothed)
        aim = point
        isAiming = true
        showAim(from: start, to: station.convert(position: point, to: nil), height: max(velocity.y * flight / 4, 0.25))
    }

    /// Let go: jump to where the marker is.
    func releaseAim() {
        if let aim { teleport(to: aim) }
    }

    func cancelAim() {
        guard isAiming else { return }
        aim = nil
        isAiming = false
        hideAim()
    }

    func update(dt: Float, head: simd_float4x4?) {
        time += dt
        updateJump(dt: dt, head: head)
    }

    // MARK: - Aim visuals

    private func showAim(from start: SIMD3<Float>, to floor: SIMD3<Float>, height: Float) {
        marker.isEnabled = true
        marker.position = floor + [0, 0.02, 0]
        marker.orientation = simd_quatf(angle: time, axis: [0, 1, 0])
        let beat = (time * 1.4).truncatingRemainder(dividingBy: 1)
        pulse.scale = .init(repeating: 0.3 + beat)

        // Beads that flow along the arc
        let flow = (time * 2).truncatingRemainder(dividingBy: 1)
        for (i, dot) in dots.enumerated() {
            let t = (Float(i) + flow) / Float(dots.count)
            dot.isEnabled = true
            dot.position = simd_mix(start, marker.position, SIMD3(repeating: t)) + [0, 4 * height * t * (1 - t) * 0.6, 0]
            dot.scale = .init(repeating: 0.45 + 0.75 * t)
        }
    }

    private func hideAim() {
        marker.isEnabled = false
        for dot in dots { dot.isEnabled = false }
    }

    // MARK: - The jump

    private func updateJump(dt: Float, head: simd_float4x4?) {
        let eye = head?.translation ?? [0, 1.5, 0]
        blackout.position = eye
        guard !isLoading, var current = jump else { return }
        current.elapsed += dt

        if !current.moved, current.elapsed >= fadeOut {
            // Land with the spot under your actual head, even if you've
            // walked away from where you started.
            let player = SIMD3<Float>(eye.x, 0, eye.z)
            station.position = player - current.destination
            current.moved = true
            onArrive?(player)
        }

        let opacity: Float
        if current.elapsed < fadeOut {
            opacity = current.elapsed / fadeOut
        } else {
            opacity = 1 - max(0, current.elapsed - fadeOut - hold) / fadeIn
        }
        blackout.components.set(OpacityComponent(opacity: max(0, min(1, opacity))))
        blackout.isEnabled = opacity > 0
        jump = opacity > 0 ? current : nil
    }
}
