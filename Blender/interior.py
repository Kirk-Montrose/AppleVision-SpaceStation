"""Station interior: a twelve-sided hub, a corridor and an observation window.

  Blender -b -P Blender/interior.py -- preview OUT_DIR     quick look
  Blender -b -P Blender/interior.py -- bake [quality] [atlases] [size]     bake light, write app assets
                                       e.g. bake 0.5 hub,floor,hall 2048   quick draft

Blender (x, y, z) becomes (x, z, -y) in the app, so the hub centre is (0, 1, 0)
and the corridor runs along +Y."""
import math
import numpy as np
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
random.seed(11)
scene = reset()
kit = Kit()

HUB = V((0, 1, 0))
EYE = V((0, 1, 1.5))
TAN = math.tan(math.radians(15))
WALL, FLOOR, HALL = "hub", "floor", "hall"      # the three texture atlases
WINDOWS, CONSOLES = (-60, -90, -120), (-30, 30, 60, 120)


def frame(deg, inward=0.0, u=0.0, z=0.0):
    """Local axes at a wall: x along it, y outward, z up; origin at hub centre."""
    return Matrix.Translation(HUB) @ Matrix.Rotation(-math.radians(deg), 4, "Z") @ Matrix.Translation((u, inward, z))


def bilerp(q, s, t):
    a, b, c, d = q
    return a.lerp(b, s).lerp(d.lerp(c, s), t)


def grid(bucket, mats, q, cols, rows, toward, thick=0.03, gap=0.007, bevel=0.012):
    """Splits a quad into plates; cols/rows are lists of relative sizes."""
    q = [V(p) for p in q]
    cs, rs = [0], [0]
    for c in cols:
        cs.append(cs[-1] + c / sum(cols))
    for r in rows:
        rs.append(rs[-1] + r / sum(rows))
    for i in range(len(cols)):
        for j in range(len(rows)):
            sub = [bilerp(q, cs[i], rs[j]), bilerp(q, cs[i + 1], rs[j]),
                   bilerp(q, cs[i + 1], rs[j + 1]), bilerp(q, cs[i], rs[j + 1])]
            m = mats if isinstance(mats, str) else mats[(i * 7 + j * 3 + len(cols)) % len(mats)]
            kit.add(bucket, m, panel(sub, toward, thick, bevel, gap))


def wall_quad(deg, a0, z0, a1, z1, trim=0.10, push=0.0):
    m = frame(deg)
    w0, w1 = a0 * TAN - trim, a1 * TAN - trim
    return [m @ V(p) for p in ((-w0, a0 + push, z0), (w0, a0 + push, z0), (w1, a1 + push, z1), (-w1, a1 + push, z1))]


def vent(bucket, m, w, h, slats=6):
    kit.add(bucket, "dark", cbox(w, 0.02, h, 0.006), m)
    for i in range(slats):
        z = -h / 2 + h * (i + 0.5) / slats
        kit.add(bucket, "steel", cbox(w * 0.88, 0.022, h / slats * 0.45, 0.004),
                m @ Matrix.Translation((0, -0.012, z)) @ Matrix.Rotation(0.5, 4, "X"))


def label(bucket, mat, string, size, m):
    """Lettering on a wall frame, readable from inside the room."""
    kit.add(bucket, mat, text(string, size), m @ Matrix.Rotation(math.pi / 2, 4, "X"))


# ------------------------------------------------------------- hub walls
# Smooth ivory walls that curve into the ceiling, split by glowing arches
A_MID, A_TOP, Z_MID, Z_UP, Z_TOP = 4.32, 3.2, 0.74, 2.3, 3.2
LOW = [(4.2, 0.0), (4.24, 0.12), (4.3, 0.3), (A_MID, 0.5), (A_MID, Z_MID - 0.02)]
MID = [(A_MID, Z_MID + 0.02), (A_MID, Z_UP - 0.02)]
COVE = [(A_TOP + (A_MID - A_TOP) * math.cos(f), Z_UP + 0.02 + (Z_TOP - Z_UP - 0.02) * math.sin(f)) for f in [math.pi / 2 * i / 10 for i in range(11)]]
ROOF = [(A_TOP, Z_TOP), (2.5, 3.25), (1.86, 3.27)]


def skin(deg, prof, trim=0.09, push=0.0, scale=1.0):
    m = frame(deg)
    return [[m @ V((x * (a * TAN - trim) * scale, a + push, z)) for x in (-1, 0, 1)] for a, z in prof]


