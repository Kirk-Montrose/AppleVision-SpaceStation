import ARKit
import QuartzCore
import RealityKit
import simd

/// One place that talks to ARKit: both hands, plus where your head is.
/// Used by the orbit scene (gloves) and the interior (gloves, tools, menu).
@MainActor
final class HandTracker {
    private(set) var left: HandPose?
    private(set) var right: HandPose?
    /// False in the simulator, or if hand tracking was declined.
    private(set) var isRunning = false

    // Held for the tracker's lifetime: ARKit stops when its session goes away.
    private let handSession = ARKitSession()
    private let headSession = ARKitSession()
    private let headProvider = WorldTrackingProvider()
    private var handProvider: HandTrackingProvider?
    private var leftLost: Float = 0
    private var rightLost: Float = 0
    /// About two frames: raise it if the gloves trail your hands, lower it if they overshoot.
    private let lookAhead: TimeInterval = 0.022

    /// Runs until the surrounding task is cancelled (the space closes).
    func trackHands() async {
        guard HandTrackingProvider.isSupported else { return }
        let access = await handSession.requestAuthorization(for: [.handTracking])
        guard access[.handTracking] == .allowed else { return }
        let provider = HandTrackingProvider()
        do { try await handSession.run([provider]) } catch {
            print("Hand tracking failed to start: \(error)")
            return
        }
        handProvider = provider
        isRunning = true
        defer {
            isRunning = false
            handProvider = nil
            left = nil
            right = nil
            handSession.stop()
        }
        // `refresh` does the reading; this just lives as long as tracking does
        for await _ in provider.anchorUpdates {}
    }

    /// Call once per frame. Asks where the hands will be when this frame is
    /// shown, instead of drawing them where they were a moment ago.
    func refresh(dt: Float) {
        guard let handProvider else { return }
        let hands = handProvider.handAnchors(at: CACurrentMediaTime() + lookAhead)
        left = settle(hands.leftHand, last: left, lost: &leftLost, dt: dt)
        right = settle(hands.rightHand, last: right, lost: &rightLost, dt: dt)
    }

    /// Rides out a moment of lost tracking instead of blinking the hand away.
    private func settle(_ anchor: HandAnchor?, last: HandPose?, lost: inout Float, dt: Float) -> HandPose? {
        if let pose = anchor.flatMap(HandPose.init) {
            lost = 0
            return pose
        }
        lost += dt
        return lost < 0.12 ? last : nil
    }

    /// Head tracking needs no permission.
    func startHeadTracking() async {
        guard WorldTrackingProvider.isSupported else { return }
        do { try await headSession.run([headProvider]) } catch {
            print("Head tracking failed to start: \(error)")
        }
    }

    /// Where the head is right now, or nil while tracking warms up.
    func headTransform() -> simd_float4x4? {
        guard headProvider.state == .running,
              let device = headProvider.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()),
              device.isTracked else { return nil }
        return device.originFromAnchorTransform
    }
}

extension simd_float4x4 {
    var translation: SIMD3<Float> { [columns.3.x, columns.3.y, columns.3.z] }
}

/// Everything the app needs to know about one tracked hand, in scene space.
struct HandPose {
    let isLeft: Bool
    let joints: [HandSkeleton.JointName: SIMD3<Float>]

    init(isLeft: Bool, joints: [HandSkeleton.JointName: SIMD3<Float>]) {
        self.isLeft = isLeft
        self.joints = joints
    }

    /// Nil when the hand is out of view.
    init?(_ anchor: HandAnchor) {
        guard anchor.isTracked, let skeleton = anchor.handSkeleton else { return nil }
        var joints: [HandSkeleton.JointName: SIMD3<Float>] = [:]
        for name in HandSkeleton.JointName.allCases {
            joints[name] = (anchor.originFromAnchorTransform * skeleton.joint(name).anchorFromJointTransform).translation
        }
        self.init(isLeft: anchor.chirality == .left, joints: joints)
    }

    subscript(_ name: HandSkeleton.JointName) -> SIMD3<Float> { joints[name] ?? .zero }

    /// Thumb tip to index tip.
    var pinchGap: Float { simd_distance(self[.thumbTip], self[.indexFingerTip]) }

    /// Direction out of the back of the hand.
    var back: SIMD3<Float> {
        let n = simd_cross(self[.indexFingerKnuckle] - self[.wrist], self[.littleFingerKnuckle] - self[.wrist])
        guard simd_length(n) > 0 else { return [0, 1, 0] }
        return simd_normalize(isLeft ? n : -n)
    }

