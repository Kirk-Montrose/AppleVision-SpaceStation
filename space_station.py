"""Space station hovering over Earth. For Blender 4.0 or newer.

Open the Scripting tab > Open (or New and paste) > Run Script, then press F12.
WARNING: this removes every object in the current file, so use a new one.
Everything is procedural, so no textures or add-ons are needed.
"""
import math
import random

import bpy
from mathutils import Vector

random.seed(7)

EARTH_R = 1000.0
CAM_POS = Vector((18.0, -27.0, 10.0))
CAM_TARGET = Vector((0.0, 0.0, 0.0))
ALTITUDE = 19.0          # camera height above Earth; larger = rounder horizon
SUN_DIR = Vector((-0.40, -0.70, 0.55)).normalized()
EARTH_CENTER = Vector((CAM_POS.x, CAM_POS.y, CAM_POS.z - ALTITUDE - EARTH_R))

scene = bpy.context.scene
if bpy.context.object and bpy.context.object.mode != "OBJECT":
    bpy.ops.object.mode_set(mode="OBJECT")
for obj in list(bpy.data.objects):
    bpy.data.objects.remove(obj, do_unlink=True)


# ---------------------------------------------------------------- helpers
def new_material(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.node_tree.nodes.clear()
    return mat


def node(tree, kind, inputs=None, **props):
    n = tree.nodes.new(kind)
    for key, value in props.items():
        setattr(n, key, value)
    for key, value in (inputs or {}).items():
        if isinstance(value, bpy.types.NodeSocket):
            tree.links.new(value, n.inputs[key])
        else:
            n.inputs[key].default_value = value
    return n


def math_node(tree, op, a, b=None):
    inputs = {0: a} if b is None else {0: a, 1: b}
    return node(tree, "ShaderNodeMath", inputs, operation=op).outputs[0]


def mix_color(tree, fac, a, b):
    n = node(tree, "ShaderNodeMix", {0: fac, 6: a, 7: b}, data_type="RGBA")
    return n.outputs[2]


def ramp(tree, fac, stops):
    n = node(tree, "ShaderNodeValToRGB", {0: fac})
    elements = n.color_ramp.elements
    while len(elements) < len(stops):
        elements.new(0.5)
    for element, (pos, color) in zip(elements, stops):
        element.position = pos
        element.color = (*color, 1.0)
    return n.outputs[0]


def surface(name, color, metallic=0.0, rough=0.5, glow=None, strength=0.0):
    mat = new_material(name)
    t = mat.node_tree
    inputs = {"Base Color": (*color, 1), "Metallic": metallic, "Roughness": rough}
    if glow:
        inputs["Emission Color"] = (*glow, 1)
        inputs["Emission Strength"] = strength
    bsdf = node(t, "ShaderNodeBsdfPrincipled", inputs)
    node(t, "ShaderNodeOutputMaterial", {"Surface": bsdf.outputs[0]})
    return mat


def hull_material(name, dark, light):
    """Metal with blocky panel-to-panel colour variation."""
    mat = new_material(name)
    t = mat.node_tree
    coords = node(t, "ShaderNodeTexCoord").outputs["Object"]
    cells = node(t, "ShaderNodeTexVoronoi", {"Vector": coords, "Scale": 2.2},
                 distance="CHEBYCHEV")
    grey = node(t, "ShaderNodeSeparateColor", {0: cells.outputs[1]}).outputs[0]
    color = mix_color(t, grey, (*dark, 1), (*light, 1))
    bsdf = node(t, "ShaderNodeBsdfPrincipled",
                {"Base Color": color, "Metallic": 0.75, "Roughness": 0.38})
    node(t, "ShaderNodeOutputMaterial", {"Surface": bsdf.outputs[0]})
    return mat


def finish(obj, name, mat, parent, smooth=True):
    obj.name = name
    obj.data.materials.append(mat)
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = len(poly.vertices) <= 4
    obj.parent = parent
    return obj


def cylinder(name, radius, depth, loc, mat, parent, rot=(0, 0, 0), verts=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius,
                                        depth=depth, location=loc, rotation=rot)
    return finish(bpy.context.object, name, mat, parent)


def box(name, size, loc, mat, parent, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    obj = bpy.context.object
    obj.scale = size
    return finish(obj, name, mat, parent, smooth=False)


def torus(name, major, minor, z, mat, parent):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=160, minor_segments=24,
                                     location=(0, 0, z))
    return finish(bpy.context.object, name, mat, parent)


def sphere(name, radius, loc, mat, parent, subdivisions=4):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdivisions,
                                          radius=radius, location=loc)
    return finish(bpy.context.object, name, mat, parent)