for k in range(12):
    deg = ((k * 30 + 180) % 360) - 180
    here, m = V(EYE), frame(deg)
    door = deg in (0, -180, 180)
    window = deg in WINDOWS
    kit.add("glow", "void", loft(skin(deg, ([] if door else LOW) + ([] if door or window else MID) + ROOF[:0], 0, 0.06) if not door else skin(deg, ROOF, 0, 0.0), here) if not door else loft(skin(deg, [(a, z + .06) for a, z in ROOF], 0), here))
    top = [(a, z) for a, z in COVE if not door or z > 2.5]
    kit.add("glow", "void", loft(skin(deg, [(a + .05, z + .05) for a, z in top], 0), here))
    kit.add(WALL, "panel", loft(skin(deg, top), here))
    kit.add(WALL, "panel2", loft(skin(deg, ROOF), here))
    if not door:
        kit.add(WALL, "panel2", loft(skin(deg, LOW), here))
        for z in (Z_MID, Z_UP):         # light coves above and below the main wall
            kit.add("glow", "sky", cbox(2 * (A_MID * TAN - 0.1), 0.02, 0.03, 0.004, (0, A_MID + 0.012, z)), m)
    if window:
        for z in (Z_MID, Z_UP):         # keep sunlight out of the light coves
            kit.add("glow", "void", cbox(2.36, 0.03, 0.14, 0.004, (0, A_MID + 0.05, z)), m)
        w, L = A_MID * TAN - 0.02, Z_UP - Z_MID - 0.04

        def place(x, y):
            return m @ V((x, A_MID, Z_MID + 0.02 + y))
        inner = super_rect(0, L / 2, 1.9, L * 0.86, 5)
        kit.add(WALL, "panel", plate_hole(place, poly_ray([(-w, 0), (w, 0), (w, L), (-w, L)], 0, L / 2), inner, here, 0.18, 96))
        out = (m.to_3x3() @ V((0, 1, 0))).normalized()
        rim = [place(*inner(math.tau * i / 96)) for i in range(96)]
        kit.add(WALL, "orange", sweep(rim, rect(0.045, 0.04, 0.014), up=out, closed=True))
        rim2 = [place(*super_rect(0, L / 2, 1.86, L * 0.86 - 0.04, 5)(math.tau * i / 96)) + out * 0.13 for i in range(96)]
        kit.add("glow", "sky", sweep(rim2, rect(0.012, 0.02, 0.003), up=out, closed=True))
    elif not door:
        kit.add(WALL, "panel", loft(skin(deg, MID), here))
        # One large soft-edged plate per bay, floating off the wall
        q = [m @ V(p) for p in ((-0.86, A_MID, 1.66), (0.86, A_MID, 1.66), (0.86, A_MID, 2.2), (-0.86, A_MID, 2.2))]
        kit.add(WALL, "panel", panel(q, here, 0.035, 0.022, 0.0))
        kit.add(WALL, "orange", cbox(1.72, 0.03, 0.035, 0.01, (0, A_MID - 0.012, 1.6)), m)
    # Arch between this bay and the next: a rounded rib with light down its middle
    rib = Matrix.Translation(HUB) @ Matrix.Rotation(-math.radians(deg + 15), 4, "Z")
    c, side = 1 / math.cos(math.radians(15)), rib.to_3x3() @ V((1, 0, 0))
    path = [LOW[0], LOW[2], LOW[3], (A_MID, 1.4)] + COVE + [ROOF[1], (1.8, 3.28)]
    kit.add(WALL, "arch", sweep([rib @ V((0, a * c - 0.05, z)) for a, z in path], [(y, x) for x, y in rect(0.24, 0.17, 0.05)], up=side))
    kit.add("glow", "sky", sweep([rib @ V((0, a * c - 0.137, z - 0.0)) for a, z in path[1:-2]], [(y, x) for x, y in rect(0.03, 0.016, 0.004)], up=side))
    kit.add(WALL, "orange", cbox(0.29, 0.26, 0.13, 0.03), rib @ Matrix.Translation((0, 4.2 * c - 0.05, 0.065)))

for deg, name in ((-30, "NAVIGATION"), (30, "OPERATIONS"), (60, "ENGINEERING"), (120, "SCIENCE"), (90, "ARBORETUM")):
    label(WALL, "ink", name, 0.085, frame(deg, A_MID - 0.037, -0.52, 2.13))

# Ceiling lamp ring and skylight
at = Matrix.Translation(HUB)
kit.add(WALL, "steel", lathe([(1.86, 3.30), (1.86, 3.22), (1.78, 3.18), (1.74, 3.24)], 72, flip=False), at)
kit.add("glow", "lamp", lathe([(1.74, 3.235), (1.5, 3.235)], 72), at)
kit.add(WALL, "steel", lathe([(1.5, 3.24), (1.46, 3.16), (1.3, 3.13), (1.22, 3.2), (1.22, 3.5)], 72), at)
for a in (0, 60, 120):
    r = Matrix.Rotation(math.radians(a), 4, "Z")
    kit.add(WALL, "dark", cbox(2.44, 0.06, 0.09, 0.02), at @ Matrix.Translation((0, 0, 3.4)) @ r)
kit.add(WALL, "orange", torus(1.24, 0.03, 72, 10), at @ Matrix.Translation((0, 0, 3.17)))

