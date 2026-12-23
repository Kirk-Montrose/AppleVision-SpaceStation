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
        .windowResizability(.contentSize)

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
        Group {
            if model.open == nil { welcome } else { bar }
        }
        .disabled(busy)
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            StationLoaderView()
            Text("Space Station").font(.largeTitle)
            Text(busy ? "Boarding the station…"
                      : "Watch it hang over Earth, or step inside.\nTap your left hand to pick a tool, pinch to use it.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            buttons
        }
        .padding(30)
        .frame(width: 480, height: 600)
    }

    /// Slim enough not to block the view once you're in a space.
    private var bar: some View {
        HStack(spacing: 12) { buttons }
            .padding(16)
            .fixedSize()
    }

    @ViewBuilder private var buttons: some View {
        Button(model.open == .orbit ? "Return home" : "Go to orbit") {
            Task { await toggle(.orbit) }
        }
        .buttonStyle(.bordered)
        Button(model.open == .interior ? "Leave the station" : "Step inside the station") {
            Task { await toggle(.interior) }
        }
        .buttonStyle(.borderedProminent)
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
