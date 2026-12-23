"""The station from outside.
  Blender -b -P Blender/exterior.py -- preview OUT_DIR
  Blender -b -P Blender/exterior.py -- bake          writes SpaceStation/station.usdz
MainRing and UpperRing must keep those names: the app spins them about local Z."""
import math
import os
import random
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from kit import *  # noqa: E402,F403

ARGS = sys.argv[sys.argv.index("--") + 1:]
APP = os.path.join(os.path.dirname(HERE), "SpaceStation")
random.seed(5)
scene = reset(gpu=False)
kit = Kit()
T, R = Matrix.Translation, lambda a, ax: Matrix.Rotation(a, 4, ax)
CORE, MAIN, UPPER = "Core", "Main", "Upper"


def plates(bucket, mats, r0, z0, r1, z1, n, thick=0.035, gap=0.012, skip=0.0, phase=0.0, out=None):
    """Hull plates around a cone section, with a few swapped for other finishes."""
    for i in range(n):
        if random.random() < skip:
            continue
        a, b = math.tau * (i + phase) / n, math.tau * (i + 1 + phase) / n
        q = [V((r0 * math.cos(a), r0 * math.sin(a), z0)), V((r0 * math.cos(b), r0 * math.sin(b), z0)),
             V((r1 * math.cos(b), r1 * math.sin(b), z1)), V((r1 * math.cos(a), r1 * math.sin(a), z1))]
        mid = sum(q, V((0, 0, 0))) / 4
        n_ = V((math.cos((a + b) / 2), math.sin((a + b) / 2), 0)) if out is None else None
        toward = mid + n_ * 5 if out is None else out(mid)
        kit.add(bucket, random.choice(mats), panel(q, toward, thick, 0.012, gap))


def windows(bucket, r, z, n, w, h, keep=0.8, mat=None, group=None):
    for i in range(n):
        if (group and i % group == group - 1) or random.random() > keep:
            continue
        m = R(math.tau * (i + .5) / n, "Z") @ T((r, 0, z))
        kit.add(bucket, mat or random.choice(["warm", "warm", "warm", "cool"]), cbox(0.03, w, h, 0.008), m)


def greebles(bucket, r, z0, z1, n):
    for _ in range(n):
        m = R(random.uniform(0, math.tau), "Z") @ T((r, 0, random.uniform(z0, z1)))
        s = random.uniform(0.05, 0.16), random.uniform(0.08, 0.26), random.uniform(0.06, 0.22)
        kit.add(bucket, random.choice(["white", "steel", "steel", "dark", "gold"]), cbox(*s, 0.012), m)