# ------------------------------------------------------------- floor
up_pt = V((0, 1, 5))
kit.add("glow", "void", ([(HUB.x + 4.5 * math.cos(math.tau * i / 48), HUB.y + 4.5 * math.sin(math.tau * i / 48), -0.035) for i in range(48)], [tuple(range(48))]))
for k in range(12):
    deg = k * 30
    for a0, a1, cols, mats in ((0.98, 2.3, [1], ["deck2"]), (2.36, 4.2, [1], ["deck"])):
        w0, w1 = a0 * TAN - 0.002, a1 * TAN - 0.002
        m = frame(deg)
        q = [m @ V(p) for p in ((-w0, a0, -0.03), (w0, a0, -0.03), (w1, a1, -0.03), (-w1, a1, -0.03))]
        grid(FLOOR, mats, q, cols, [1], up_pt, thick=0.03, gap=0.0015, bevel=0.003)
kit.add("glow", "cyan", lathe([(2.42, .001), (2.40, .001)], 96), at)

# Holo table
prof = [(0.62, 0), (0.62, 0.05), (0.5, 0.09), (0.36, 0.2), (0.32, 0.5), (0.4, 0.68), (0.66, 0.78), (0.74, 0.8), (0.76, 0.84), (0.75, 0.89), (0.71, 0.905), (0.66, 0.9)]
kit.add(FLOOR, "panel", lathe(prof[:7], 64), at)
kit.add(FLOOR, "steel", lathe(prof[6:], 64), at)
kit.add("glow", "cyan", lathe([(0.66, 0.9), (0.63, 0.9)], 64), at)
kit.add(FLOOR, "dark", lathe([(0.63, 0.9), (0.6, 0.885), (0, 0.885)], 64), at)
for r in (0.2, 0.4):
    kit.add("glow", "cyan", lathe([(r, 0.888), (r - 0.006, 0.888)], 64), at)
kit.add("glow", "cyan", lathe([(0.51, 0.07), (0.505, 0.1)], 64), at)
for i in range(8):
    r = at @ Matrix.Rotation(math.tau * i / 8, 4, "Z")
    kit.add(FLOOR, "orange", cbox(0.05, 0.05, 0.3, 0.015), r @ Matrix.Translation((0.36, 0, 0.36)))
    kit.add("glow", "amber" if i % 2 else "cyan", cbox(0.02, 0.09, 0.012, 0.003), r @ Matrix.Translation((0.762, 0, 0.845)))

# ------------------------------------------------------------- furniture
DESK = [(3.42, 0), (3.42, 0.08), (3.62, 0.14), (3.66, 0.6), (3.2, 0.7), (3.18, 0.74), (3.2, 0.77), (3.46, 0.79), (3.8, 0.95), (4.16, 0.95), (4.16, 0)]


def screen(n, m, w, h):
    q = [m @ V(p) for p in ((-w / 2, 0, -h / 2), (w / 2, 0, -h / 2), (w / 2, 0, h / 2), (-w / 2, 0, h / 2))]
    kit.add(f"Screen{n}", "screen", (q, [(0, 1, 2, 3)]), uvs=[(0, 0), (1, 0), (1, 1), (0, 1)])


for n, deg in enumerate(CONSOLES):
    m = frame(deg)
    kit.add(FLOOR, "panel", extrude(DESK, 1.62), m)
    for s in (-1, 1):
        kit.add(FLOOR, "orange", extrude([(3.12, 0.66), (3.12, 0.83), (3.44, 0.85), (3.8, 1.02), (4.14, 1.02), (4.14, 0.0), (3.4, 0.0), (3.52, 0.6)], 0.05), m @ Matrix.Translation((s * 0.84, 0, 0)))
    kit.add("glow", "cyan", cbox(1.5, 0.012, 0.012, 0.003), m @ Matrix.Translation((0, 3.63, 0.62)))
    # Main monitor and two angled wings
    for i, (u, y, turn, w) in enumerate(((0, 4.02, 0, 0.84), (-0.7, 3.9, 0.45, 0.5), (0.7, 3.9, -0.45, 0.5))):
        mm = m @ Matrix.Translation((u, y, 1.34)) @ Matrix.Rotation(turn, 4, "Z") @ Matrix.Rotation(-0.12, 4, "X")
        kit.add(FLOOR, "dark", cbox(w + 0.06, 0.05, 0.56, 0.018), mm)
        kit.add(FLOOR, "steel", cbox(0.1, 0.08, 0.3, 0.02), mm @ Matrix.Translation((0, 0.05, -0.28)))
        screen((n + i) % 3, mm @ Matrix.Translation((0, -0.0265, 0)), w, 0.5)
    # Sloped key deck
    tilt = math.atan2(0.16, 0.34)
    deck = m @ Matrix.Translation((0, 3.63, 0.874)) @ Matrix.Rotation(tilt, 4, "X")
    kit.add(FLOOR, "dark", cbox(1.56, 0.34, 0.016, 0.006), deck @ Matrix.Translation((0, 0, 0.004)))
    screen(3, deck @ Matrix.Translation((0, 0, 0.0128)) @ Matrix.Rotation(-math.pi / 2, 4, "X"), 1.5, 0.3)