def empty(name, parent=None, loc=(0, 0, 0)):
    obj = bpy.data.objects.new(name, None)
    scene.collection.objects.link(obj)
    obj.parent = parent
    obj.location = loc
    return obj


def drive(obj, path, index, expression):
    obj.driver_add(path, index).driver.expression = expression


# ---------------------------------------------------------------- materials
hull = hull_material("Hull", (0.35, 0.37, 0.40), (0.75, 0.76, 0.78))
dark = hull_material("DarkHull", (0.05, 0.06, 0.07), (0.16, 0.17, 0.19))
gold = surface("GoldFoil", (0.85, 0.52, 0.12), metallic=1.0, rough=0.32)
cells = surface("SolarCells", (0.008, 0.018, 0.09), metallic=0.6, rough=0.18)
warm = surface("WarmWindow", (0, 0, 0), glow=(1.0, 0.68, 0.32), strength=6)
cool = surface("CoolWindow", (0, 0, 0), glow=(0.35, 0.72, 1.0), strength=6)
red = surface("RedLight", (0, 0, 0), glow=(1.0, 0.03, 0.02), strength=25)
green = surface("GreenLight", (0, 0, 0), glow=(0.03, 1.0, 0.2), strength=25)

# ---------------------------------------------------------------- station
station = empty("Station")
station.rotation_euler = (math.radians(7), math.radians(-9), 0)
drive(station, "location", 2, "0.25*sin(frame/40)")

# Central spine and hub
cylinder("Spine", 0.55, 10.0, (0, 0, 0), hull, station)
cylinder("HubDrum", 1.45, 1.8, (0, 0, 0), hull, station)
for z in (-0.95, 0.95):
    torus("HubTrim", 1.45, 0.11, z, gold, station)
for z, r, d in ((-2.4, 0.95, 1.3), (1.9, 0.85, 0.7), (4.2, 0.8, 0.9)):
    cylinder("Module", r, d, (0, 0, z), hull, station)
    torus("ModuleBand", r, 0.07, z + d / 2, dark, station)
    for i in range(14):
        a = math.tau * i / 14
        box("ModuleWindow", (0.05, 0.14, 0.16),
            (math.cos(a) * r, math.sin(a) * r, z), warm, station, (0, 0, a))
for i in range(32):
    a = math.tau * i / 32
    box("HubWindow", (0.06, 0.15, 0.32),
        (math.cos(a) * 1.45, math.sin(a) * 1.45, 0), cool, station, (0, 0, a))


def ring(name, major, minor, z, spokes, windows, speed):
    spin = empty(name, station, (0, 0, z))
    drive(spin, "rotation_euler", 2, f"frame*{speed}")
    torus(name + "Tube", major, minor, 0, hull, spin)
    torus(name + "InnerRail", major - minor - 0.12, 0.06, 0, gold, spin)
    for i in range(spokes):
        a = math.tau * i / spokes
        c, s = math.cos(a), math.sin(a)
        cylinder(name + "Spoke", 0.18, major, (c * major / 2, s * major / 2, 0),
                 dark, spin, (0, math.pi / 2, a), 20)
        box(name + "Habitat", (minor * 2.6, minor * 3.4, minor * 2.4),
            (c * major, s * major, 0), dark, spin, (0, 0, a))
    for i in range(windows):
        if random.random() < 0.25:     # some rooms have the lights off
            continue
        a = math.tau * i / windows
        r = major + minor * 0.985
        box(name + "Window", (0.05, 0.13, 0.11),
            (math.cos(a) * r, math.sin(a) * r, 0),
            warm if random.random() < 0.8 else cool, spin, (0, 0, a))


ring("MainRing", 5.6, 0.55, 0.0, 4, 150, 0.008)
ring("UpperRing", 3.0, 0.30, 3.1, 3, 80, -0.012)

