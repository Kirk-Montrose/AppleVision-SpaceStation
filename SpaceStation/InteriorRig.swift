import Foundation
import QuartzCore
import RealityKit
import UIKit

/// Runs the interior: animates the station, holds the tools, and turns
/// pinches into shots or teleports depending on which tool is equipped.
@MainActor
final class InteriorRig {
    /// Everything that belongs to the station. Teleporting moves this.
    let station = Entity()
    /// Everything that belongs to the player: gloves, tools, aim, menu.
    let player = Entity()
    let belt = ToolBelt()
    var subscription: EventSubscription?

    private var refs = InteriorRefs()
    private let hands = HandTracker()
    private let gloves = GloveRig()
    private let gun = RayGun()
    private let jumper = Jumper()
    private let teleporter: Teleporter
    private let market = StockDisplay()
    private let loose = ZeroG()
    private var menu: Entity?
    private let badge = Entity()
    private var handTap = TapDetector()
    private var trigger = PinchDetector()
    /// False from when the menu opens until the next fresh pinch, so picking
    /// a tool never also fires it.
    private var isTriggerArmed = true

    private var time: Float = 0
    private var score = 0
    private var bullets: [(node: Entity, velocity: SIMD3<Float>, left: Float)] = []
    private var bursts: [(node: Entity, life: Float)] = []
    private let bulletMesh = MeshResource.generateBox(size: [0.014, 0.014, 0.22], cornerRadius: 0.007)
    private let burstMesh = MeshResource.generateSphere(radius: 0.02)
    private let bulletMaterial = unlitMat(UIColor(red: 1, green: 0.45, blue: 0.82, alpha: 1))
    private let burstMaterial = unlitMat(UIColor(red: 1, green: 0.7, blue: 0.95, alpha: 1))

    init() {
        teleporter = Teleporter(station: station)
        for piece in [gloves.root, gun.root, jumper.root, teleporter.root, badge] { player.addChild(piece) }
        buildBadge()
        teleporter.onArrive = { [weak self] position in self?.playerArrived(at: position) }
        equip(.hands)
    }

    // MARK: - Set-up

    func load() async {
        await gun.load()
        await jumper.load()
        let built = await InteriorBuilder.build()
        refs = built.refs
        station.addChild(built.root)
        station.addChild(market.root)
        refs.room.addChild(loose.root)
        if let light = await Realism.interiorLight() {
            player.addChild(light)
            let lit = ImageBasedLightReceiverComponent(imageBasedLight: light)
            for piece in [gloves.root, gun.root, jumper.root] { piece.components.set(lit) }
        }
        teleporter.reveal()
        await loose.load()
        await refs.moon?.load()
        await gloves.dress()
        for part in refs.solids {     // lets taps land on walls and floor
            guard let mesh = part.model?.mesh,
                  let shape = try? await ShapeResource.generateStaticMesh(from: mesh) else { continue }
            part.components.set(CollisionComponent(shapes: [shape], isStatic: true))
            part.components.set(InputTargetComponent())
        }
    }

    func trackHead() async { await hands.startHeadTracking() }

    func trackHands() async { await hands.trackHands() }

    private func playerArrived(at position: SIMD3<Float>) {
        gun.playerPosition = position
        jumper.playerPosition = position
        let eye = station.convert(position: position + [0, 1.5, 0], from: nil)
        Task { [refs] in await InteriorBuilder.updateGlow(refs, eye: eye) }
        if !hands.isRunning { parkMenu(beside: position) }
    }

    // MARK: - Tool menu

    func attachMenu(_ entity: Entity) {
        menu = entity
        player.addChild(entity)
        // Without hands to tap there's no way to open it, so leave it out.
        belt.isMenuOpen = true
        parkMenu(beside: .zero)
    }

    func equip(_ tool: Tool) {
        belt.equipped = tool
        gun.root.isEnabled = tool == .rayGun
        jumper.root.isEnabled = tool == .teleporter
        teleporter.cancelAim()
        if hands.isRunning { belt.isMenuOpen = false }
    }

    func teleport(to waypoint: Waypoint) {
        teleporter.teleport(to: waypoint.position)
        if hands.isRunning { belt.isMenuOpen = false }
    }

    private func parkMenu(beside position: SIMD3<Float>) {
        menu?.look(at: position + [0, 1.5, 0], from: position + [-0.42, 1.3, -0.75],
                   relativeTo: nil, forward: .positiveZ)
    }

    /// A glowing button on the back of the left glove: tap it for the menu.
    private func buildBadge() {
        let glow = unlitMat(UIColor(red: 0.45, green: 0.95, blue: 1, alpha: 1))
        badge.addChild(torusEnt(0.0165, 0.0016, glow))
        for x: Float in [-1, 1] {
            for y: Float in [-1, 1] {
                badge.addChild(boxEnt([0.0065, 0.0065, 0.002], glow, at: [x * 0.0052, y * 0.0052, 0]))
            }
        }
        badge.isEnabled = false
    }

