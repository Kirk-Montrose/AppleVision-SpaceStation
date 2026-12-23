import Foundation
import QuartzCore
import RealityKit

/// Loose objects drifting in zero gravity that your hands can bat, catch,
/// carry and throw. Everything here is in station space, so it keeps working
/// after a teleport.
@MainActor
final class ZeroG {
    let root = Entity()

    private struct Thing {
        let node: Entity
        let radius: Float
        var velocity: SIMD3<Float>
        var spin: SIMD3<Float>          // axis x radians per second
        var holder: Int?                // which hand has it
        var grip = Transform()          // its place in that hand
    }
    private struct HandState {
        var points: [SIMD3<Float>] = []
        var lastPoints: [SIMD3<Float>] = []
        var velocity = SIMD3<Float>.zero
        var spin = SIMD3<Float>.zero
        /// The last moments of movement, for throwing.
        var recent: [(age: Float, place: SIMD3<Float>, spin: SIMD3<Float>)] = []
        var frame: Transform?
        var isGripping = false
        var isReaching = false          // closing slowly round something
        var holding: Int?
    }
    private var things: [Thing] = []
    private var hands = [HandState(), HandState()]
    private var lastTime = CACurrentMediaTime()
    private let skin: Float = 0.012     // glove thickness around each joint

    var isHolding: Bool { hands.contains { $0.holding != nil } }

    func load() async {
        let list: [(String, SIMD3<Float>)] = [
            ("prop-mug", [-0.35, 1.5, -1.15]), ("prop-shuttle", [0.75, 1.25, -1.05]),
            ("prop-ball", [0.2, 1.65, -1.3]), ("prop-wrench", [-1.0, 1.3, -1.7]),
            ("prop-ball", [0.3, 1.4, -7.4]),
        ]
        for (name, spot) in list {
            guard let model = try? await Entity(named: name, in: .main) else {
                print("\(name).usdz is missing from the app bundle")
                continue
            }
            let bounds = model.visualBounds(relativeTo: nil)
            let node = Entity()
            model.position -= bounds.center
            node.addChild(model)
            root.addChild(node)
            add(node, radius: bounds.extents.sum() / 6, at: spot)
        }
    }

    func add(_ node: Entity, radius: Float, at spot: SIMD3<Float>) {
        node.position = spot
        // A small shape, so taps can poke it when there are no tracked hands
        node.components.set(CollisionComponent(shapes: [.generateSphere(radius: radius)]))
        node.components.set(InputTargetComponent())
        things.append(Thing(node: node, radius: radius, velocity: .random(in: -0.02...0.02),
                            spin: .random(in: -0.3...0.3)))
    }

    // MARK: - Pokes from outside

    /// A shot or a tap: sends whatever is there flying. True if it hit.
    func knock(at point: SIMD3<Float>, along direction: SIMD3<Float>, speed: Float) -> Bool {
        guard let i = things.firstIndex(where: {
            $0.holder == nil && simd_distance($0.node.position, point) < $0.radius + 0.06
        }) else { return false }
        things[i].velocity += direction * speed
        things[i].spin += simd_cross(things[i].node.position - point, direction) * 60
        return true
    }

    // MARK: - Every frame

    /// `poses` are left and right in scene space. A hand that is busy with a
    /// tool still bats things but doesn't grab.
    /// `time` is the clock when the hands were read.
    func update(dt: Float, time: TimeInterval, poses: [HandPose?], canGrab: [Bool], station: Entity) {
        // Hands move in real time, which the frame timer loses track of when
        // frames stall, so their speed is measured against the clock
        let handTime = max(Float(time - lastTime), 0.001)
        lastTime = time
        for h in 0..<2 {
            updateHand(h, pose: poses[h], canGrab: canGrab[h], station: station, dt: handTime)
        }
        // Walk the hands from their last place to this one in short steps, so
        // a quick slap can't pass straight through something
        var reach: Float = 0
        for hand in hands {
            for (a, b) in zip(hand.lastPoints, hand.points) { reach = max(reach, simd_distance(a, b)) }
        }
        let steps = min(max(3, Int((reach / 0.03).rounded(.up))), 16)
        let step = min(max(dt, 0.001), 0.1) / Float(steps)
        for s in 1...steps { drift(dt: step, handsAt: Float(s) / Float(steps)) }
    }

    private func updateHand(_ h: Int, pose: HandPose?, canGrab: Bool, station: Entity, dt: Float) {
        guard let pose else {
            // Out of view: keep hold of nothing, and forget old speeds
            if hands[h].holding != nil { letGo(h, throwing: false) }
            hands[h] = HandState()
            return
        }
        var frame = pose.palmFrame
        frame.translation = station.convert(position: frame.translation, from: nil)
        frame.rotation = station.convert(transform: Transform(rotation: frame.rotation), from: nil).rotation

        if let last = hands[h].frame {
            let blend = 1 - exp(-dt * 30)      // evens out tracking noise in throws
            let speed = (frame.translation - last.translation) / dt
            hands[h].velocity += (speed - hands[h].velocity) * blend
            var turn = frame.rotation * last.rotation.inverse
            if turn.real < 0 { turn = simd_quatf(vector: -turn.vector) }
            let angle = turn.angle
            let rate: SIMD3<Float> = angle > 0.0005 ? turn.axis * (angle / dt) : .zero
            hands[h].spin += (rate - hands[h].spin) * blend
            for n in hands[h].recent.indices { hands[h].recent[n].age += dt }
            // A few are always kept, so a stalled frame can't lose a throw
            while hands[h].recent.count > 3, hands[h].recent[0].age > 0.2 { hands[h].recent.removeFirst() }
            hands[h].recent.append((0, frame.translation, hands[h].spin))
        }
        hands[h].frame = frame
        hands[h].lastPoints = hands[h].points
        hands[h].points = pose.touchPoints.map { station.convert(position: $0, from: nil) }

        let wasGripping = hands[h].isGripping
        hands[h].isGripping = pose.isGripping(already: wasGripping)
        hands[h].isReaching = canGrab && pose.isClosing && simd_length(hands[h].velocity) < 0.6
        if let i = hands[h].holding {
            if hands[h].isGripping && canGrab {
                let place = Transform(matrix: frame.matrix * things[i].grip.matrix)
                things[i].node.position = place.translation
                things[i].node.orientation = place.rotation
            } else {
                letGo(h, throwing: true)
            }
        } else if canGrab, hands[h].isGripping, !wasGripping {
            grab(h, pinch: station.convert(position: pose.pinchPoint, from: nil), frame: frame)
        }
    }