    /// Middle of the back of the hand.
    var centre: SIMD3<Float> { (self[.wrist] + self[.middleFingerKnuckle]) / 2 }

    var pinchPoint: SIMD3<Float> { (self[.thumbTip] + self[.indexFingerTip]) / 2 }

    /// The hollow of the palm, where a held thing sits. -Z runs along the hand
    /// and +Y from little finger to index, like the grip of a pistol. Worked
    /// out from the knuckles, so it follows how the fist is really turned.
    var palmFrame: Transform {
        let knuckles = (self[.indexFingerKnuckle] + self[.middleFingerKnuckle]) / 2
        let z = simd_normalize(self[.wrist] - knuckles)
        var y = self[.indexFingerKnuckle] - self[.littleFingerKnuckle]
        y = simd_normalize(y - z * simd_dot(y, z))
        let turn = simd_quatf(simd_float3x3(columns: (simd_cross(y, z), y, z)))
        let hollow = simd_mix(self[.wrist], self[.middleFingerKnuckle], SIMD3(repeating: 0.8)) - back * 0.032
        return Transform(rotation: turn, translation: hollow)
    }

    /// Where the hand can touch things: fingertips, finger joints, palm.
    var touchPoints: [SIMD3<Float>] { Self.touchJoints.map { self[$0] } + [palmFrame.translation] }
    private static let touchJoints: [HandSkeleton.JointName] = [
        .thumbTip, .indexFingerTip, .middleFingerTip, .ringFingerTip, .littleFingerTip,
        .indexFingerIntermediateTip, .middleFingerIntermediateTip, .ringFingerIntermediateTip, .littleFingerIntermediateTip,
        .indexFingerKnuckle, .middleFingerKnuckle, .littleFingerKnuckle, .thumbIntermediateTip, .wrist,
    ]

    /// Pinching, or fingers wrapped into the palm. Letting go takes a clearly
    /// more open hand than closing, so a hold doesn't slip.
    func isGripping(already: Bool) -> Bool {
        if pinchGap < (already ? 0.045 : 0.022) { return true }
        let palm = palmFrame.translation
        let curl = (simd_distance(self[.middleFingerTip], palm) + simd_distance(self[.ringFingerTip], palm)) / 2
        return curl < (already ? 0.075 : 0.052)
    }

    /// Part-way into a pinch or fist.
    var isClosing: Bool {
        let palm = palmFrame.translation
        let curl = (simd_distance(self[.middleFingerTip], palm) + simd_distance(self[.ringFingerTip], palm)) / 2
        return pinchGap < 0.06 || curl < 0.085
    }

    /// How far a point is from the hand between wrist and knuckles.
    func distance(to point: SIMD3<Float>) -> Float {
        let a = self[.wrist], b = self[.middleFingerKnuckle]
        let t = simd_dot(point - a, b - a) / max(simd_length_squared(b - a), 1e-6)
        return simd_distance(point, a + (b - a) * min(max(t, 0), 1))
    }
}

/// Fires once each time a fingertip touches the other hand.
struct TapDetector {
    private var touching = false
    private var rest: Float = 0
    private let touchDistance: Float = 0.035
    private let leaveDistance: Float = 0.07

    mutating func update(distance: Float?, dt: Float) -> Bool {
        rest = max(0, rest - dt)
        guard let distance else { return false }
        if touching {
            if distance > leaveDistance { touching = false }
            return false
        }
        guard distance < touchDistance else { return false }
        touching = true
        guard rest == 0 else { return false }
        rest = 0.5
        return true
    }
}

/// Thumb-to-index pinch. Closing and opening use different distances so a
/// pinch never flickers, and a brief loss of tracking doesn't end it.
struct PinchDetector {
    enum Phase { case open, held, released }

    private var isPinching = false
    private var lostFor: Float = 0
    private let closeDistance: Float = 0.02
    private let openDistance: Float = 0.035
    private let lossGrace: Float = 0.25

    mutating func update(gap: Float?, dt: Float) -> Phase {
        guard let gap else {
            lostFor += dt
            if lostFor > lossGrace { isPinching = false }   // cancelled, not released
            return isPinching ? .held : .open
        }
        lostFor = 0
        if isPinching {
            if gap < openDistance { return .held }
            isPinching = false
            return .released
        }
        isPinching = gap < closeDistance
        return isPinching ? .held : .open
    }
}
