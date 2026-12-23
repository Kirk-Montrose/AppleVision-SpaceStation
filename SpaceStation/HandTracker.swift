import ARKit
import QuartzCore
import simd

/// One place that talks to ARKit: both hands, plus where your head is.
/// Used by the orbit scene (gloves) and the interior (gloves, gun, teleport).
@MainActor
final class HandTracker {
    private(set) var left: HandAnchor?
    private(set) var right: HandAnchor?
    /// False in the simulator, or if hand tracking was declined.
    private(set) var isRunning = false

    // Held for the tracker's lifetime: ARKit stops when its session goes away.
    private let handSession = ARKitSession()
    private let headSession = ARKitSession()
    private let headProvider = WorldTrackingProvider()

    /// Runs until the surrounding task is cancelled (the space closes).
    func trackHands(onUpdate: (HandAnchor) -> Void) async {
        guard HandTrackingProvider.isSupported else { return }
        let access = await handSession.requestAuthorization(for: [.handTracking])
        guard access[.handTracking] == .allowed else { return }
        let provider = HandTrackingProvider()
        do { try await handSession.run([provider]) } catch {
            print("Hand tracking failed to start: \(error)")
            return
        }
        isRunning = true
        defer {
            isRunning = false
            left = nil
            right = nil
            handSession.stop()
        }
        for await update in provider.anchorUpdates {
            let anchor = update.anchor
            if anchor.chirality == .left { left = anchor } else { right = anchor }
            onUpdate(anchor)
        }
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

extension HandAnchor {
    /// Joint position in scene space, or nil when the hand is out of view.
    func position(_ name: HandSkeleton.JointName) -> SIMD3<Float>? {
        guard isTracked, let handSkeleton else { return nil }
        return (originFromAnchorTransform * handSkeleton.joint(name).anchorFromJointTransform).translation
    }

    /// Thumb tip to index tip, or nil when the hand is out of view.
    var pinchGap: Float? {
        guard let thumb = position(.thumbTip), let index = position(.indexFingerTip) else { return nil }
        return simd_distance(thumb, index)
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