# Pilot chairs at the two side consoles
for deg in (60, 120):
    m = frame(deg, 2.86) @ Matrix.Rotation(0.25 if deg == 60 else -0.3, 4, "Z")
    kit.add(FLOOR, "steel", lathe([(0.27, 0), (0.27, 0.025), (0.08, 0.05), (0.045, 0.09), (0.045, 0.4)], 32), m)
    kit.add(FLOOR, "panel", cbox(0.52, 0.5, 0.07, 0.03, (0, 0, 0.42)), m)
    kit.add(FLOOR, "fabric", cbox(0.46, 0.46, 0.1, 0.045, (0, 0.01, 0.49)), m)
    back = m @ Matrix.Translation((0, -0.24, 0.8)) @ Matrix.Rotation(0.16, 4, "X")
    kit.add(FLOOR, "panel", cbox(0.5, 0.06, 0.66, 0.03, (0, -0.04, 0)), back)
    for z, h in ((-0.17, 0.28), (0.13, 0.28)):
        kit.add(FLOOR, "fabric", cbox(0.42, 0.09, h, 0.042, (0, 0.02, z)), back)
    kit.add(FLOOR, "fabric", cbox(0.26, 0.08, 0.15, 0.036, (0, 0.03, 0.4)), back)
    for s in (-1, 1):
        kit.add(FLOOR, "dark", cbox(0.06, 0.32, 0.04, 0.018, (s * 0.29, 0.02, 0.68)), m)
        kit.add(FLOOR, "steel", cbox(0.03, 0.05, 0.24, 0.01, (s * 0.29, -0.08, 0.55)), m)

# Lounge benches under the outer windows; the stock display stands in the middle bay
for deg in (-60, -120):
    m = frame(deg)
    kit.add(FLOOR, "panel", cbox(1.86, 0.62, 0.3, 0.04, (0, 3.86, 0.22)), m)
    kit.add("glow", "warm", cbox(1.7, 0.02, 0.02, 0.005), m @ Matrix.Translation((0, 3.57, 0.055)))
    for i in range(3):
        kit.add(FLOOR, "fabric", cbox(0.59, 0.56, 0.13, 0.05, ((i - 1) * 0.6, 3.84, 0.43)), m)
        kit.add(FLOOR, "fabric", cbox(0.59, 0.13, 0.36, 0.055, ((i - 1) * 0.6, 4.1, 0.66)), m)
m = frame(-120)
kit.add(FLOOR, "teal", cbox(0.38, 0.14, 0.36, 0.065), m @ Matrix.Translation((0.62, 3.93, 0.66)) @ Matrix.Rotation(-0.35, 4, "X") @ Matrix.Rotation(0.15, 4, "Y"))
kit.add(FLOOR, "teal", cbox(0.36, 0.14, 0.34, 0.065), frame(-60) @ Matrix.Translation((-0.6, 3.92, 0.65)) @ Matrix.Rotation(-0.4, 4, "X"))

# Garden wall
m = frame(90)
for s in (-1, 1):
    kit.add(FLOOR, "steel", cbox(0.05, 0.42, 1.95, 0.015, (s * 0.98, 4.08, 1.0)), m)
for z in (0.42, 1.0, 1.58):
    kit.add(FLOOR, "panel", cbox(1.9, 0.36, 0.15, 0.03, (0, 4.05, z)), m)
    kit.add(FLOOR, "soil", cbox(1.8, 0.27, 0.02, 0.006, (0, 4.05, z + 0.075)), m)
    kit.add("glow", "grow", cbox(1.7, 0.05, 0.015, 0.004, (0, 4.02, z + 0.49)), m)
    kit.add(FLOOR, "dark", cbox(1.9, 0.2, 0.04, 0.012, (0, 4.05, z + 0.52)), m)
    for i in range(13):
        u, y = -0.8 + i * 0.133 + random.uniform(-.03, .03), 4.05 + random.uniform(-.07, .07)
        kind = "leaf" if random.random() < 0.65 else "leaf2"
        for j in range(random.randrange(8, 13)):
            a, lean = random.uniform(0, math.tau), random.uniform(0.25, 1.1)
            L, w = random.uniform(0.13, 0.27), random.uniform(0.018, 0.034)
            vs, fs = [], []
            for t in range(5):
                f = t / 4
                r, h = L * math.sin(lean) * f, L * (math.cos(lean) * f - 0.35 * lean * f * f)
                ww = w * math.sin(math.pi * (0.12 + 0.86 * f))
                vs += [(r, -ww, h), (r, 0, h - ww * 0.4), (r, ww, h)]
            for t in range(4):
                for e in (0, 1):
                    q = (t * 3 + e, t * 3 + 3 + e, t * 3 + 4 + e, t * 3 + 1 + e)
                    fs += [q]
            nv = len(vs)
            vs += [(x, y2, zz - 0.0015) for x, y2, zz in vs]
            fs += [tuple(i2 + nv for i2 in q[::-1]) for q in fs]
            kit.add(FLOOR, kind, (vs, fs), m @ Matrix.Translation((u, y, z + 0.08)) @ Matrix.Rotation(a, 4, "Z"))

