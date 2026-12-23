import Foundation
import ARKit
import RealityKit
import UIKit

/// The ray gun: its model, how it sits in the hand, recoil and muzzle flash.
/// Lives in player space, so teleporting never pulls it out of your hand.
@MainActor
final class RayGun {
    let root = Entity()

    private let body = Entity()
    private let muzzle = Entity()
    private let flash = Entity()
    private let flashLight = Entity()
    private var flashLife: Float = 0
    private var recoil: Float = 0
    private var cooldown: Float = 0
    private var time: Float = 0

    /// Where the gun floats when there's no hand to hold it.
    private let restOffset = SIMD3<Float>(0.27, 1.18, -0.48)
    /// The player's floor position, updated after each teleport.
    var playerPosition = SIMD3<Float>.zero

    var canFire: Bool { cooldown <= 0 }
    var muzzlePosition: SIMD3<Float> { muzzle.position(relativeTo: nil) }
    var forward: SIMD3<Float> { body.orientation(relativeTo: nil).act([0, 0, -1]) }

    init() {
        buildBody()
        buildFlash()
        root.addChild(body)
        root.addChild(flash)
    }

    /// Starts the cooldown, flash and recoil for one shot.
    func kick() {
        cooldown = 0.22
        recoil = 1
        flashLife = 0.055
        flash.position = muzzlePosition
        flash.isEnabled = true
    }

    func update(dt: Float, hand: HandAnchor?) {
        time += dt
        cooldown = max(0, cooldown - dt)
        recoil = max(0, recoil - dt * 6)
        flashLife = max(0, flashLife - dt)
        if flashLife == 0 { flash.isEnabled = false }
        if !hold(in: hand) { float() }
    }

    /// Puts the grip in the palm, barrel along the hand.
    private func hold(in hand: HandAnchor?) -> Bool {
        guard let hand, let skeleton = hand.handSkeleton,
              let wrist = hand.position(.wrist),
              let indexKnuckle = hand.position(.indexFingerKnuckle),
              let middleKnuckle = hand.position(.middleFingerKnuckle) else { return false }

        let wristAxes = hand.originFromAnchorTransform * skeleton.joint(.wrist).anchorFromJointTransform
        let up = SIMD3<Float>(wristAxes.columns.1.x, wristAxes.columns.1.y, wristAxes.columns.1.z)
        let back = simd_normalize(wrist - indexKnuckle)
        let side = simd_normalize(simd_cross(up, back))
        let aim = simd_quatf(simd_float3x3(columns: (side, simd_cross(back, side), back)))

        body.orientation = aim * simd_quatf(angle: recoil * 0.12, axis: [1, 0, 0])
        body.position = (wrist + middleKnuckle) / 2 + body.orientation.act([0, -0.035, 0.03])
        return true
    }

    /// Simulator, or hand out of view: hover at the lower right.
    private func float() {
        let sway = SIMD3<Float>(0.006 * sin(time * 0.8), 0.008 * sin(time * 1.1), 0)
        let kickback = SIMD3<Float>(0, recoil * 0.012, recoil * 0.045)
        body.position = playerPosition + restOffset + sway + kickback
        body.orientation = simd_quatf(angle: 0.1 + recoil * 0.13, axis: [0, 1, 0])
            * simd_quatf(angle: recoil * 0.1, axis: [1, 0, 0])
    }

    // MARK: - Model (forward is local -Z)

    private func buildBody() {
        let white = pbrMat(UIColor(white: 0.88, alpha: 1), rough: 0.32, metal: 0.55)
        let darkMetal = pbrMat(UIColor(white: 0.18, alpha: 1), rough: 0.35, metal: 0.85)
        let orange = pbrMat(UIColor(red: 0.92, green: 0.42, blue: 0.1, alpha: 1), rough: 0.4, metal: 0.3)
        let copper = pbrMat(UIColor(red: 0.72, green: 0.45, blue: 0.25, alpha: 1), rough: 0.28, metal: 0.9)
        let coreGlow = unlitMat(UIColor(red: 0.35, green: 0.95, blue: 1, alpha: 1))
        let tipGlow = unlitMat(UIColor(red: 1, green: 0.35, blue: 0.75, alpha: 1))

        body.addChild(boxEnt([0.055, 0.075, 0.24], white, at: .zero))                          // receiver
        body.addChild(boxEnt([0.06, 0.03, 0.13], orange, at: [0, 0.05, 0.02]))                 // top shroud
        body.addChild(boxEnt([0.045, 0.13, 0.06], darkMetal, at: [0, -0.095, 0.075], rotX: 0.25)) // grip
        body.addChild(cylEnt(0.055, 0.026, coreGlow, at: [0, 0.005, -0.02], rotZ: .pi / 2))    // glowing core
        body.addChild(boxEnt([0.02, 0.035, 0.012], darkMetal, at: [0, 0.075, -0.07]))          // sight
        body.addChild(cylEnt(0.17, 0.016, darkMetal, at: [0, 0.018, -0.19], rotX: .pi / 2))    // barrel
        for i in 0..<3 {                                                                       // copper coils
            body.addChild(cylEnt(0.018, 0.023, copper, at: [0, 0.018, -0.13 - Float(i) * 0.05], rotX: .pi / 2))
        }
        for side: Float in [-1, 1] {                                                           // side fins
            body.addChild(boxEnt([0.012, 0.05, 0.09], orange, at: [side * 0.035, -0.01, -0.05]))
        }
        let emitter = ModelEntity(mesh: .generateSphere(radius: 0.02), materials: [tipGlow])
        emitter.position = [0, 0.018, -0.285]
        body.addChild(emitter)
        muzzle.position = [0, 0.018, -0.31]
        body.addChild(muzzle)
    }

    private func buildFlash() {
        let glow = unlitMat(UIColor(red: 1, green: 0.55, blue: 0.9, alpha: 1))
        flash.addChild(ModelEntity(mesh: .generateSphere(radius: 0.035), materials: [glow]))
        flashLight.components.set(PointLightComponent(
            color: UIColor(red: 1, green: 0.5, blue: 0.9, alpha: 1), intensity: 1500, attenuationRadius: 3))
        flash.addChild(flashLight)
        flash.isEnabled = false
    }
}
