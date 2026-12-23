import SwiftUI
import RealityKit

/// Inside the station. With tracked hands: right pinch fires the ray gun,
/// left pinch aims a teleport and letting go jumps there. In the simulator
/// (no hands): click the floor to teleport, anything else to shoot at it.
struct InteriorView: View {
    @State private var rig = InteriorRig()

    var body: some View {
        RealityView { content, attachments in
            content.add(rig.station)
            content.add(rig.player)
            if let menu = attachments.entity(for: "waypoints") { rig.attachMenu(menu) }
            rig.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak rig] event in
                MainActor.assumeIsolated {
                    rig?.update(dt: Float(event.deltaTime))
                }
            }
        } attachments: {
            Attachment(id: "waypoints") {
                WaypointMenu { rig.teleport(to: $0) }
            }
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    rig.tap(at: value.convert(value.location3D, from: .local, to: .scene))
                }
        )
        .task { await rig.loadAssets() }
        .task { await rig.trackHead() }
        .task { await rig.trackHands() }
    }
}

/// Buttons that jump straight to the named places in the station.
private struct WaypointMenu: View {
    let onSelect: (Waypoint) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Waypoint.allCases) { waypoint in
                Button { onSelect(waypoint) } label: {
                    Label(waypoint.label, systemImage: waypoint.icon)
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(waypoint.tint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassBackgroundEffect()
    }
}

/// Named places in the station you can jump to.
enum Waypoint: String, CaseIterable, Identifiable {
    case hub, corridor, observation

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Where you stand, in station space.
    var position: SIMD3<Float> {
        switch self {
        case .hub:         return .zero
        case .corridor:    return [0, 0, -6.6]
        case .observation: return [0, 0, InteriorBuilder.corridorEndZ + 1]
        }
    }

    var icon: String {
        switch self {
        case .hub:         return "circle.hexagongrid"
        case .corridor:    return "arrow.forward.to.line"
        case .observation: return "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .hub:         return .cyan
        case .corridor:    return .orange
        case .observation: return .purple
        }
    }
}
