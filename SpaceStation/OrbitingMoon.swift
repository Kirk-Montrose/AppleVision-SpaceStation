import Foundation
import RealityKit

/// The Moon circling Earth, always keeping the same face towards it.
@MainActor
final class OrbitingMoon {
    /// Add next to Earth: positions are in the parent's space.
    let root = Entity()

    private let centre: SIMD3<Float>
    private let distance: Float
    private let peak: SIMD3<Float>
    private let across: SIMD3<Float>
    private var angle: Float
    private let speed: Float

    /// The orbit passes through `peak` (a direction from Earth's centre) and
    /// moves towards `across` from there. `start` is radians past the peak.
    init(around centre: SIMD3<Float>, radius: Float, distance: Float,
         peak: SIMD3<Float>, across: SIMD3<Float>, start: Float = 0, lap: Float = 480) {
        self.centre = centre
        self.distance = distance
        self.peak = simd_normalize(peak)
        // Square it up with the peak so the path is a true circle
        self.across = simd_normalize(across - self.peak * simd_dot(across, self.peak))
        angle = start
        speed = 2 * .pi / lap
        root.scale = .init(repeating: radius)      // the model has a 1 m radius
        update(dt: 0)
    }

    func load() async {
        guard let model = try? await Entity(named: "moon", in: .main) else {
            print("moon.usdz is missing from the app bundle")
            return
        }
        root.addChild(model)
    }

    func update(dt: Float) {
        angle += speed * dt
        root.position = centre + (peak * cos(angle) + across * sin(angle)) * distance
        // The model's near side faces +Z
        let near = simd_normalize(centre - root.position)
        let side = simd_normalize(simd_cross([0, 1, 0], near))
        root.orientation = simd_quatf(simd_float3x3(columns: (side, simd_cross(near, side), near)))
    }
}
