# Space Station — Vision Pro app

Open `SpaceStation.xcodeproj` in Xcode, pick your Vision Pro (or the visionOS Simulator), and Run.

The launch window has a cute animated 3D station as its loader/splash (LoaderView.swift): round hub with a face, spinning gem ring, solar wings, blinking lights, tiny Earth — it bobs and sways, and while a space is opening the window reads "Boarding the station…".

Two immersive spaces: "Go to orbit" (the station over Earth) and "Step inside the station".

Inside: a hub with four working consoles (glowing screens, button grids, blinking LEDs), a holo table with a rotating miniature of the station, an airlock with a spinning door wheel and hazard stripes, crates and canisters, zero-g floaters, portholes onto Earth and stars, and a corridor to an observation window. The ray gun (white/orange, glowing cyan core, copper coils, pink emitter) sits in your right hand via ARKit hand tracking. Six floating target rings score on the wall board; hit rings pop and move.

Controls inside:
- Right pinch: fire (hold to keep firing).
- Left pinch: hold to aim the beam at the floor, let go to teleport to the marker. The marker only lands on clear floor.
- The Hub / Corridor / Observation menu floats at your lower left.
- Simulator, or hand tracking declined: click or pinch the floor to teleport, anything else to shoot at it.

Interior code: `InteriorView` (SwiftUI view + menu), `InteriorRig` (game loop), `InteriorBuilder` (geometry), `RayGun`, `Teleporter`, `HandTracker` (all ARKit access), `GloveRig`. Station things are children of `rig.station`, which teleporting moves; anything that stays with the player goes in `rig.player`.

Fixes made Dec 23 along the way: Info.plist no longer declares a volumetric default scene role (that crashed the app at launch — "no scenes declared match UIWindowSceneSessionRoleVolumetricApplication" — because the launch window is a plain window, a leftover from the Park Ave project's plist). InteriorBuilder.swift must not import SwiftUI: SwiftUI's `Material` type makes RealityKit's `Material` ambiguous (42 build issues, all from that one clash); it imports Foundation/RealityKit/UIKit and qualifies `RealityKit.Material`.

- `SpaceStation/SpaceStationApp.swift` — the app (SwiftUI only) : a window with a "Go to orbit" button that opens a full immersive space. It must not import RealityKit — RealityKit's own `Scene` type makes SwiftUI's `Scene` ambiguous and the @main App stops compiling (that was the Dec 23 rebuild failure).
- `SpaceStation/OrbitView.swift` — the immersive RealityKit scene: station, Earth, sun, and stars.
- `SpaceStation/station.usdz` — the station model exported from Blender (`station.blend` / `space_station.py` + `export_for_vision_pro.py`). It is copied into the app bundle, and the code loads it as `Entity(named: "station")`. Inside it, `MainRing` and `UpperRing` are the entities the code spins.
- `SpaceStation/Assets.xcassets/earth.imageset/earth.png` — the baked Earth texture. The code loads it as `TextureResource(named: "earth")`; that name only resolves because the image lives in the asset catalog under that name.
- The original loose files (`station.blend`, `station.usdz`, `earth.png`, the Python scripts, and the first single-file `SpaceStationApp.swift` draft) are still in this folder, untouched. The app uses the copies inside `SpaceStation/`.

Project settings match the Park Ave House app: visionOS only (SDKROOT = xros, device family 7, visionOS 2.0), automatic signing with your team, bundle ID `com.kirkmontrose.SpaceStation` (changed from the draft's com.example.SpaceStation after Xcode said that ID was already taken and could not be registered to your team).

If you re-export the station from Blender, replace `SpaceStation/station.usdz` with the new file (and `earth.imageset/earth.png` if the Earth bake changes) — nothing else needs to change, as long as the rings are still named MainRing and UpperRing.
