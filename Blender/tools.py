"""Hand tools and target: raygun.usdz, jumper.usdz, target.usdz plus menu pictures.
  Blender -b -P Blender/tools.py -- preview OUT_DIR | export
In Blender the tools point along +Y (app -Z), grip hanging down -Z."""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from kit import *  # noqa: E402,F403

ARGS = sys.argv[sys.argv.index("--") + 1:]
APP = os.path.join(os.path.dirname(HERE), "SpaceStation")
scene = reset(gpu=False)
T, R = Matrix.Translation, lambda a, ax: Matrix.Rotation(a, 4, ax)
mats = {
    "enamel": plain("enamel", (.86, .84, .79), .22), "orange": plain("orange", (.85, .20, .03), .25),
    "chrome": plain("chrome", (.78, .8, .83), .16, 1), "copper": plain("copper", (.85, .42, .22), .22, 1),
    "gunmetal": plain("gunmetal", (.10, .11, .13), .32, .9), "rubber": plain("rubber", (.025, .027, .03), .7),
    "violet": plain("violet", (.16, .07, .42), .25),
    "blue": plain("blue", (.03, .16, .42), .25), "coffee": plain("coffee", (.05, .02, .01), .15),
    "cyan": glow("cyan", (.15, .85, 1), 3), "pink": glow("pink", (1, .22, .62), 3), "amber": glow("amber", (1, .45, .08), 3),
    "tint": glow("tint", (1, .5, .1), 3),
}
AX = T((0, 0, .018)) @ R(-math.pi / 2, "X")       # lathe Z becomes tool forward


def grip(k, b, plate):
    prof = [(-.045, -.005), (-.02, -.028), (-.03, -.06), (-.045, -.1), (-.058, -.15), (-.102, -.145), (-.094, -.09), (-.09, -.04), (-.1, -.005)]
    for w, sh, mat in ((.022, 0, "rubber"), (.032, .006, "rubber"), (.038, .013, plate)):
        cy, cz = -.07, -.08
        p = [(cy + (y - cy) * (1 - sh * 9), cz + (z - cz) * (1 - sh * 6)) for y, z in prof]
        k.add(b, mat, extrude(p, w))
    for i in range(4):
        k.add(b, "gunmetal", cbox(.026, .012, .012, .004, (0, -.0255 - i * .0065, -.05 - i * .022)))
    k.add(b, "chrome", cbox(.034, .052, .008, .003), T((0, -.08, -.151)) @ R(.1, "X"))
    guard = [(0, -.022, -.012), (0, .018, -.014), (0, .028, -.03), (0, .018, -.05), (0, -.03, -.054)]
    k.add(b, "chrome", sweep(guard, rect(.012, .004, .0015), up=(1, 0, 0)))
    k.add(b, "orange", sweep([(0, .002, -.01), (0, -.002, -.025), (0, .006, -.042)], rect(.007, .008, .002), up=(1, 0, 0)))


