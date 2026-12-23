import Foundation
import RealityKit
import UIKit

/// Runs the interior: animates the station, and turns pinches into shots
/// (right hand) and teleports (left hand).
@MainActor
final class InteriorRig {
    /// Everything that belongs to the station. Teleporting moves this.
    let station = Entity()
    /// Everything that belongs to the player: gloves, gun, aim beam, menu.
    let player = Entity()
    var subscription: EventSubscription?

    private let refs: InteriorRefs
    private let hands = HandTracker()
    private let gloves = GloveRig()
    private let gun = RayGun()
    private let teleporter: Teleporter
    private var menu: Entity?
    private var triggerPinch = PinchDetector()

    private var time: Float = 0
    private var score = 0
    private var bullets: [(node: Entity, velocity: SIMD3<Float>, left: Float)] = []
    private var bursts: [(node: Entity, life: Float)] = []
    private let bulletMesh = MeshResource.generateSphere(radius: 0.016)
    private let burstMesh = MeshResource.generateSphere(radius: 0.02)
    private let bulletMaterial = unlitMat(UIColor(red: 1, green: 0.4, blue: 0.8, alpha: 1))
    private let burstMaterial = unlitMat(UIColor(red: 1, green: 0.6, blue: 0.95, alpha: 1))

    init() {
        let built = InteriorBuilder.build()
        refs = built.refs
        station.addChild(built.root)
        teleporter = Teleporter(station: station)
        for piece in [gloves.root, gun.root, teleporter.root] { player.addChild(piece) }
        enableTapTargets(built.root)
        teleporter.onArrive = { [weak self] position in self?.playerArrived(at: position) }
    }

    // MARK: - Set-up

    func loadAssets() async {
        await gloves.dress()
        if let model = try? await Entity(named: "station", in: .main) {
            let size = model.visualBounds(relativeTo: nil).extents.max()
            let holder = Entity()
            holder.addChild(model)
            if size > 0 { holder.scale = .init(repeating: 0.85 / size) }
            refs.holoHolder.addChild(holder)
        }
        if let earth = refs.earth {
            earth.model?.materials = [await Realism.earthMaterial()]
            earth.orientation = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        }
        await Realism.addPanels(to: station)
    }

    func trackHead() async { await hands.startHeadTracking() }

    func trackHands() async {
        await hands.trackHands { [gloves] in gloves.apply($0) }
    }

    /// Floats the waypoint menu at the player's lower left.
    func attachMenu(_ entity: Entity) {
        menu = entity
        player.addChild(entity)
        placeMenu(beside: .zero)
    }

    private func placeMenu(beside position: SIMD3<Float>) {
        menu?.look(at: position + [0, 1.5, 0], from: position + [-0.45, 1.2, -0.7],
                   relativeTo: nil, forward: .positiveZ)
    }

    private func playerArrived(at position: SIMD3<Float>) {
        gun.playerPosition = position
        placeMenu(beside: position)
    }

    // MARK: - Actions

    func teleport(to waypoint: Waypoint) {
        teleporter.teleport(to: waypoint.position)
    }

    /// System tap, for when there are no tracked hands (simulator, or
    /// permission declined): the floor teleports, anything else is shot at.
    func tap(at point: SIMD3<Float>) {
        guard !hands.isRunning else { return }   // the hands handle pinches themselves
        let local = station.convert(position: point, from: nil)
        if local.y < 0.06 {
            teleporter.teleport(to: InteriorBuilder.nearestStandingPoint(to: local))
        } else {
            fire(toward: point)
        }
    }

    private func fire(toward target: SIMD3<Float>) {
        guard gun.canFire else { return }
        let from = gun.muzzlePosition
        let delta = target - from
        let distance = simd_length(delta)
        guard distance > 0.15 else { return }
        gun.kick()

        let bullet = ModelEntity(mesh: bulletMesh, materials: [bulletMaterial])
        bullet.position = station.convert(position: from, from: nil)
        station.addChild(bullet)
        bullets.append((bullet, delta / distance * 16, min(distance, 14)))
    }

