import Foundation
import Observation
import RealityKit
import UIKit

/// What you can hold. The right-hand pinch works whichever one is equipped.
enum Tool: String, CaseIterable, Identifiable {
    case hands, rayGun, teleporter

    var id: String { rawValue }
    var label: String {
        switch self {
        case .hands: return "Hands"
        case .rayGun: return "Ray gun"
        case .teleporter: return "Teleporter"
        }
    }
    var hint: String {
        switch self {
        case .hands: return "Grab, push, throw"
        case .rayGun: return "Pinch to fire"
        case .teleporter: return "Hold, aim, let go"
        }
    }
    /// Model file, and "tool-" + this is its picture in the asset catalog.
    var model: String { self == .rayGun ? "raygun" : "jumper" }
}

/// Shared by the rig and the SwiftUI menu.
@MainActor
@Observable
final class ToolBelt {
    var equipped = Tool.hands
    var isMenuOpen = false
}

/// A tool that sits in the right hand, or floats nearby when there isn't one.
/// Lives in player space, so teleporting never pulls it away. Forward is -Z.
@MainActor
class HeldTool {
    let root = Entity()
    let body = Entity()
    /// The player's floor position, updated after each teleport.
    var playerPosition = SIMD3<Float>.zero

    fileprivate var recoil: Float = 0
    fileprivate var time: Float = 0
    private let tip = Entity()
    private let model: String
    private var steady: Transform?       // smoothed hand, before recoil
    /// Middle of the tool's grip, in its own space.
    private let gripPoint = SIMD3<Float>(0, -0.08, 0.07)
    private let restOffset = SIMD3<Float>(0.27, 1.2, -0.5)

    var tipPosition: SIMD3<Float> { tip.position(relativeTo: nil) }
    var forward: SIMD3<Float> { body.orientation(relativeTo: nil).act([0, 0, -1]) }

    init(_ tool: Tool, tip offset: SIMD3<Float>) {
        model = tool.model
        tip.position = offset
        body.addChild(tip)
        root.addChild(body)
    }

    func load() async {
        guard let entity = try? await Entity(named: model, in: .main) else {
            print("\(model).usdz is missing from the app bundle")
            return
        }
        body.addChild(entity)
    }

    func update(dt: Float, hand: HandPose?) {
        time += dt
        recoil = max(0, recoil - dt * 6)
        if let hand { hold(in: hand, dt: dt) } else { float() }
    }

    /// Grip in the palm, pointing along the hand.
    private func hold(in hand: HandPose, dt: Float) {
        let palm = hand.palmFrame
        if let last = steady, simd_distance(last.translation, palm.translation) < 0.25 {
            // Takes out the tremble without adding lag you can feel
            let k = 1 - exp(-dt * 55)
            steady = Transform(rotation: simd_slerp(last.rotation, palm.rotation, k),
                               translation: simd_mix(last.translation, palm.translation, SIMD3(repeating: k)))
        } else {
            steady = palm
        }
        guard let steady else { return }
        body.orientation = steady.rotation * simd_quatf(angle: recoil * 0.12, axis: [1, 0, 0])
        body.position = steady.translation - steady.rotation.act(gripPoint)
    }

    private func float() {
        steady = nil
        let sway = SIMD3<Float>(0.006 * sin(time * 0.8), 0.008 * sin(time * 1.1), 0)
        body.position = playerPosition + restOffset + sway + [0, recoil * 0.012, recoil * 0.045]
        body.orientation = simd_quatf(angle: 0.1, axis: [0, 1, 0]) * simd_quatf(angle: recoil * 0.12, axis: [1, 0, 0])
    }
}

/// Fires tracers; the rig moves them.
@MainActor
final class RayGun: HeldTool {
    private let flash = Entity()
    private var cooldown: Float = 0
    private var flashLife: Float = 0

    var canFire: Bool { cooldown <= 0 }

    init() {
        super.init(.rayGun, tip: [0, 0.018, -0.31])
        let glow = unlitMat(UIColor(red: 1, green: 0.6, blue: 0.9, alpha: 1))
        flash.addChild(ModelEntity(mesh: .generateSphere(radius: 0.022), materials: [glow]))
        for i in 0..<3 {      // star-shaped burst
            let spike = ModelEntity(mesh: .generateBox(size: [0.17, 0.007, 0.007], cornerRadius: 0.0035), materials: [glow])
            spike.orientation = simd_quatf(angle: Float(i) * .pi / 3, axis: [0, 0, 1])
            flash.addChild(spike)
        }
        let light = Entity()
        light.components.set(PointLightComponent(
            color: UIColor(red: 1, green: 0.5, blue: 0.9, alpha: 1), intensity: 1500, attenuationRadius: 3))
        flash.addChild(light)
        flash.position = [0, 0.018, -0.32]
        flash.isEnabled = false
        body.addChild(flash)
    }

    func kick() {
        cooldown = 0.22
        recoil = 1
        flashLife = 0.06
        flash.isEnabled = true
        flash.orientation = simd_quatf(angle: .random(in: 0...1), axis: [0, 0, 1])
    }

    override func update(dt: Float, hand: HandPose?) {
        super.update(dt: dt, hand: hand)
        cooldown = max(0, cooldown - dt)
        flashLife = max(0, flashLife - dt)
        if flashLife == 0 { flash.isEnabled = false }
    }
}

/// The teleporter's hand unit. Its crystal spins up while you aim.
@MainActor
final class Jumper: HeldTool {
    var isAiming = false
    private var crystal: Entity?
    private var spin: Float = 1

    init() { super.init(.teleporter, tip: [0, 0.018, -0.16]) }

    override func load() async {
        await super.load()
        crystal = body.findEntity(named: "Crystal")
    }

    override func update(dt: Float, hand: HandPose?) {
        super.update(dt: dt, hand: hand)
        spin += ((isAiming ? 14 : 1) - spin) * min(1, dt * 5)
        crystal?.orientation *= simd_quatf(angle: spin * dt, axis: [0, 0, 1])
        crystal?.scale = .init(repeating: isAiming ? 1.25 + 0.12 * sin(time * 18) : 1)
    }
}