def raygun():
    k = Kit()
    b = "Gun"
    k.add(b, "enamel", lathe([(0, -.125), (.012, -.122), (.026, -.108), (.036, -.08), (.040, -.045), (.040, -.02), (.037, -.012)], 40), AX)
    k.add(b, "chrome", lathe([(.037, -.014), (.043, -.01), (.043, -.002), (.03, .002)], 40), AX)
    k.add(b, "cyan", lathe([(.0, -.004), (.022, -.004), (.026, .02), (.022, .05), (0, .05)], 32), AX)
    for i in range(8):
        k.add(b, "chrome", tube([(.0355, 0, -.004), (.039, 0, .022), (.0345, 0, .05)], .0028, 8), AX @ R(math.tau * i / 8, "Z"))
    k.add(b, "chrome", lathe([(.028, .046), (.040, .05), (.040, .058), (.034, .063)], 40), AX)
    k.add(b, "enamel", lathe([(.036, .06), (.034, .085), (.024, .115), (.017, .125)], 40), AX)
    for i, r in enumerate((.037, .033, .029, .025)):
        z = .134 + i * .021
        k.add(b, "copper", lathe([(.012, z - .004), (r - .003, z - .004), (r, z - .001), (r, z + .002), (r - .003, z + .005), (.012, z + .005)], 40), AX)
    k.add(b, "gunmetal", lathe([(.0135, .12), (.0125, .24)], 28), AX)
    k.add(b, "chrome", lathe([(.0125, .235), (.017, .24), (.013, .252), (.018, .275), (.027, .292), (.029, .296), (.026, .298), (.014, .28), (0, .28)], 40), AX)
    k.add(b, "pink", lathe([(0, .272), (.009, .276), (.0135, .287), (.012, .299), (.006, .307), (0, .309)], 28), AX)
    # Tail fin, side fins and sight
    k.add(b, "orange", extrude([(-.128, .026), (-.02, .056), (-.03, .072), (-.075, .098), (-.142, .108), (-.122, .07)], .007))
    for s in (-1, 1):
        k.add(b, "orange", extrude([(-.125, 0), (-.03, .034), (-.045, .046), (-.09, .06), (-.142, .062), (-.122, .035)], .006), T((s * .008, 0, .018)) @ R(s * math.radians(112), "Y"))
        k.add(b, "chrome", lathe([(.012, 0), (.012, .004), (.008, .006), (0, .006)], 20), T((s * .0385, -.05, .02)) @ R(s * math.pi / 2, "Y"))
        k.add(b, "amber", lathe([(.0065, .006), (.004, .0085), (0, .009)], 16), T((s * .0385, -.05, .02)) @ R(s * math.pi / 2, "Y"))
    k.add(b, "chrome", torus(.011, .0024, 28, 8), T((0, .075, .066)) @ R(math.pi / 2, "X"))
    k.add(b, "gunmetal", cbox(.006, .012, .012, .002, (0, .075, .052)))
    k.add(b, "gunmetal", cbox(.026, .085, .026, .006, (0, -.055, -.012)))
    grip(k, b, "orange")
    return k


def jumper():
    k = Kit()
    b = "Body"
    k.add(b, "enamel", lathe([(0, -.115), (.014, -.112), (.03, -.095), (.037, -.065), (.037, -.03), (.03, -.012)], 40), AX)
    k.add(b, "chrome", lathe([(.03, -.014), (.041, -.01), (.041, 0), (.024, .008), (.015, .02), (.013, .05)], 40), AX)
    k.add(b, "cyan", lathe([(.0375, -.055), (.0385, -.053), (.0385, -.047), (.0375, -.045)], 40), AX)
    k.add(b, "gunmetal", cbox(.026, .08, .026, .006, (0, -.055, -.012)))
    # Wrist display on top
    top = T((0, -.055, .062)) @ R(-.25, "X")
    k.add(b, "gunmetal", cbox(.05, .06, .012, .004), top)
    k.add(b, "cyan", cbox(.04, .048, .003, .001, (0, 0, .0055)), top)
    # Three claws holding a ring
    k.add(b, "violet", torus(.056, .0085, 56, 14), AX @ T((0, 0, .125)))
    k.add(b, "chrome", torus(.056, .0098, 56, 8), AX @ T((0, 0, .125)) @ Matrix.Diagonal((1.0, 1.0, .35, 1)))
    k.add(b, "cyan", torus(.0475, .0022, 56, 8), AX @ T((0, 0, .125)))
    for i in range(3):
        r = AX @ R(math.tau * (i + .25) / 3, "Z")
        pts = [r @ V(p) for p in ((.012, 0, .0), (.034, 0, .02), (.057, 0, .06), (.066, 0, .1), (.064, 0, .14), (.05, 0, .165))]
        k.add(b, "enamel", sweep(pts, rect(.013, .009, .003), up=r.to_3x3() @ V((0, 1, 0))))
        k.add(b, "orange", cbox(.013, .016, .016, .004, (.066, 0, .122)), r)
    grip(k, b, "violet")
    # Crystal: separate so the app can spin it. Its pivot is its centre.
    c = [(0, 0, .034), (0, 0, -.034)] + [(.017 * math.cos(math.tau * i / 6), .017 * math.sin(math.tau * i / 6), 0) for i in range(6)]
    k.add("Crystal", "cyan", (c, [(0, 2 + i, 2 + (i + 1) % 6) for i in range(6)] + [(1, 2 + (i + 1) % 6, 2 + i) for i in range(6)]))
    return k