# Solar arrays
array_z = -3.7
cylinder("Boom", 0.14, 20.0, (0, 0, array_z), dark, station, (0, math.pi / 2, 0))
for x in (-8.6, -5.4, 5.4, 8.6):
    for side in (-1, 1):
        wing = empty("SolarWing", station, (x, side * 2.45, array_z))
        wing.rotation_euler = (math.radians(28), 0, 0)
        box("Panel", (2.7, 4.2, 0.05), (0, 0, 0), cells, wing)
        for i in range(5):
            box("Rib", (0.035, 4.25, 0.08), (-1.35 + i * 0.675, 0, 0), gold, wing)
        for i in range(9):
            box("Rib", (2.75, 0.03, 0.08), (0, -2.1 + i * 0.525, 0), dark, wing)
    cylinder("Strut", 0.07, 1.0, (x, 0, array_z), gold, station,
             (math.pi / 2, 0, 0), 12)
sphere("PortLight", 0.11, (-10.1, 0, array_z), red, station)
sphere("StarboardLight", 0.11, (10.1, 0, array_z), green, station)

# Antennae, dish and docked capsule
cylinder("Mast", 0.06, 3.2, (0, 0, 6.4), dark, station, verts=12)
beacon = sphere("Beacon", 0.14, (0, 0, 8.05), red, station)
for axis in range(3):
    drive(beacon, "scale", axis, "1.0 if frame % 48 < 8 else 0.25")
for z, length in ((6.2, 1.6), (7.0, 1.0)):
    cylinder("Crossbar", 0.03, length, (0, 0, z), dark, station,
             (0, math.pi / 2, 0), 8)
bpy.ops.mesh.primitive_cone_add(vertices=48, radius1=0.2, radius2=1.0, depth=0.4,
                                end_fill_type="NOTHING", location=(1.4, -0.5, 5.2),
                                rotation=(math.radians(35), math.radians(30), 0))
finish(bpy.context.object, "Dish", gold, station)
cylinder("DishArm", 0.07, 1.6, (0.7, -0.25, 4.9), dark, station,
         (0, math.radians(70), math.radians(-20)), 12)
cylinder("DockPort", 0.35, 0.8, (0, 0, -5.3), dark, station)
cylinder("Capsule", 0.7, 0.9, (0, 0, -6.0), hull, station)
torus("CapsuleBand", 0.7, 0.06, -5.6, gold, station)

# ---------------------------------------------------------------- Earth
earth_mat = new_material("Earth")
t = earth_mat.node_tree
pos = node(t, "ShaderNodeTexCoord").outputs["Object"]


def noise(scale, detail=12.0, rough=0.62, distortion=0.0):
    return node(t, "ShaderNodeTexNoise",
                {"Vector": pos, "Scale": scale, "Detail": detail,
                 "Roughness": rough, "Distortion": distortion}).outputs[0]


land_noise = noise(9.0, 15.0)
land_mask = ramp(t, land_noise, [(0.50, (0, 0, 0)), (0.515, (1, 1, 1))])
ocean = ramp(t, land_noise, [(0.40, (0.002, 0.012, 0.055)),
                             (0.505, (0.010, 0.085, 0.16))])
land = ramp(t, noise(28.0), [(0.40, (0.015, 0.055, 0.012)),
                             (0.50, (0.075, 0.105, 0.025)),
                             (0.58, (0.22, 0.14, 0.055)),
                             (0.68, (0.36, 0.27, 0.15))])
ground = mix_color(t, land_mask, ocean, land)

swirls = ramp(t, noise(11.0, 15.0, 0.65, 1.4),
              [(0.49, (0, 0, 0)), (0.72, (1, 1, 1))])
wisps = ramp(t, noise(45.0, 10.0, 0.7, 0.6),
             [(0.38, (0.25, 0.25, 0.25)), (0.65, (1, 1, 1))])
clouds = math_node(t, "MULTIPLY", swirls, wisps)
color = mix_color(t, clouds, ground, (0.82, 0.84, 0.87, 1))

# Ocean is glossy (sun glint); land and clouds are matte
matte = math_node(t, "MAXIMUM", land_mask, clouds)
rough = node(t, "ShaderNodeMapRange",
             {"Value": matte, "To Min": 0.28, "To Max": 0.9}).outputs[0]
bsdf = node(t, "ShaderNodeBsdfPrincipled",
            {"Base Color": color, "Roughness": rough})
node(t, "ShaderNodeOutputMaterial", {"Surface": bsdf.outputs[0]})

earth = sphere("Earth", 1.0, EARTH_CENTER, earth_mat, None, subdivisions=8)
earth.scale = (EARTH_R,) * 3
drive(earth, "rotation_euler", 1, "frame*0.00006")