# Crates and tanks either side of the airlock
def crate(m, w, d, h, mat):
    kit.add(FLOOR, mat, cbox(w, d, h, 0.03, (0, 0, h / 2)), m)
    for s in (-1, 1):
        for y in (-1, 1):
            kit.add(FLOOR, "dark", cbox(0.07, 0.07, h + 0.02, 0.018, (s * (w / 2 - 0.02), y * (d / 2 - 0.02), h / 2)), m)
        kit.add(FLOOR, "steel", cbox(0.05, d + 0.015, h * 0.98, 0.01, (s * w * 0.2, 0, h / 2)), m)
    kit.add(FLOOR, "dark", cbox(w * 0.3, 0.03, 0.05, 0.012, (0, -d / 2 - 0.012, h * 0.62)), m)
    kit.add(FLOOR, "dark", cbox(w * 0.3, 0.03, 0.05, 0.012, (0, d / 2 + 0.012, h * 0.62)), m)


m = frame(150)
crate(m @ Matrix.Translation((-0.42, 3.72, 0)), 0.78, 0.66, 0.6, "orange")
crate(m @ Matrix.Translation((-0.38, 3.76, 0.61)) @ Matrix.Rotation(0.2, 4, "Z"), 0.6, 0.5, 0.42, "panel")
crate(m @ Matrix.Translation((0.46, 3.66, 0)) @ Matrix.Rotation(-0.12, 4, "Z"), 0.66, 0.6, 0.46, "teal")
m = frame(-150)
for i, mat in enumerate(("panel", "orange", "panel")):
    t = m @ Matrix.Translation(((i - 1) * 0.6, 3.8, 0))
    kit.add(FLOOR, mat, lathe([(0.2, 0.05), (0.25, 0.1), (0.25, 1.05), (0.2, 1.2), (0.1, 1.27), (0.07, 1.27)], 32), t)
    for z in (0.22, 0.9):
        kit.add(FLOOR, "steel", lathe([(0.25, z - 0.03), (0.262, z - 0.03), (0.262, z + 0.03), (0.25, z + 0.03)], 32), t)
    kit.add(FLOOR, "steel", lathe([(0.07, 1.25), (0.07, 1.34), (0.04, 1.36), (0.0, 1.36)], 20), t)
    kit.add(FLOOR, "dark", lathe([(0.27, 0), (0.27, 0.06), (0.2, 0.07)], 32), t)
    kit.add("Blink%d" % i, "green", cbox(0.05, 0.02, 0.05, 0.008), t @ Matrix.Translation((0, -0.255, 0.7)))
    kit.add(FLOOR, "dark", tube([t @ V(p) for p in ((0, 0, 1.33), (0, 0.05, 1.5), (0, 0.25, 1.62), (0, 0.5, 1.66))], 0.022, 8))

# ------------------------------------------------------------- airlock
m = frame(180)
c = (0, 1.27)
rect_out = poly_ray([(-1.12, 0), (1.12, 0), (1.12, 2.5), (-1.12, 2.5)], *c)
kit.add(WALL, "panel2", plate_hole(lambda x, z: m @ V((x, 4.0, z)), rect_out, lambda a: (1.02 * math.cos(a), c[1] + 1.02 * math.sin(a)), EYE, 0.25))
ring = m @ Matrix.Translation((0, 4.0, c[1])) @ Matrix.Rotation(math.pi / 2, 4, "X")      # +Z faces the room
for i in range(32):
    kit.add(WALL, "yellow" if i % 2 else "ink", lathe([(1.13, 0.0), (1.13, 0.03), (1.10, 0.045), (1.04, 0.045), (1.02, 0.02)], 3, math.tau * i / 32, math.tau * (i + 1) / 32), ring)
door = ring @ Matrix.Translation((0, 0, -0.2))
kit.add(WALL, "steel", lathe([(1.02, 0), (0.97, 0.05), (0.9, 0.05), (0.88, 0.02)], 72), door)
kit.add(WALL, "panel", lathe([(0.88, 0.02), (0.86, 0.07), (0.62, 0.1), (0.6, 0.075), (0.56, 0.075), (0.54, 0.1), (0.36, 0.12), (0.34, 0.09), (0.28, 0.09)], 72), door)
kit.add(WALL, "dark", lathe([(0.28, 0.09), (0.26, 0.05), (0, 0.05)], 48), door)
for i in range(8):
    r = door @ Matrix.Rotation(math.tau * (i + .5) / 8, 4, "Z")
    kit.add(WALL, "orange", cbox(0.26, 0.09, 0.06, 0.018, (0.78, 0, 0.09)), r)
    kit.add(WALL, "steel", cbox(0.12, 0.13, 0.07, 0.018, (0.92, 0, 0.09)), r)
    kit.add("glow", "cyan", cbox(0.03, 0.12, 0.012, 0.003, (0.58, 0, 0.082)), r)
