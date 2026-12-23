import SwiftUI
import RealityKit

/// Inside the station. Tap the back of your left hand to pick a tool, then
/// pinch with your right hand to use it. In the simulator there are no hands:
/// the menu stays open, and clicking a spot uses the tool there.
struct InteriorView: View {
    @State private var rig = InteriorRig()

    var body: some View {
        RealityView { content, attachments in
            content.add(rig.station)
            content.add(rig.player)
            if let menu = attachments.entity(for: "tools") { rig.attachMenu(menu) }
            rig.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak rig] event in
                MainActor.assumeIsolated {
                    rig?.update(dt: Float(event.deltaTime))
                }
            }
        } attachments: {
            Attachment(id: "tools") { ToolMenu(rig: rig) }
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    rig.tap(at: value.convert(value.location3D, from: .local, to: .scene))
                }
        )
        .task { await rig.load() }
        .task { await rig.trackHead() }
        .task { await rig.trackHands() }
    }
}

/// Opens above your left hand: the tools, and quick jumps underneath.
private struct ToolMenu: View {
    let rig: InteriorRig

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ForEach(Tool.allCases) { tool in
                    ToolCard(tool: tool, isEquipped: rig.belt.equipped == tool) { rig.equip(tool) }
                }
            }
            HStack(spacing: 8) {
                ForEach(Waypoint.allCases) { waypoint in
                    Button { rig.teleport(to: waypoint) } label: {
                        Label(waypoint.label, systemImage: waypoint.icon)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(.bordered)
                    .tint(waypoint.tint)
                }
            }
        }
        .padding(18)
        .glassBackgroundEffect(in: .rect(cornerRadius: 34))
    }
}

private struct ToolCard: View {
    let tool: Tool
    let isEquipped: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    if tool == .hands {
                        Image(systemName: "hand.raised.fingers.spread.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(.white, .cyan)
                    } else {
                        Image("tool-" + tool.model).resizable().scaledToFit()
                    }
                }
                .frame(width: 130, height: 110)
                Text(tool.label).font(.headline)
                Text(tool.hint).font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(isEquipped ? Color.cyan.opacity(0.28) : Color.white.opacity(0.06), in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(isEquipped ? Color.cyan : .clear, lineWidth: 3)
            }
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.roundedRectangle(radius: 22))
        .accessibilityAddTraits(isEquipped ? .isSelected : [])
    }
}

/// Named places in the station you can jump to.
enum Waypoint: String, CaseIterable, Identifiable {
    case hub, market, corridor, observation

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Where you stand, in station space.
    var position: SIMD3<Float> {
        switch self {
        case .hub:         return .zero
        case .market:      return [-2.0, 0, 0.2]
        case .corridor:    return [0, 0, -6.6]
        case .observation: return [0, 0, InteriorBuilder.corridorEndZ + 1.2]
        }
    }

    var icon: String {
        switch self {
        case .hub:         return "circle.hexagongrid"
        case .market:      return "chart.line.uptrend.xyaxis"
        case .corridor:    return "arrow.forward.to.line"
        case .observation: return "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .hub:         return .cyan
        case .market:      return .green
        case .corridor:    return .orange
        case .observation: return .purple
        }
    }
}