def target():
    k = Kit()
    b, m = "Target", R(math.pi / 2, "X")
    for i in range(4):
        a0 = math.tau * i / 4 + .12
        arc = [(.225 * math.cos(a0 + 1.33 * j / 16), .225 * math.sin(a0 + 1.33 * j / 16), 0) for j in range(17)]
        k.add(b, "enamel", sweep(arc, rect(.036, .05, .011), up=(0, 0, 1)), m)
        arc = [(p[0] * .905, p[1] * .905, 0) for p in arc]
        k.add(b, "tint", sweep(arc, rect(.007, .03, .002), up=(0, 0, 1)), m)
        k.add(b, "gunmetal", cbox(.06, .035, .032, .008, (.225, 0, 0)), m @ R(math.tau * i / 4, "Z"))
        k.add(b, "gunmetal", cbox(.13, .006, .006, .002, (.14, 0, 0)), m @ R(math.tau * i / 4, "Z"))
    k.add(b, "tint", torus(.115, .007, 48, 10), m)
    k.add(b, "orange", lathe([(0, -.024), (.03, -.022), (.05, -.01), (.054, 0), (.05, .01), (.03, .022), (0, .024)], 32), m)
    k.add(b, "tint", lathe([(.026, .0235), (.018, .03), (0, .032)], 24), m)
    k.add(b, "tint", lathe([(0, -.032), (.018, -.03), (.026, -.0235)], 24), m)
    return k


def mug():
    k, b = Kit(), "Mug"
    k.add(b, "enamel", lathe([(0, -.045), (.03, -.045), (.036, -.04), (.038, .045), (.0365, .048), (.034, .045), (.032, -.036), (0, -.038)], 40))
    k.add(b, "blue", lathe([(.0375, -.012), (.0392, -.01), (.0396, .012), (.0386, .014)], 40))
    k.add(b, "enamel", sweep([(.036, 0, .03), (.055, 0, .032), (.066, 0, .016), (.066, 0, -.01), (.055, 0, -.026), (.035, 0, -.026)], rect(.009, .008, .003), up=(0, 1, 0)))
    k.add(b, "coffee", lathe([(.0335, .026), (0, .026)], 32))
    return k


def shuttle():
    k, b = Kit(), "Shuttle"
    k.add(b, "enamel", lathe([(0, -.1), (.022, -.1), (.03, -.085), (.034, -.03), (.033, .04), (.024, .08), (.01, .102), (0, .105)], 32), R(-math.pi / 2, "X"))
    k.add(b, "blue", lathe([(.0332, .044), (.0305, .056), (.031, .056), (.0338, .044)], 32), R(-math.pi / 2, "X"))
    k.add(b, "gunmetal", cbox(.03, .034, .012, .005, (0, .062, .0205)))
    for s in (-1, 1):
        k.add(b, "enamel", sweep([(s * .02, -.045, -.008), (s * .1, -.075, .004)], rect(.06, .006, .002), up=(0, 0, 1)))
        k.add(b, "orange", cbox(.012, .1, .016, .005, (s * .1, -.07, .005)))
        k.add(b, "cyan", cbox(.007, .004, .009, .002, (s * .1, -.121, .005)))
    k.add(b, "cyan", lathe([(0, .1005), (.014, .1005), (.014, .099)], 24), R(math.pi / 2, "X"))
    return k