wheel = Matrix.Identity(4)
kit.add("SpinWheel", "red_paint", torus(0.2, 0.024, 40, 10), wheel)
for i in range(3):
    kit.add("SpinWheel", "red_paint", cbox(0.4, 0.03, 0.025, 0.008), Matrix.Rotation(math.pi * i / 3, 4, "Z"))
kit.add("SpinWheel", "red_paint", lathe([(0.055, -0.08), (0.055, 0.02), (0.03, 0.035), (0, 0.035)], 24), wheel)
label("glow", "amber", "AIRLOCK 01", 0.2, m @ Matrix.Translation((0, 3.86, 2.62)) @ Matrix.Rotation(0.75, 4, "X"))

# ------------------------------------------------------------- corridor
def arch_point(a):
    c, s_ = math.cos(a), math.sin(a)
    return (1.12 * math.copysign(abs(c) ** 0.62, c), 1.2 + 1.25 * math.copysign(abs(s_) ** 0.62, s_))


SEC = [arch_point(-0.95 + (math.pi + 1.9) * i / 32) for i in range(33)]
SEC[0], SEC[-1] = (0.8, 0.0), (-0.8, 0.0)
OCT = SEC          # the tunnel outline, floor edge to floor edge
Y0, Y1, BAYS = 4.95, 13.2, 5
bay = (Y1 - Y0) / BAYS
for b in range(BAYS + 1):
    y = min(Y0 + b * bay, Y1 - 0.08)
    ringpts = [(x * 0.985, y, 1.21 + (z - 1.21) * 0.985) for x, z in OCT]
    kit.add(HALL, "arch", sweep(ringpts, rect(0.16, 0.24, 0.05), up=(0, 1, 0), closed=True))
    kit.add("glow", "sky", sweep([(x * 0.905, y, 1.2 + (z - 1.2) * 0.915) for x, z in SEC[2:-2]], rect(0.014, 0.03, 0.004), up=(0, 1, 0)))
for b in range(BAYS):
    ya, yb = Y0 + b * bay + 0.11, Y0 + (b + 1) * bay - 0.11
    axis = V((0, (ya + yb) / 2, 1.2))
    for part, mat in ((SEC[0:9], "panel2"), (SEC[9:15], "panel"), (SEC[14:19], "panel2"), (SEC[18:24], "panel"), (SEC[24:33], "panel2")):
        kit.add(HALL, mat, loft([[V((x, y_, z)) for y_ in (ya - .02, axis.y, yb + .02)] for x, z in part], axis))
        kit.add("glow", "void", loft([[V((x * 1.05, y_, 1.2 + (z - 1.2) * 1.04)) for y_ in (ya - .1, yb + .1)] for x, z in part], axis))
    grid(HALL, "deck", [V((-.8, ya - .03, -.03)), V((.8, ya - .03, -.03)), V((.8, yb + .03, -.03)), V((-.8, yb + .03, -.03))], [1], [1], axis, 0.03, 0.0015, 0.003)
    kit.add("glow", "lamp", cbox(0.5, bay * 0.62, 0.02, 0.006, (0, (ya + yb) / 2, 2.435)))
    for s in (-1, 1):
        x, z = SEC[8] if s > 0 else SEC[24]
        kit.add("glow", "sky", cbox(0.02, yb - ya, 0.03, 0.004, (x * 0.995, (ya + yb) / 2, z + 0.02)))
        kit.add("glow", "sky", cbox(0.02, yb - ya, 0.008, 0.002, (s * 0.775, (ya + yb) / 2, 0.004)))
        if b == 0:
            kit.add(HALL, "orange", tube([(s * 1.03, Y0, .92), (s * 1.03, Y1, .92)], 0.022, 10))
# Outer sleeve: only there to stop sunlight leaking through seams in the bake
for e in range(len(OCT)):
    (x0, z0), (x1, z1) = [(x * 1.16, 1.2 + (z - 1.2) * 1.14) for x, z in (OCT[e], OCT[(e + 1) % len(OCT)])]
    kit.add("Block", "dark", ([(x0, 5.35, z0), (x0, Y1, z0), (x1, Y1, z1), (x1, 5.35, z1)], [(0, 1, 2, 3)]))
# Portal from the hub
portal = [(x * 1.06, 4.74, 1.21 + (z - 1.21) * 1.04) for x, z in OCT]
kit.add(WALL, "orange", sweep(portal, rect(0.1, 0.34, 0.03), up=(0, 1, 0), closed=True))
# White collar and wall plate, so nothing shows around the corridor mouth
kit.add(WALL, "panel", sweep([(x, 5.1, z) for x, _, z in portal], rect(0.1, 0.5, 0.02), up=(0, 1, 0), closed=True))
fd = frame(0)
kit.add(WALL, "panel2", plate_hole(lambda x, y: fd @ V((x, 4.26, y)), poly_ray([(-1.2, 0), (1.2, 0), (1.2, 2.62), (-1.2, 2.62)], 0, 1.2),
                                   poly_ray([(x, z) for x, _, z in portal], 0, 1.2), V(EYE), 0.05, 96))