    private func grab(_ h: Int, pinch: SIMD3<Float>, frame: Transform) {
        func reach(_ t: Thing) -> Float {
            min(simd_distance(t.node.position, pinch), simd_distance(t.node.position, frame.translation)) - t.radius
        }
        guard let i = things.indices.min(by: { reach(things[$0]) < reach(things[$1]) }),
              reach(things[i]) < 0.06 else { return }
        if let other = things[i].holder { hands[other].holding = nil }     // pass from hand to hand
        things[i].holder = h
        things[i].grip = Transform(matrix: frame.matrix.inverse * things[i].node.transform.matrix)
        hands[h].holding = i
    }

    private func letGo(_ h: Int, throwing: Bool) {
        guard let i = hands[h].holding else { return }
        hands[h].holding = nil
        things[i].holder = nil
        let swing = throwing ? self.swing(of: hands[h]) : (.zero, .zero)
        things[i].velocity = limit(swing.velocity, 6)
        things[i].spin = limit(swing.spin, 12)
    }

    /// How a hand was moving as it let go. Hands slow down while they open, so
    /// this looks for the fastest stretch just before, measured over several
    /// frames so a single jittery one can't launch something.
    private func swing(of hand: HandState) -> (velocity: SIMD3<Float>, spin: SIMD3<Float>) {
        var best = (velocity: SIMD3<Float>.zero, spin: SIMD3<Float>.zero)
        for (n, late) in hand.recent.enumerated() {
            guard let early = hand.recent[..<n].last(where: { $0.age - late.age >= 0.05 }) else { continue }
            let velocity = (late.place - early.place) / (early.age - late.age)
            if simd_length(velocity) > simd_length(best.velocity) { best = (velocity, late.spin) }
        }
        return best
    }

    private func limit(_ v: SIMD3<Float>, _ most: Float) -> SIMD3<Float> {
        let length = simd_length(v)
        return length > most ? v * (most / length) : v
    }

    /// `handsAt` runs 0 to 1 from the hands' last place to their current one.
    private func drift(dt: Float, handsAt: Float) {
        for i in things.indices where things[i].holder == nil {
            var t = things[i]
            var p = t.node.position + t.velocity * dt
            let turn = simd_length(t.spin)
            if turn > 0.001 {
                t.node.orientation = simd_normalize(simd_quatf(angle: turn * dt, axis: t.spin / turn) * t.node.orientation)
            }
            // Cabin air slows things down, but never quite stops them
            if simd_length(t.velocity) > 0.03 { t.velocity *= exp(-dt * 0.35) }
            if turn > 0.25 { t.spin *= exp(-dt * 0.3) }

            // A hand about to take hold mustn't nudge the thing away first
            for hand in hands where !hand.isReaching {
                for (n, now) in hand.points.enumerated() {
                    let point = hand.lastPoints.isEmpty ? now
                        : simd_mix(hand.lastPoints[n], now, SIMD3(repeating: handsAt))
                    let away = p - point
                    let gap = simd_length(away)
                    let touch = t.radius + skin
                    guard gap < touch, gap > 0.0001 else { continue }
                    let n = away / gap
                    p = point + n * touch
                    let closing = simd_dot(hand.velocity - t.velocity, n)
                    if closing > 0 {
                        t.velocity += n * closing * 1.25
                        t.spin += simd_cross(-n, hand.velocity) * 1.5
                    }
                }
            }
            for j in things.indices where j != i {
                let away = p - things[j].node.position
                let gap = simd_length(away), touch = t.radius + things[j].radius
                guard gap < touch, gap > 0.0001 else { continue }
                let n = away / gap
                p = things[j].node.position + n * touch
                let closing = simd_dot(things[j].velocity - t.velocity, n)
                if closing > 0 {
                    t.velocity += n * closing * 0.9
                    if things[j].holder == nil { things[j].velocity -= n * closing * 0.9 }
                }
            }
            (p, t.velocity) = InteriorBuilder.keepInside(p, velocity: t.velocity, radius: t.radius)
            t.velocity = limit(t.velocity, 7)
            t.spin = limit(t.spin, 14)
            t.node.position = p
            things[i] = t
        }
    }

    // For tests
    var count: Int { things.count }
    func state(_ i: Int) -> (position: SIMD3<Float>, velocity: SIMD3<Float>, isHeld: Bool) {
        (things[i].node.position, things[i].velocity, things[i].holder != nil)
    }
}
