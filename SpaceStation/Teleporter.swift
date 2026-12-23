import Foundation
import RealityKit
import UIKit

/// Pinch to teleport: hold a left-hand pinch to aim a beam at the floor, let
/// go to jump there. visionOS can't move the player, so the station moves
/// around them instead, behind a quick blink that keeps it comfortable.
@MainActor
final class Teleporter {
    /// Beam, landing marker and blink. Lives in player space, not the station.
    let root = Entity()
    /// Called at the moment the station moves, with the player's floor position.
    var onArrive: ((SIMD3<Float>) -> Void)?

    private let station: Entity
    private let marker = Entity()
    private let beam: ModelEntity
    private let blackout: ModelEntity
    private var pinch = PinchDetector()
    private var aim: SIMD3<Float>?          // station space
    private var aimLock: Float = 0
    private var jump: (destination: SIMD3<Float>, elapsed: Float, moved: Bool)?

    private let fadeOut: Float = 0.12
    private let hold: Float = 0.05
    private let fadeIn: Float = 0.2
    private let maxReach: Float = 9

    init(station: Entity) {
        self.station = station
        let glow = unlitMat(UIColor(red: 0.35, green: 0.95, blue: 1, alpha: 1))

        let ring = torusEnt(0.28, 0.018, glow)
        ring.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        marker.addChild(ring)
        let disc = cylEnt(0.006, 0.2, glow, at: .zero)
        disc.components.set(OpacityComponent(opacity: 0.35))
        marker.addChild(disc)

        beam = cylEnt(1, 0.004, glow, at: .zero)
        beam.components.set(OpacityComponent(opacity: 0.6))

        var black = unlitMat(.black)
        black.faceCulling = .none           // seen from inside
        blackout = ModelEntity(mesh: .generateSphere(radius: 0.25), materials: [black])
        blackout.isEnabled = false

        for piece in [marker, beam, blackout] { root.addChild(piece) }
        hideAim()
    }

    /// Jump to a floor point given in station space.
    func teleport(to point: SIMD3<Float>) {
        // If a jump is already under way this one replaces it.
        let elapsed = jump.map { min($0.elapsed, fadeOut) } ?? 0
        jump = (point, elapsed, false)
        // The pinch that pressed a button mustn't also count as a teleport.
        aimLock = 0.5
        aim = nil
        hideAim()
    }

    /// `pinchGap` and `knuckle` come from the aiming hand; nil when it's out of view.
    func update(dt: Float, pinchGap: Float?, knuckle: SIMD3<Float>?, head: simd_float4x4?) {
        aimLock = max(0, aimLock - dt)
        let phase = pinch.update(gap: pinchGap, dt: dt)
        switch phase {
        case .held where aimLock <= 0:
            if let knuckle, let head { updateAim(knuckle: knuckle, head: head, dt: dt) }
        case .released where aimLock <= 0:
            if let aim { teleport(to: aim) }
        default:
            aim = nil
            hideAim()
        }
        updateJump(dt: dt, head: head)
    }

    // MARK: - Aiming

    private func updateAim(knuckle: SIMD3<Float>, head: simd_float4x4, dt: Float) {
        // The knuckle barely moves when the pinch opens, so letting go
        // doesn't throw the aim off the way the fingertips would.
        var right = SIMD3<Float>(head.columns.0.x, 0, head.columns.0.z)
        right = simd_length(right) > 0.01 ? simd_normalize(right) : [1, 0, 0]
        let shoulder = head.translation - right * 0.17 - SIMD3<Float>(0, 0.2, 0)

        // Point from the shoulder through the hand to the floor.
        let ray = knuckle - shoulder
        guard simd_length(ray) > 0.05 else { return }
        let direction = simd_normalize(ray)
        let slope = max(-direction.y, 0.001)
        let distance = min(max(knuckle.y, 0) / slope, maxReach)
        let scenePoint = knuckle + direction * distance

        let wanted = InteriorBuilder.nearestStandingPoint(to: station.convert(position: scenePoint, from: nil))
        let smoothed = aim.map { simd_mix($0, wanted, SIMD3(repeating: 1 - exp(-dt * 16))) } ?? wanted
        // Smoothing can cut a corner, so make sure it's still a clear spot.
        let point = InteriorBuilder.nearestStandingPoint(to: smoothed)
        aim = point
        showAim(from: knuckle, to: station.convert(position: point, to: nil))
    }

    private func showAim(from hand: SIMD3<Float>, to floor: SIMD3<Float>) {
        marker.isEnabled = true
        marker.position = floor + SIMD3<Float>(0, 0.03, 0)
        let line = marker.position - hand
        let length = simd_length(line)
        beam.isEnabled = length > 0.01
        guard length > 0.01 else { return }
        beam.position = hand + line / 2
        beam.orientation = simd_quatf(from: [0, 1, 0], to: line / length)
        beam.scale = [1, length, 1]
    }

    private func hideAim() {
        marker.isEnabled = false
        beam.isEnabled = false
    }

    // MARK: - The jump

    private func updateJump(dt: Float, head: simd_float4x4?) {
        guard var current = jump else { return }
        current.elapsed += dt
        let eye = head?.translation ?? [0, 1.5, 0]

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
        blackout.position = eye
        blackout.components.set(OpacityComponent(opacity: max(0, min(1, opacity))))
        blackout.isEnabled = opacity > 0
        jump = opacity > 0 ? current : nil
    }
}