label("glow", "cyan", "OBSERVATION", 0.13, frame(0) @ Matrix.Translation((0, 3.86, 2.76)) @ Matrix.Rotation(0.6, 4, "X"))
# End wall and the big window
hole = lambda a: (0.96 * math.cos(a), 1.26 + 0.96 * math.sin(a))  # noqa: E731
kit.add(HALL, "panel2", plate_hole(lambda x, z: V((x, Y1 - 0.02, z)), poly_ray(OCT, 0, 1.26), hole, V((0, 5, 1.2)), 0.2))
end = Matrix.Translation((0, Y1 - 0.03, 1.26)) @ Matrix.Rotation(math.pi / 2, 4, "X")
# Trim that sits on the wall: anything sunk into it bakes black and bleeds
kit.add(HALL, "orange", lathe([(1.04, -.01), (1.04, .025), (1.025, .04), (.975, .04), (.958, .025), (.958, -.01)], 96), end)
kit.add(HALL, "steel", lathe([(.958, -.10), (.93, -.10), (.92, -.11), (.92, -.15)], 96), end)
for i in range(16):
    kit.add(HALL, "steel", lathe([(0.022, 0), (0.022, 0.03), (0.012, 0.036), (0, 0.036)], 6), end @ Matrix.Rotation(math.tau * i / 16, 4, "Z") @ Matrix.Translation((1.0, 0, 0.04)))

# ------------------------------------------------------------- build
mats = {
    "panel": paint("panel", (.84, .81, .74), .03, 0, crease=.12),
    "panel2": paint("panel2", (.70, .70, .69), .03, 0, crease=.12),
    "arch": paint("arch", (.88, .87, .84), .02, 0, crease=.12),
    "steel": paint("steel", (.55, .57, .60), .05, .1, .2),
    "dark": paint("dark", (.045, .05, .06), .2, .3, .4),
    "deck": paint("deck", (.055, .105, .23), .05, .05, crease=.2),
    "deck2": paint("deck2", (.085, .15, .30), .05, .05, crease=.2),
    "orange": paint("orange", (.36, .17, .07), .10, .1, crease=.2),
    "teal": paint("teal", (.05, .22, .34), .08, .1),
    "yellow": paint("yellow", (.85, .52, .03), .05, .4, .6),
    "red_paint": paint("red_paint", (.62, .05, .03), .05, .3, .7),
    "copper": paint("copper", (.55, .25, .12), .05, .4, .3),
    "fabric": paint("fabric", (.42, .25, .13), .05, .05, scale=2, crease=.3),
    "soil": paint("soil", (.05, .03, .02), .3, .5),
    "leaf": paint("leaf", (.09, .30, .05), .35, .2),
    "leaf2": paint("leaf2", (.25, .42, .07), .35, .2),
    "ink": paint("ink", (.025, .028, .035), 0, 0),
    "key": paint("key", (.5, .52, .55), .1, .1),
    "void": plain("void", (.01, .011, .013), 1),      # what shows in the gaps between plates
    "lamp": glow("lamp", (1, .93, .82), 9), "warm": glow("warm", (1, .72, .42), 9),
    "sky": glow("sky", (.72, .87, 1), 5), "cyan": glow("cyan", (.12, .75, 1), 7), "amber": glow("amber", (1, .42, .06), 6),
    "green": glow("green", (.15, 1, .35), 5), "red": glow("red", (1, .08, .05), 5),
    "grow": glow("grow", (1, .62, .85), 14), "screen": glow("screen", (.1, .5, .8), 1.6),
}
objs = kit.build(mats)
wheel_obj = objs[("SpinWheel", "red_paint")]
wheel_obj.matrix_world = door @ Matrix.Translation((0, 0, 0.2))

world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.004, 0.006, 0.012, 1)