    private func updateMenu(dt: Float, head: SIMD3<Float>) {
        let left = hands.left
        badge.isEnabled = left != nil
        if let left {
            let spot = left.centre + left.back * 0.034
            badge.look(at: spot + left.back, from: spot, upVector: simd_normalize(left[.middleFingerKnuckle] - left[.wrist]),
                       relativeTo: nil, forward: .positiveZ)
            badge.scale = .init(repeating: belt.isMenuOpen ? 1.25 : 1 + 0.08 * sin(time * 3))
        }
        // Carrying something with both hands isn't a tap
        if let left, !loose.isHolding, handTap.update(distance: hands.right.map { left.distance(to: $0[.indexFingerTip]) }, dt: dt) {
            belt.isMenuOpen.toggle()
            if belt.isMenuOpen {
                // Opens just above the hand and stays put, so it's easy to touch
                let spot = left.centre + [0, 0.17, 0]
                // Turned to face you but only slightly tilted, even if you're looking straight down at it
                var toward = head - spot
                toward.y = 0
                toward = simd_length(toward) > 0.05 ? simd_normalize(toward) : [0, 0, 1]
                toward.y = min(max((head.y - spot.y) / 2, 0), 0.3)
                menu?.look(at: spot + toward, from: spot, relativeTo: nil, forward: .positiveZ)
            }
        }
        menu?.isEnabled = belt.isMenuOpen
    }

    // MARK: - Actions

    /// System tap, for when there are no tracked hands (simulator, or
    /// permission declined).
    func tap(at point: SIMD3<Float>) {
        guard !hands.isRunning else { return }   // the hands handle pinches themselves
        switch belt.equipped {
        case .hands:
            let eye = hands.headTransform()?.translation ?? gun.playerPosition + [0, 1.5, 0]
            _ = loose.knock(at: station.convert(position: point, from: nil), along: simd_normalize(point - eye), speed: 0.6)
        case .rayGun:
            fire(toward: point)
        case .teleporter:
            teleporter.teleport(to: InteriorBuilder.nearestStandingPoint(to: station.convert(position: point, from: nil)))
        }
    }

    private func fire(toward target: SIMD3<Float>) {
        guard gun.canFire else { return }
        let from = gun.tipPosition
        let delta = target - from
        let distance = simd_length(delta)
        guard distance > 0.15 else { return }
        gun.kick()

        let bullet = ModelEntity(mesh: bulletMesh, materials: [bulletMaterial])
        let start = station.convert(position: from, from: nil)
        bullet.look(at: start + delta, from: start, relativeTo: nil)
        station.addChild(bullet)
        bullets.append((bullet, delta / distance * 16, min(distance, 14)))
    }

    // MARK: - Per-frame update

    func update(dt: Float) {
        time += dt
        let handsRead = CACurrentMediaTime()
        hands.refresh(dt: dt)
        gloves.apply(hands.left, isLeft: true)
        gloves.apply(hands.right, isLeft: false)
        let head = hands.headTransform()
        gun.update(dt: dt, hand: hands.right)
        jumper.update(dt: dt, hand: hands.right)
        updateMenu(dt: dt, head: head?.translation ?? [0, 1.5, 0])
        updateTrigger(dt: dt)
        teleporter.update(dt: dt, head: head)
        // The left hand is always free; the right only when it has no tool
        loose.update(dt: dt, time: handsRead, poses: [hands.left, hands.right],
                     canGrab: [true, belt.equipped == .hands && !belt.isMenuOpen], station: station)
        updateBullets(dt: dt)
        updateBursts(dt: dt)
        animateStation(dt: dt)
        let eye = head?.translation ?? gun.playerPosition + [0, 1.5, 0]
        market.update(dt: dt, viewer: station.convert(position: eye, from: nil))
    }

    /// The right-hand pinch, used by whichever tool is in it.
    private func updateTrigger(dt: Float) {
        let phase = trigger.update(gap: hands.right?.pinchGap, dt: dt)
        if belt.isMenuOpen {
            isTriggerArmed = false
        } else if phase == .open {
            isTriggerArmed = true
        }
        switch (belt.equipped, isTriggerArmed ? phase : .open) {
        case (.rayGun, .held):
            fire(toward: gun.tipPosition + gun.forward * 12)
        case (.teleporter, .held):
            if hands.right != nil { teleporter.aim(from: jumper.tipPosition, along: jumper.forward, dt: dt) }
        case (.teleporter, .released):
            teleporter.releaseAim()
        default:
            teleporter.cancelAim()
        }
        jumper.isAiming = teleporter.isAiming
    }

    /// Blinking LEDs, the airlock wheel, drifting targets and the hologram.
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
        refs.holoHolder.orientation *= simd_quatf(angle: dt * 0.35, axis: [0, 1, 0])
        refs.moon?.update(dt: dt)
        refs.earth?.orientation *= simd_quatf(angle: dt * 0.004, axis: [0, 1, 0])
    }

    /// Bullets and targets are both in station space, so shots still land
    /// after a teleport.
    private func updateBullets(dt: Float) {
        for i in bullets.indices.reversed() where flyBullet(i, dt: dt) {
            burst(at: bullets[i].node.position)
            bullets[i].node.removeFromParent()
            bullets.remove(at: i)
        }
    }

    /// Moves one bullet in short hops, so it can't skip over anything between
    /// frames. True when it has hit something or run out.
    private func flyBullet(_ i: Int, dt: Float) -> Bool {
        let node = bullets[i].node
        let step = bullets[i].velocity * dt
        let direction = simd_normalize(bullets[i].velocity)
        let hops = max(1, Int((simd_length(step) / 0.08).rounded(.up)))
        for _ in 0..<hops {
            node.position += step / Float(hops)
            if let hit = refs.targets.firstIndex(where: { simd_distance(node.position, $0.position) < 0.34 }) {
                hitTarget(hit)
                return true
            }
            if market.hit(at: node.position) || loose.knock(at: node.position, along: direction, speed: 2.5) { return true }
        }
        bullets[i].left -= simd_length(step)
        return bullets[i].left <= 0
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
}