def truss(bucket, a, b, w, bays, mat="steel", r=0.02):
    """Square lattice beam from a to b."""
    a, b = V(a), V(b)
    d = (b - a).normalized()
    up = V((0, 0, 1)) if abs(d.z) < 0.9 else V((1, 0, 0))
    s = d.cross(up).normalized()
    u = s.cross(d)
    c = [(s * x + u * y) * (w / 2) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in c:
        kit.add(bucket, mat, tube([a + k, b + k], r * 1.4, 6))
    for i in range(bays + 1):
        p = a.lerp(b, i / bays)
        n = a.lerp(b, min(i + 1, bays) / bays)
        for j in range(4):
            kit.add(bucket, mat, tube([p + c[j], p + c[(j + 1) % 4]], r, 5))
            if i < bays:
                kit.add(bucket, mat, tube([p + c[(j + i) % 4], n + c[(j + i + 1) % 4]], r * .8, 5))


# ------------------------------------------------------------- central stack
core = [(0, -5.35), (.36, -5.35), (.36, -5.0), (.5, -4.85), (.5, -4.45), (.86, -4.25), (.9, -3.1), (.66, -2.9), (.66, -2.65),
        (.98, -2.45), (1.0, -1.45), (.8, -1.25), (1.3, -1.0), (1.46, -.82), (1.46, .82), (1.3, 1.0), (.84, 1.2), (.84, 2.3), (.55, 2.5),
        (.55, 3.62), (.8, 3.8), (.82, 4.6), (.62, 4.85), (.62, 4.95)]
kit.add(CORE, "dark", lathe(core, 64))
W = ["white", "white", "white", "grey"]
plates(CORE, W, .9, -4.2, .93, -3.65, 12)
plates(CORE, W, .93, -3.63, .93, -3.12, 12, phase=.5)
plates(CORE, W, 1.01, -2.42, 1.03, -1.48, 14)
plates(CORE, W, 1.33, -.98, 1.49, -.8, 24)
plates(CORE, ["white", "white", "grey", "orange"], 1.49, -.78, 1.49, -.3, 18)
plates(CORE, W, 1.49, .3, 1.49, .78, 18)
plates(CORE, W, 1.49, .8, 1.33, .98, 24)
plates(CORE, W, .87, 1.22, .87, 1.74, 12)
plates(CORE, ["white", "grey", "gold"], .87, 1.76, .87, 2.28, 12, phase=.5)
plates(CORE, W, .83, 3.82, .85, 4.58, 12)
kit.add(CORE, "steel", lathe([(1.46, -.28), (1.54, -.25), (1.54, -.2), (1.47, -.17)], 72))
kit.add(CORE, "steel", lathe([(1.47, .17), (1.54, .2), (1.54, .25), (1.46, .28)], 72))
windows(CORE, 1.46, 0, 40, .13, .2, .9, group=5)
windows(CORE, 1.05, -1.95, 28, .1, .1, .75, group=4)
windows(CORE, .85, 4.2, 24, .09, .16, .85, "cool")
for z, r in ((-4.25, .9), (-1.45, 1.04), (1.2, .9), (2.3, .88), (3.8, .84)):
    kit.add(CORE, "gold", torus(r, .035, 64, 8), T((0, 0, z)))
greebles(CORE, .56, 2.55, 3.55, 34)
greebles(CORE, .67, -2.88, -2.66, 16)
greebles(CORE, .52, -4.8, -4.5, 16)
greebles(CORE, 1.05, -2.4, -1.5, 8)
# Observation dome on top
kit.add(CORE, "glass", lathe([(.6 * math.cos(a), 4.95 + .5 * math.sin(a)) for a in [math.pi / 2 * i / 10 for i in range(10)]] + [(0, 5.45)], 48))
for i in range(8):
    a = math.tau * i / 8
    kit.add(CORE, "white", tube([(.61 * math.cos(b) * math.cos(a), .61 * math.cos(b) * math.sin(a), 4.95 + .51 * math.sin(b)) for b in [math.pi / 2 * k / 8 for k in range(9)]], .02, 6))
kit.add(CORE, "white", torus(.61, .05, 64, 10), T((0, 0, 4.95)))
kit.add(CORE, "steel", lathe([(.16, 5.42), (.16, 5.5), (.05, 5.56), (.03, 7.3), (0, 7.32)], 16))
for z, L in ((6.1, 1.3), (6.6, .9), (7.0, .55)):
    kit.add(CORE, "steel", cbox(L, .025, .025, .006, (0, 0, z)))
    kit.add(CORE, "steel", cbox(.025, L * .7, .025, .006, (0, 0, z + .06)))
kit.add(CORE, "red", lathe([(0, -.07), (.05, -.05), (.07, 0), (.05, .05), (0, .07)], 16), T((0, 0, 7.38)))


# ------------------------------------------------------------- spinning rings
def ring(bucket, Rm, w, h, n, spokes):
    """Rounded-box section: half width w, half height h."""
    b = min(w, h) * .55
    sec = [(Rm + w, -h + b), (Rm + w, h - b), (Rm + w - b, h), (Rm - w + b, h), (Rm - w, h - b), (Rm - w, -h + b), (Rm - w + b, -h), (Rm + w - b, -h)]
    kit.add(bucket, "dark", lathe(sec + sec[:1], n * 2))
    for e in range(8):
        (r0, z0), (r1, z1) = sec[e], sec[(e + 1) % 8]
        for i in range(n):
            block = i % (n // spokes) == 0
            if e in (0,) and not block and i % 3:
                continue        # window bays on the outer rim
            a0, a1 = math.tau * (i - .5) / n, math.tau * (i + .5) / n
            q = [V((r * math.cos(a), r * math.sin(a), z)) for r, a, z in ((r0, a0, z0), (r0, a1, z0), (r1, a1, z1), (r1, a0, z1))]
            mid = sum(q, V((0, 0, 0))) / 4
            am = math.tau * i / n
            axis = V((Rm * math.cos(am), Rm * math.sin(am), 0))
            mat = "steel" if block else ("orange" if e == 2 and i % 6 == 3 else ("grey" if (i * 5 + e * 3) % 7 == 0 else "white"))
            kit.add(bucket, mat, panel(q, mid + (mid - axis) * 5, .05 if block else .03, .014, .012))
    s = w / .6
    for i in range(n):
        if i % (n // spokes) and i % 3:
            for j in range(3):
                for z in (-.35 * (h - b), .45 * (h - b)):
                    if random.random() < .82:
                        a = math.tau * (i + (j - 1) * .3) / n
                        kit.add(bucket, random.choice(["warm", "warm", "warm", "cool"]), cbox(.03, .13 * s, .085 * s, .01), R(a, "Z") @ T((Rm + w, 0, z)))
        elif i % (n // spokes) == 0:
            m = R(math.tau * i / n, "Z") @ T((Rm + w + .05, 0, 0))
            kit.add(bucket, "dark", cbox(.1, .36 * s, .36 * s, .04), m)
            kit.add(bucket, "gold", lathe([(.13 * s, 0), (.13 * s, .08), (.09 * s, .09), (0, .09)], 20), m @ R(math.pi / 2, "Y"))
        if random.random() < .5:
            m = R(math.tau * (i + random.uniform(-.3, .3)) / n, "Z") @ T((Rm + random.uniform(-.4, .4) * w, 0, h + .02))
            kit.add(bucket, random.choice(["steel", "dark", "white"]), cbox(random.uniform(.08, .3) * s, random.uniform(.08, .3) * s, .1 * s, .014), m)
    kit.add(bucket, "gold", torus(Rm - w - .1, .035 * s, 120, 8))
    for i in range(spokes):
        a = math.tau * i / spokes
        d = V((math.cos(a), math.sin(a), 0))
        m = R(a, "Z") @ R(math.pi / 2, "Y")
        r0 = 1.5 if bucket == MAIN else .56
        L = Rm - w - r0
        kit.add(bucket, "white", lathe([(.13 * s, r0), (.13 * s, r0 + L)], 16), m)
        for k in range(5 if bucket == MAIN else 3):
            z = r0 + L * (k + .5) / (5 if bucket == MAIN else 3)
            kit.add(bucket, "steel", lathe([(.13 * s, z - .07), (.19 * s, z - .05), (.19 * s, z + .05), (.13 * s, z + .07)], 16), m)
        truss(bucket, d * r0, d * (Rm - w), .46 * s, 9 if bucket == MAIN else 5, "steel", .016 * s)
        kit.add(bucket, "dark", cbox(.22, 1.0 * s, .6 * s, .05), R(a, "Z") @ T((Rm - w - .04, 0, 0)))


ring(MAIN, 5.6, .62, .5, 48, 4)
ring(UPPER, 2.9, .33, .27, 30, 3)

# ------------------------------------------------------------- power truss and solar wings
Z = -3.68
truss(CORE, (.9, 0, Z), (10, 0, Z), .5, 18, "steel", .022)
truss(CORE, (-.9, 0, Z), (-10, 0, Z), .5, 18, "steel", .022)
for x in (-8.7, -5.2, 5.2, 8.7):
    kit.add(CORE, "gold", cbox(.6, .62, .62, .05, (x, 0, Z)))
    for side in (-1, 1):
        wing = T((x, 0, Z)) @ R(math.radians(24), "X" if side > 0 else "X")
        kit.add(CORE, "steel", tube([wing @ V((0, 0, 0)), wing @ V((0, side * 5.7, 0))], .045, 8))
        kit.add(CORE, "white", cbox(2.7, .12, .1, .02, (0, side * .72, 0)), wing)
        kit.add(CORE, "white", cbox(2.7, .1, .08, .02, (0, side * 5.65, 0)), wing)
        for half in (-1, 1):
            cx = half * .7
            kit.add(CORE, "steel", cbox(1.26, 4.8, .02, .006, (cx, side * 3.18, 0)), wing)
            for i in range(4):
                for j in range(15):
                    x0, y0 = cx - .6 + i * .3, side * 3.18 - 2.36 + j * .315
                    for face in (-1, 1):
                        z = face * .011
                        q = [wing @ V(p) for p in ((x0, y0, z), (x0 + .3, y0, z), (x0 + .3, y0 + .315, z), (x0, y0 + .315, z))]
                        kit.add(CORE, "solar", panel(q, wing @ V((x0, y0, face * 9)), .008, .003, .007))
kit.add(CORE, "red", cbox(.14, .14, .14, .05, (-10.1, 0, Z)))
kit.add(CORE, "green", cbox(.14, .14, .14, .05, (10.1, 0, Z)))

# Radiators
for a in (45, 135, 225, 315):
    m = R(math.radians(a), "Z")
    kit.add(CORE, "steel", tube([m @ V((1, 0, -1.95)), m @ V((3.9, 0, -1.95))], .05, 8))
    for i in range(4):
        kit.add(CORE, "white", cbox(.62, .04, .82, .014, (1.62 + i * .68, 0, -1.95)), m)
        for k in range(5):
            kit.add(CORE, "grey", cbox(.56, .055, .02, .005, (1.62 + i * .68, 0, -2.26 + k * .155)), m)

# Dish
m = T((1.55, -.6, 3.35)) @ R(math.radians(58), "Y") @ R(math.radians(-24), "X")
bowl = [(.95 * i / 12, .34 * (i / 12) ** 2) for i in range(13)]
kit.add(CORE, "white", lathe(bowl, 48, flip=True), m)
kit.add(CORE, "grey", lathe([(r, z - .03) for r, z in bowl], 48), m)
kit.add(CORE, "steel", torus(.95, .025, 64, 8), m @ T((0, 0, .33)))
for i in range(3):
    a = math.tau * i / 3
    kit.add(CORE, "steel", tube([m @ V((.62 * math.cos(a), .62 * math.sin(a), .15)), m @ V((0, 0, .72))], .014, 6))
kit.add(CORE, "gold", lathe([(.0, .64), (.08, .66), (.08, .78), (0, .8)], 16), m)
kit.add(CORE, "steel", tube([(.5, -.2, 3.1), (1.1, -.42, 3.1), m @ V((0, 0, -.02))], .05, 8))

# Shuttle docked underneath, and a cargo pod on the side
def ship(m, s=1.0):
    m = m @ Matrix.Scale(s, 4)
    kit.add(CORE, "white", lathe([(.22, 0), (.22, .1), (.4, .35), (.52, .8), (.54, 1.7), (.48, 1.95)], 32), m)
    plates_m = m
    for i in range(10):
        a = math.tau * i / 10
        kit.add(CORE, "dark" if i % 5 == 0 else "grey", cbox(.02, .2, .7, .008), plates_m @ R(a, "Z") @ T((.54, 0, 1.3)))
    kit.add(CORE, "steel", lathe([(.48, 1.95), (.4, 2.0), (.36, 2.0), (.36, 1.96), (0, 1.96)], 32), m)
    for i in range(3):
        kit.add(CORE, "dark", lathe([(.07, 1.95), (.14, 2.22), (.12, 2.22), (.05, 2.0)], 16), m @ R(math.tau * i / 3, "Z") @ T((.2, 0, 0)))
    for i in range(5):
        kit.add(CORE, "cool", cbox(.03, .12, .13, .012), m @ R((i - 2) * .32, "Z") @ T((.455, 0, .56)) @ R(-.25, "Y"))
    for side in (-1, 1):
        kit.add(CORE, "orange", extrude([(side * .5, .9), (side * 1.25, 1.65), (side * 1.25, 1.95), (side * .5, 1.8)], .05), m)


ship(T((0, 0, -5.3)) @ R(math.pi, "X"))
ship(T((0, 1.0, -3.4)) @ R(-math.pi / 2, "X") @ R(1.2, "Z"), .62)

# Robot arm
j = [(-.95, -.3, -1.7), (-1.6, -.9, -1.2), (-2.6, -1.3, -2.5), (-3.0, -1.35, -3.1)]
kit.add(CORE, "white", tube(j[:2], .06, 10))
kit.add(CORE, "white", tube(j[1:3], .05, 10))
kit.add(CORE, "steel", tube(j[2:], .04, 10))
for p in j[1:3]:
    kit.add(CORE, "orange", cbox(.2, .2, .2, .06, p))

# ------------------------------------------------------------- build
k = dict(scale=.45)
mats = {
    "white": paint("white", (.78, .78, .76), .10, .28, .4, .45, **k),
    "grey": paint("grey", (.40, .43, .47), .14, .3, .4, .45, **k),
    "steel": paint("steel", (.24, .26, .29), .12, .3, .5, .4, .0, **k),
    "dark": paint("dark", (.05, .055, .065), .2, .3, .3, .5, **k),
    "orange": paint("orange", (.80, .22, .04), .08, .3, .5, .45, **k),
    "gold": paint("gold", (.88, .56, .16), .15, .3, 0, .28, 1.0, **k),
    "solar": paint("solar", (.018, .045, .17), .35, .1, 0, .18, 0, **k),
    "glass": plain("glass", (.02, .07, .12), .06),
    "warm": glow("warm", (1, .66, .3), 4), "cool": glow("cool", (.4, .8, 1), 4),
    "red": glow("red", (1, .06, .04), 8), "green": glow("green", (.1, 1, .3), 8),
}
station = bpy.data.objects.new("Station", None)
scene.collection.objects.link(station)
parents = {CORE: station}
for bucket, name, z in ((MAIN, "MainRing", 0), (UPPER, "UpperRing", 3.05)):
    e = bpy.data.objects.new(name, None)
    scene.collection.objects.link(e)
    e.parent, e.location = station, (0, 0, z)
    parents[bucket] = e
objs = kit.build(mats, 35, parents)
station.rotation_euler = (math.radians(7), math.radians(-9), 0)
bpy.context.view_layer.update()
print("TRIS", sum(len(p.vertices) - 2 for o in objs.values() for p in o.data.polygons), "OBJECTS", len(objs))

world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"].inputs

if ARGS[0] == "preview":
    bg[0].default_value = (.03, .05, .09, 1)
    d = bpy.data.lights.new("Sun", "SUN")
    d.energy = 4.5
    o = bpy.data.objects.new("Sun", d)
    o.rotation_euler = V((-.4, -.7, .55)).to_track_quat("Z", "Y").to_euler()
    scene.collection.objects.link(o)
    preview(ARGS[1] + "/e_all.png", (15, -23, 9), (0, 0, -.6), 40)
    preview(ARGS[1] + "/e_close.png", (6, -9.5, 4), (.5, 0, .3), 35)
else:
    # Paint x soft shadowing in one atlas. Sunlight stays live, as the rings turn.
    size = 4096
    painted = [o for (b_, mat), o in objs.items() if mat in ("white", "grey", "steel", "dark", "orange", "gold", "solar")]
    unwrap(painted, .0004)
    next(n for n in mats["gold"].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Metallic"].default_value = 0   # metals bake black
    color = bake(painted, size, "DIFFUSE", 4, {"COLOR"}, 6)
    world.light_settings.distance = 1.2
    ao = upscale(bake(painted, size // 2, "AO", 48, None, 4), 2)
    tex = os.path.join(bpy.app.tempdir, "station_paint.jpg")
    save_jpeg(srgb(color * (.25 + .75 * ao)), tex, 90)
    image = bpy.data.images.load(tex)
    rough = {"white": .5, "grey": .45, "steel": .4, "dark": .5, "orange": .45, "gold": .28, "solar": .2}
    for name, r in rough.items():
        m = mats[name]
        t = m.node_tree
        t.nodes.clear()
        tn, bs, out = t.nodes.new("ShaderNodeTexImage"), t.nodes.new("ShaderNodeBsdfPrincipled"), t.nodes.new("ShaderNodeOutputMaterial")
        tn.image = image
        t.links.new(tn.outputs[0], bs.inputs["Base Color"])
        t.links.new(bs.outputs[0], out.inputs[0])
        bs.inputs["Roughness"].default_value = r
        bs.inputs["Metallic"].default_value = {"gold": .35, "steel": .2}.get(name, 0)   # full metal only mirrors black space
    for name in ("warm", "cool", "red", "green"):
        next(n for n in mats[name].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Emission Strength"].default_value = 1
    export(os.path.join(APP, "station.usdz"), [station, *station.children_recursive])
    print("EXPORTED", os.path.getsize(os.path.join(APP, "station.usdz")))