# Atmosphere: a blue glow based on how close each view ray passes to the limb
atmo_mat = new_material("Atmosphere")
t = atmo_mat.node_tree
geo = node(t, "ShaderNodeNewGeometry")
rel = node(t, "ShaderNodeVectorMath",
           {0: geo.outputs["Position"], 1: tuple(EARTH_CENTER)},
           operation="SUBTRACT").outputs[0]
cross = node(t, "ShaderNodeVectorMath", {0: rel, 1: geo.outputs["Incoming"]},
             operation="CROSS_PRODUCT").outputs[0]
b = node(t, "ShaderNodeVectorMath", {0: cross}, operation="LENGTH").outputs[1]

above = math_node(t, "MAXIMUM", math_node(t, "SUBTRACT", b, EARTH_R), 0.0)
outer = math_node(t, "EXPONENT", math_node(t, "MULTIPLY", above, -1 / 2.8))
ratio = math_node(t, "MINIMUM", math_node(t, "DIVIDE", b, EARTH_R), 1.0)
inner = math_node(t, "POWER", ratio, 130.0)
glow = math_node(t, "MULTIPLY", outer, inner)
front = math_node(t, "SUBTRACT", 1.0, geo.outputs["Backfacing"])
glow = math_node(t, "MULTIPLY", glow, front)

tint = ramp(t, glow, [(0.0, (0.01, 0.06, 0.45)), (0.6, (0.08, 0.32, 1.0)),
                      (1.0, (0.45, 0.72, 1.0))])
emit = node(t, "ShaderNodeEmission",
            {"Color": tint, "Strength": math_node(t, "MULTIPLY", glow, 1.6)})
clear = node(t, "ShaderNodeBsdfTransparent")
both = node(t, "ShaderNodeAddShader", {0: emit.outputs[0], 1: clear.outputs[0]})
node(t, "ShaderNodeOutputMaterial", {"Surface": both.outputs[0]})

atmo = sphere("Atmosphere", 1.0, EARTH_CENTER, atmo_mat, None, subdivisions=8)
atmo.scale = (EARTH_R * 1.012,) * 3
atmo.visible_shadow = False
atmo.visible_diffuse = False
atmo.visible_glossy = False

# ---------------------------------------------------------------- stars
world = bpy.data.worlds.new("Stars")
scene.world = world
world.use_nodes = True
t = world.node_tree
t.nodes.clear()
direction = node(t, "ShaderNodeTexCoord").outputs["Generated"]
stars = node(t, "ShaderNodeTexVoronoi", {"Vector": direction, "Scale": 350.0})
dot = math_node(t, "LESS_THAN", stars.outputs[0], 0.11)
rand = node(t, "ShaderNodeSeparateColor", {0: stars.outputs[1]}).outputs[0]
brightness = math_node(t, "MULTIPLY", math_node(t, "POWER", rand, 9.0), 4.0)
background = node(t, "ShaderNodeBackground",
                  {"Color": (0.8, 0.87, 1.0, 1),
                   "Strength": math_node(t, "MULTIPLY", dot, brightness)})
node(t, "ShaderNodeOutputWorld", {"Surface": background.outputs[0]})

# ---------------------------------------------------------------- light, camera
sun_data = bpy.data.lights.new("Sun", "SUN")
sun_data.energy = 4.0
sun_data.color = (1.0, 0.95, 0.88)
sun_data.angle = math.radians(0.5)
sun = bpy.data.objects.new("Sun", sun_data)
scene.collection.objects.link(sun)
sun.rotation_euler = SUN_DIR.to_track_quat("Z", "Y").to_euler()

cam_data = bpy.data.cameras.new("Camera")
cam_data.lens = 40
cam_data.clip_end = 10000
cam = bpy.data.objects.new("Camera", cam_data)
scene.collection.objects.link(cam)
cam.location = CAM_POS
cam.rotation_euler = (CAM_TARGET - CAM_POS).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam

# ---------------------------------------------------------------- render setup
scene.render.engine = "CYCLES"
scene.cycles.samples = 128
scene.cycles.use_denoising = True
scene.render.resolution_x = 1920
scene.render.resolution_y = 1080
scene.frame_start = 1
scene.frame_end = 250
scene.frame_set(1)

for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            space = area.spaces.active
            space.clip_end = 10000
            space.region_3d.view_perspective = "CAMERA"

print("Space station ready. Press F12 to render.")
