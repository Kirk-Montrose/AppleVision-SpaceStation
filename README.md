# Space Station — Vision Pro app

Open `SpaceStation.xcodeproj` in Xcode, pick your Vision Pro (or the visionOS Simulator), and Run.

The launch window has a cute animated 3D station as its loader/splash (LoaderView.swift): round hub with a face, spinning gem ring, solar wings, blinking lights, tiny Earth — it bobs and sways, and while a space is opening the window reads "Boarding the station…".

Two immersive spaces: "Go to orbit" (the station over Earth) and "Step inside the station".

Inside: a twelve-sided hub with ribbed, panelled walls, tall windows onto Earth with bench seats, four consoles with live-looking screens, a garden wall, crates and tanks, a round airlock with a turning wheel, a holo table with a miniature of the station, and an octagonal corridor to an observation window. Its lighting is ray traced in Blender and baked into the textures, so it looks rich and costs the headset very little; only reflections are computed live. Six floating targets score on the wall board; hit ones pop and move.

Market core (`StockDisplay`, data in `MarketFeed`): a projector pedestal by the portholes with a live 3D candlestick chart, eight stocks orbiting it as moons, and a ticker ring under the hub ceiling. It moves to the next stock every 16 seconds; shoot a moon to chart that stock, or shoot the chart to skip ahead. Prices are SIMULATED and labelled that way; the comment on `MarketFeed` says how to plug in real quotes.

Controls inside:
- Tap the back of your left hand (the glowing badge on the glove) with your right index finger to open the tool menu. Tap again to close it.
- Hands (what you start with): push floating things, or pinch / close your fist to grab, carry and throw them. The left hand can always grab. `ZeroG` runs this.
- Ray gun: right pinch fires, hold to keep firing.
- Teleporter: hold a right pinch to aim the arc, let go to jump to the marker. It only lands on clear floor.
- The menu also has quick jumps: Hub / Market / Corridor / Observation.
- Simulator, or hand tracking declined: the menu stays open at your left, and clicking a spot uses the equipped tool there.

Interior code: `InteriorView` (SwiftUI view + tool menu), `InteriorRig` (game loop), `InteriorBuilder` (loads and dresses `interior.usdz`), `HandTools` (tool belt, ray gun, teleporter unit), `Teleporter` (aim arc and jump), `HandTracker` (all ARKit access), `GloveRig`. Station things are children of `rig.station`, which teleporting moves; anything that stays with the player goes in `rig.player`.

Models are built by scripts in `Blender/` (run from this folder with `/Applications/Blender.app/Contents/MacOS/Blender -b -P <script> -- <args>`):
- `interior.py -- bake 0.6` writes `interior.usdz` and the `bake-*` textures (about 10 minutes); `-- preview DIR` renders quick pictures.
- `exterior.py -- bake` writes `station.usdz`; `tools.py -- export` writes `raygun`, `jumper` and `target` plus the menu pictures.
- `python3 Blender/screens.py` redraws the console screens. `kit.py` is the shared modelling and baking code.
Part names matter: interior parts are `bucket_material`, and `InteriorBuilder` picks each material from that name.

Fixes made Dec 23 along the way: Info.plist no longer declares a volumetric default scene role (that crashed the app at launch — "no scenes declared match UIWindowSceneSessionRoleVolumetricApplication" — because the launch window is a plain window, a leftover from the Park Ave project's plist). InteriorBuilder.swift must not import SwiftUI: SwiftUI's `Material` type makes RealityKit's `Material` ambiguous (42 build issues, all from that one clash); it imports Foundation/RealityKit/UIKit and qualifies `RealityKit.Material`.

- `SpaceStation/SpaceStationApp.swift` — the app (SwiftUI only) : a window with a "Go to orbit" button that opens a full immersive space. It must not import RealityKit — RealityKit's own `Scene` type makes SwiftUI's `Scene` ambiguous and the @main App stops compiling (that was the Dec 23 rebuild failure).
- `SpaceStation/OrbitView.swift` — the immersive RealityKit scene: station, Earth, sun, and stars.
- `SpaceStation/station.usdz` — the station model, built by `Blender/exterior.py` (the first version came from `station.blend` / `space_station.py`). It is copied into the app bundle, and the code loads it as `Entity(named: "station")`. Inside it, `MainRing` and `UpperRing` are the entities the code spins.
- `SpaceStation/earth.usdz`, `moon.usdz`, `mars.usdz`, `jupiter.usdz` — photorealistic globes. Earth is loaded by `Realism.earth`. The Moon is used by `OrbitingMoon`; no scene uses Mars or Jupiter yet. Load with `Entity(named: "mars")` etc.: 1 m equatorial radius, north up, longitude 0 toward +Z (for the Moon, the side seen from Earth). Built by `make_planets.py`, which lists the source maps. Credits: Earth, NASA Earth Observatory (Blue Marble; land height from GEBCO); Moon, NASA's Scientific Visualization Studio; Mars, USGS Astrogeology and NASA MOLA; Jupiter, NASA/JPL/Space Science Institute.
- The original loose files (`station.blend`, `station.usdz`, `earth.png`, the Python scripts, and the first single-file `SpaceStationApp.swift` draft) are still in this folder, untouched. The app uses the copies inside `SpaceStation/`.

Project settings match the Park Ave House app: visionOS only (SDKROOT = xros, device family 7, visionOS 2.0), automatic signing with your team, bundle ID `com.kirkmontrose.SpaceStation` (changed from the draft's com.example.SpaceStation after Xcode said that ID was already taken and could not be registered to your team).

If you make your own station in Blender, replace `SpaceStation/station.usdz` with the new file — nothing else needs to change, as long as the rings are still named MainRing and UpperRing.