def light(kind, name, loc, toward, energy, color, **kw):
    d = bpy.data.lights.new(name, kind)
    d.energy, d.color = energy, color
    for k_, v_ in kw.items():
        setattr(d, k_, v_)
    o = bpy.data.objects.new(name, d)
    o.location = loc
    o.rotation_euler = (V(toward) - V(loc)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(o)


light("SUN", "Sun", (-10, 1.5, 6.2), (0, 0.4, 0), 9, (1, .9, .76), angle=0.012)
light("AREA", "EarthGlow", (-9, 2, -1), (0, 1, 1.5), 260, (.35, .6, 1), size=6)
light("AREA", "Sky", (0, 1, 3.6), (0, 1, 0), 30, (.6, .75, 1), size=2)
light("AREA", "End", (0, 15, 1.4), (0, 9, 1), 70, (.45, .65, 1), size=2.5)
print("TRIS", sum(len(p.vertices) - 2 for o in objs.values() for p in o.data.polygons), "OBJECTS", len(objs))

if ARGS[0] == "preview":
    out = ARGS[1]
    mats["screen"].node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = .5
    preview(out + "/i_fwd.png", (0, 0.05, 1.55), (0.1, 6, 1.25), 17)
    preview(out + "/i_left.png", (1.2, 0.2, 1.55), (-4, 1.2, 1.3), 17)
    preview(out + "/i_right.png", (-1.2, 0.4, 1.55), (4, 1.2, 1.2), 17)
    if len(ARGS) > 2:
        sys.exit()
    preview(out + "/i_back.png", (0, 2.6, 1.6), (0, -4, 1.3), 17)
    preview(out + "/i_hall.png", (0, 6.2, 1.55), (0, 13, 1.3), 17)
else:
    quality = float(ARGS[1]) if len(ARGS) > 1 else 1.0
    size = int(ARGS[3]) if len(ARGS) > 3 else 4096

    def checked(run, what, most):
        """Metal passes sometimes come back wildly overexposed, or full of static
        when another program shares the GPU (BAKE_CPU=1 avoids it altogether). Paint can't
        reflect more than all the light, so that's easy to spot: try again,
        then fall back to the slower but dependable CPU."""
        for device in ("CPU",) if os.environ.get("BAKE_CPU") else ("GPU", "GPU", "CPU"):
            scene.cycles.device = device
            a = run()
            used = a.sum(2)
            level = float(np.percentile(a.max(2)[used > 0], 90)) if (used > 0).any() else 0
            noise = static(denoise(a)) if what == "light" else 0
            print("CHECK", what, device, "p90", round(level, 3), "static", round(noise, 4), flush=True)
            if 0 < level < most and (noise < .012 or device == "CPU"):
                scene.cycles.device = "GPU"
                return a
        sys.exit(f"The {what} pass is unusable even on the CPU")

    for bucket in (ARGS[2].split(",") if len(ARGS) > 2 else (WALL, FLOOR, HALL)):
        group = [o for (b_, _), o in objs.items() if b_ == bucket]
        unwrap(group, .0015)     # 6 px apart at 4096, so neighbours don't bleed
        print("UNWRAPPED", bucket, flush=True)
        if quality == 0:        # just report how well the atlas packs
            continue
        color = checked(lambda: bake(group, size, "DIFFUSE", 8, {"COLOR"}, 6), "colour", 1.0)
        lit = denoise(checked(lambda: bake(group, size // 2, "DIFFUSE", int(128 * quality), {"DIRECT", "INDIRECT"}, 6), "light", 6.0))
        out = srgb(filmic(color * upscale(lit, 2), 0.85))
        folder = os.path.join(APP, f"Assets.xcassets/bake-{bucket}.imageset")
        os.makedirs(folder, exist_ok=True)
        with open(folder + "/Contents.json", "w") as f:
            f.write('{"images":[{"filename":"%s.jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}}' % bucket)
        save_jpeg(out, f"{folder}/{bucket}.jpg", 91)
        print("BAKED", bucket, "coverage", float((color.sum(2) > 0).mean()), "lit", float(lit.mean()), flush=True)

    if quality == 0:
        sys.exit()

    # What the room looks like from the middle, for live reflections
    folder = os.path.join(APP, "Assets.xcassets/bake-env.imageset")
    os.makedirs(folder, exist_ok=True)
    with open(folder + "/Contents.json", "w") as f:
        f.write('{"images":[{"filename":"env.jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}}')
    cam = bpy.data.objects.new("Env", bpy.data.cameras.new("Env"))
    scene.collection.objects.link(cam)
    cam.data.type, cam.data.panorama_type = "PANO", "EQUIRECTANGULAR"
    cam.location, cam.rotation_euler = (0, 0.2, 1.5), (math.pi / 2, 0, 0)
    scene.camera = cam
    scene.render.resolution_x, scene.render.resolution_y = 1024, 512
    scene.cycles.samples, scene.cycles.use_denoising = 96, True
    scene.render.image_settings.file_format = "JPEG"
    scene.render.filepath = folder + "/env.jpg"
    bpy.ops.render.render(write_still=True)

    # The app supplies the materials by name, so export bare geometry
    bare = plain("bare", (.5, .5, .5))
    root = bpy.data.objects.new("Interior", None)
    scene.collection.objects.link(root)
    ship = [o for (b_, _), o in objs.items() if b_ != "Block"]
    for o in ship:
        keep = o.matrix_world.copy()
        o.parent = root
        o.matrix_world = keep
        o.material_slots[0].material = bare
    export(os.path.join(APP, "interior.usdz"), [root, *ship])
    print("EXPORTED", os.path.getsize(os.path.join(APP, "interior.usdz")))