    // MARK: - Per-frame update

    func update(dt: Float) {
        time += dt
        gun.update(dt: dt, hand: hands.right)
        if triggerPinch.update(gap: hands.right?.pinchGap, dt: dt) == .held {
            fire(toward: gun.muzzlePosition + gun.forward * 12)
        }
        teleporter.update(dt: dt, pinchGap: hands.left?.pinchGap,
                          knuckle: hands.left?.position(.indexFingerKnuckle),
                          head: hands.headTransform())
        updateBullets(dt: dt)
        updateBursts(dt: dt)
        animateStation(dt: dt)
    }

    /// Blinking LEDs, spinning wheels and target rings, drifting floaters.
    private func animateStation(dt: Float) {
        for (i, led) in refs.blinkers.enumerated() {
            led.isEnabled = sin(time * 2.2 + Float(i) * 1.7) > -0.25
        }
        for (thing, speed) in refs.spinners {
            thing.orientation *= simd_quatf(angle: speed * dt, axis: [0, 0, 1])
        }
        for (i, target) in refs.targets.enumerated() {
            target.position = refs.targetBases[i] + [0, 0.09 * sin(time * 0.9 + Float(i) * 1.3), 0]
        }
        let drift = simd_quatf(angle: dt * 0.25, axis: simd_normalize([0.3, 1, 0.2]))
        for (floater, base, phase) in refs.floaters {
            floater.position = base + [0.05 * sin(time * 0.5 + phase), 0.07 * sin(time * 0.7 + phase), 0]
            floater.orientation *= drift
        }
        refs.holoHolder.orientation *= simd_quatf(angle: dt * 0.35, axis: [0, 1, 0])
        refs.earth?.orientation *= simd_quatf(angle: dt * 0.004, axis: [0, 1, 0])
    }

    /// Bullets and targets are both in station space, so shots still land
    /// after a teleport.
    private func updateBullets(dt: Float) {
        for i in bullets.indices.reversed() {
            let node = bullets[i].node
            let step = bullets[i].velocity * dt
            node.position += step
            bullets[i].left -= simd_length(step)
            let hit = refs.targets.firstIndex { simd_distance(node.position, $0.position) < 0.34 }
            if let hit { hitTarget(hit) }
            if hit != nil || bullets[i].left <= 0 {
                burst(at: node.position)
                node.removeFromParent()
                bullets.remove(at: i)
            }
        }
    }

    private func updateBursts(dt: Float) {
        for i in bursts.indices.reversed() {
            bursts[i].life -= dt
            bursts[i].node.scale += SIMD3(repeating: dt * 7)
            if bursts[i].life <= 0 {
                bursts[i].node.removeFromParent()
                bursts.remove(at: i)
            }
        }
    }

    private func burst(at point: SIMD3<Float>) {
        let node = ModelEntity(mesh: burstMesh, materials: [burstMaterial])
        node.position = point
        station.addChild(node)
        bursts.append((node, 0.16))
    }

    private func hitTarget(_ index: Int) {
        score += 1
        refs.showScore(score)
        // Pop the ring, and trade its spot for a free one so targets never stack up.
        let target = refs.targets[index]
        target.scale = .init(repeating: 1.6)
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            target.scale = .one
        }
        if let free = refs.freeSpots.indices.randomElement() {
            swap(&refs.targetBases[index], &refs.freeSpots[free])
        }
    }

    private func enableTapTargets(_ entity: Entity) {
        // Skip the far-away scenery (Earth, the stars): it never needs taps.
        if simd_length(entity.position) > 20 { return }
        if let model = entity as? ModelEntity {
            model.components.set(InputTargetComponent())
            model.generateCollisionShapes(recursive: false)
        }
        for child in entity.children { enableTapTargets(child) }
    }
}