def ball():
    k, b = Kit(), "Ball"
    pts = [(.055 * math.cos(a), .055 * math.sin(a)) for a in [-math.pi / 2 + math.pi * i / 24 for i in range(25)]]
    pts[0], pts[-1] = (0, -.055), (0, .055)
    k.add(b, "orange", lathe(pts[:11], 40))
    k.add(b, "enamel", lathe(pts[10:15], 40))
    k.add(b, "blue", lathe(pts[14:], 40))
    return k


def wrench():
    k, b = Kit(), "Wrench"
    k.add(b, "chrome", cbox(.018, .15, .009, .0035))
    k.add(b, "orange", cbox(.022, .07, .013, .005, (0, -.035, 0)))
    for y, s in ((.09, 1), (-.09, -1)):
        k.add(b, "chrome", sweep([(.019 * math.sin(a), y + s * .004 - s * .019 * math.cos(a), 0) for a in [-2.35 + 4.7 * i / 14 for i in range(15)]], rect(.011, .011, .003), up=(0, 0, 1)))
    return k


PROPS = {"prop-mug": mug, "prop-shuttle": shuttle, "prop-ball": ball, "prop-wrench": wrench}
BUILDERS = {"raygun": raygun, "jumper": jumper, "target": target, **PROPS}
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (.35, .4, .5, 1)
scene.render.film_transparent = True
scene.view_settings.view_transform = "Standard"
for loc, e, s, c in (((-.6, .3, .8), 9, .5, (1, .95, .9)), ((.7, .5, .2), 5, .3, (.6, .8, 1)), ((.1, -.8, .4), 5, .4, (1, .6, .8))):
    d = bpy.data.lights.new("l", "AREA")
    d.energy, d.size, d.color = e, s, c
    o = bpy.data.objects.new("l", d)
    o.location = loc
    o.rotation_euler = (-V(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)

for name, make in BUILDERS.items():
    for m in ("cyan", "pink", "amber", "tint"):
        next(n for n in mats[m].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Emission Strength"].default_value = 1.4
    objs = make().build(mats, 40)
    root = bpy.data.objects.new(name, None)
    scene.collection.objects.link(root)
    for (bucket, _), o in objs.items():
        o.parent = root
        if bucket == "Crystal":
            o.name = "Crystal"
            o.matrix_world = AX @ T((0, 0, .125))
    print(name, "TRIS", sum(len(p.vertices) - 2 for o in objs.values() for p in o.data.polygons))
    if ARGS[0] == "preview":
        out, size = f"{ARGS[1]}/t_{name}.png", 700
    else:
        if name in PROPS:       # no menu picture needed
            for m in ("cyan", "pink", "amber", "tint"):
                next(n for n in mats[m].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Emission Strength"].default_value = 1
            export(os.path.join(APP, name + ".usdz"), [root, *root.children])
            for o in [root, *root.children]:
                o.hide_render = True
                o.name = "done"
            continue
        folder = os.path.join(APP, f"Assets.xcassets/tool-{name}.imageset")
        os.makedirs(folder, exist_ok=True)
        with open(folder + "/Contents.json", "w") as f:
            json.dump({"images": [{"filename": f"{name}.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}, f, indent=2)
        out, size = f"{folder}/{name}.png", 512
        for m in ("cyan", "pink", "amber", "tint"):
            next(n for n in mats[m].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Emission Strength"].default_value = 1
        export(os.path.join(APP, name + ".usdz"), [root, *root.children])
    eye, look = {**{p: ((-.25, -.35, .2), (0, 0, 0)) for p in PROPS}, "raygun": ((-.62, .42, .22), (0, .075, -.01)), "jumper": ((-.62, .42, .22), (0, .02, -.03)),
                 "target": ((-.5, -1.1, .3), (0, 0, 0))}[name]
    preview(out, eye, look, {"raygun": 50, "jumper": 72, "target": 75}.get(name, 70), (size, size), 48)
    for o in [root, *root.children]:
        o.hide_render = True
        o.name = "done"
