import SwiftUI

// NOTE: this file must not import RealityKit. RealityKit has its own
// `Scene` type, which makes SwiftUI's `Scene` (the App body type)
// ambiguous and breaks the @main App.

enum Space: String {
    case orbit, interior
}

/// Which immersive space is open, shared by the window and the spaces.
@MainActor
@Observable
final class SpaceModel {
    var open: Space?

    /// Also covers leaving with the Digital Crown. Ignores a late goodbye
    /// from the old space after the other one has already opened.
    func closed(_ space: Space) {
        if open == space { open = nil }
    }
}

@main
struct SpaceStationApp: App {
    @State private var model = SpaceModel()

    var body: some Scene {
        WindowGroup {
            LaunchView().environment(model)
        }
        .defaultSize(width: 460, height: 600)

        ImmersiveSpace(id: Space.orbit.rawValue) {
            OrbitView().onDisappear { model.closed(.orbit) }
        }
        .immersionStyle(selection: .constant(.full), in: .full)
        .upperLimbVisibility(.hidden)

        ImmersiveSpace(id: Space.interior.rawValue) {
            InteriorView().onDisappear { model.closed(.interior) }
        }
        .immersionStyle(selection: .constant(.full), in: .full)
        .upperLimbVisibility(.hidden)
    }
}

struct LaunchView: View {
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissImmersiveSpace) private var dismissSpace
    @Environment(SpaceModel.self) private var model
    @State private var busy = false

    var body: some View {
        VStack(spacing: 16) {
            // Out of the way once you're inside a space
            if model.open == nil { StationLoaderView() }
            Text("Space Station").font(.largeTitle)
            Text(busy ? "Boarding the station…"
                      : "Watch it hang over Earth, or step inside.\nRight pinch fires, left pinch teleports.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(model.open == .orbit ? "Return home" : "Go to orbit") {
                Task { await toggle(.orbit) }
            }
            .buttonStyle(.bordered)
            Button(model.open == .interior ? "Leave the station" : "Step inside the station") {
                Task { await toggle(.interior) }
            }
            .buttonStyle(.borderedProminent)
        }
        .disabled(busy)
        .padding()
    }

    private func toggle(_ space: Space) async {
        busy = true
        defer { busy = false }
        let previous = model.open
        if previous != nil {
            await dismissSpace()
            model.open = nil
        }
        guard previous != space else { return }
        if case .opened = await openSpace(id: space.rawValue) {
            model.open = space
        }
    }
}
