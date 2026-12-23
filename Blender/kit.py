"""Small modelling kit shared by the asset scripts: chamfered parts that are
collected per material, procedural paint, UV packing, baking and USDZ export."""
import math
import random
import time

import bpy
import numpy as np
from mathutils import Matrix, Vector

V = Vector
IDENT = Matrix.Identity(4)


def reset(gpu=True):
    """Empty scene. gpu=False where Metal was seen returning garbage (exterior)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    p = bpy.context.preferences.addons["cycles"].preferences
    p.compute_device_type = "METAL"
    p.get_devices()
    for d in p.devices:
        d.use = d.type == "METAL"
    s.cycles.device = "GPU" if gpu else "CPU"
    s.view_settings.view_transform = "AgX"
    return s


# ------------------------------------------------------------- collecting
class Kit:
    """Collects pieces into buckets: one mesh per (bucket, material)."""

    def __init__(self):
        self.parts = {}

    def add(self, bucket, mat, piece, m=IDENT, uvs=None):
        verts, faces = piece
        b = self.parts.setdefault((bucket, mat), {"v": [], "f": [], "r": [], "uv": []})
        base = len(b["v"])
        b["v"] += [m @ V(v) for v in verts]
        b["f"] += [tuple(base + i for i in f) for f in faces]
        b["r"] += [random.random()] * len(faces)
        b["uv"] += uvs or [(0, 0)] * sum(len(f) for f in faces)

    def build(self, mats, smooth=35, parents=None):
        out = {}
        for (bucket, mat), b in self.parts.items():
            name = f"{bucket}_{mat}"
            me = bpy.data.meshes.new(name)
            me.from_pydata(b["v"], [], b["f"])
            a = me.attributes.new("rnd", "FLOAT", "FACE")
            a.data.foreach_set("value", b["r"])
            uv = me.uv_layers.new(name="UVMap")
            uv.data.foreach_set("uv", np.array(b["uv"], dtype=np.float32).ravel())
            me.materials.append(mats[mat])
            me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
            me.set_sharp_from_angle(angle=math.radians(60 if mat == "fabric" else smooth))
            o = bpy.data.objects.new(name, me)
            bpy.context.scene.collection.objects.link(o)
            if parents and bucket in parents:
                o.parent = parents[bucket]
            out[(bucket, mat)] = o
        return out


# ------------------------------------------------------------- pieces
def cbox(sx, sy, sz, b=0.01, at=(0, 0, 0)):
    """Box with chamfered edges."""
    h = V((sx / 2, sy / 2, sz / 2))
    b = min(b, min(h) * 0.98)
    verts, idx = [], {}
    signs = [(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    for s in signs:
        for a in range(3):
            p = [s[i] * (h[i] if i == a else h[i] - b) + at[i] for i in range(3)]
            idx[s, a] = len(verts)
            verts.append(p)
    faces = []
    c = V(at)

    def out(f):
        p = [V(verts[i]) for i in f]
        n = (p[1] - p[0]).cross(p[2] - p[0])
        faces.append(f if n.dot(sum(p, V((0, 0, 0))) / len(p) - c) > 0 else f[::-1])

    for a in range(3):
        o1, o2 = [i for i in range(3) if i != a]
        for sa in (-1, 1):
            def corner(s1, s2):
                s = [0, 0, 0]
                s[a], s[o1], s[o2] = sa, s1, s2
                return idx[tuple(s), a]
            out([corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1)])
        for s1 in (-1, 1):
            for s2 in (-1, 1):
                def edge(t, ax):
                    s = [0, 0, 0]
                    s[a], s[o1], s[o2] = t, s1, s2
                    return idx[tuple(s), ax]
                out([edge(-1, o1), edge(1, o1), edge(1, o2), edge(-1, o2)])
    for s in signs:
        out([idx[s, 0], idx[s, 1], idx[s, 2]])
    return verts, faces


def panel(quad, toward, thick=0.03, bevel=0.012, gap=0.008):
    """Raised plate on a quad, facing `toward`. Only visible faces are made."""
    q = [V(p) for p in quad]
    c = sum(q, V((0, 0, 0))) / 4
    n = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
    if n.dot(V(toward) - c) < 0:
        q.reverse()
        n = -n

    def ring(inset, lift):
        r = []
        for i in range(4):
            e1 = (q[(i + 1) % 4] - q[i]).normalized()
            e2 = (q[i - 1] - q[i]).normalized()
            r.append(q[i] + (e1 + e2) * inset + n * lift)
        return r

    rings = [ring(gap, 0), ring(gap + 0.002, thick - bevel * 0.6), ring(gap + bevel, thick)]
    verts = [p for r in rings for p in r]
    faces = [(k * 4 + i, k * 4 + (i + 1) % 4, k * 4 + 4 + (i + 1) % 4, k * 4 + 4 + i)
             for k in range(2) for i in range(4)]
    faces.append((8, 9, 10, 11))
    return verts, faces


def quad(q, toward):
    q = [V(p) for p in q]
    n = (q[1] - q[0]).cross(q[3] - q[0])
    if n.dot(V(toward) - sum(q, V((0, 0, 0))) / 4) < 0:
        q.reverse()
    return q, [(0, 1, 2, 3)]


def loft(rows, toward):
    """Smooth skin through rows of points, facing `toward`."""
    k = len(rows[0])
    verts = [V(p) for r in rows for p in r]
    faces = [(i * k + j, i * k + j + 1, i * k + k + j + 1, i * k + k + j) for i in range(len(rows) - 1) for j in range(k - 1)]
    f = faces[len(faces) // 2]
    n = (verts[f[1]] - verts[f[0]]).cross(verts[f[2]] - verts[f[0]])
    if n.dot(V(toward) - verts[f[0]]) < 0:
        faces = [f[::-1] for f in faces]
    return verts, faces


def lathe(profile, n=48, a0=0.0, a1=math.tau, flip=False):
    """Spin (r, z) points around Z. Going up the profile faces outward."""
    closed = abs(a1 - a0 - math.tau) < 1e-6
    cols = n if closed else n + 1
    verts, faces = [], []
    for i in range(cols):
        a = a0 + (a1 - a0) * i / n
        verts += [(r * math.cos(a), r * math.sin(a), z) for r, z in profile]
    k = len(profile)
    for i in range(n):
        j = (i + 1) % cols
        for p in range(k - 1):
            f = [i * k + p, j * k + p, j * k + p + 1, i * k + p + 1]
            if profile[p][0] < 1e-6:
                f = [f[0], f[2], f[3]]
            elif profile[p + 1][0] < 1e-6:
                f = f[:3]
            faces.append(tuple(f[::-1] if flip else f))
    return verts, faces


def sweep(points, section, up=None, closed=False):
    """Drag a 2D section (side, up) along a path. `up` fixes the frame."""
    pts = [V(p) for p in points]
    n, k = len(pts), len(section)
    verts, faces, last = [], [], None
    for i, p in enumerate(pts):
        a = pts[i - 1] if (i or closed) else p
        b = pts[(i + 1) % n] if (i < n - 1 or closed) else p
        t = (b - a).normalized()
        d1 = (p - a).normalized() if (p - a).length > 0 else t
        ref = V(up) if up is not None else (last or (V((0, 0, 1)) if abs(t.z) < 0.9 else V((1, 0, 0))))
        side = t.cross(ref).normalized()
        u = side.cross(t).normalized()
        last = u
        mitre = 1 / max(d1.dot(t), 0.5)
        verts += [p + side * x + u * (y * mitre) for x, y in section]
    for i in range(n if closed else n - 1):
        j = (i + 1) % n
        for s in range(k):
            w = (s + 1) % k
            faces.append((i * k + s, i * k + w, j * k + w, j * k + s))
    if not closed:
        faces += [tuple(range(k))[::-1], tuple((n - 1) * k + s for s in range(k))]
    # Orient outward by checking the first side face
    f = faces[0]
    nrm = (verts[f[1]] - verts[f[0]]).cross(verts[f[2]] - verts[f[0]])
    mid = sum((verts[x] for x in f), V((0, 0, 0))) / 4
    if nrm.dot(mid - (pts[0] + pts[1]) / 2) < 0:
        faces = [f[::-1] for f in faces]
    return verts, faces


def circle(r, n=12):
    return [(r * math.cos(math.tau * i / n), r * math.sin(math.tau * i / n)) for i in range(n)]


def rect(w, h, b=0.01):
    x, y = w / 2, h / 2
    return [(-x + b, -y), (x - b, -y), (x, -y + b), (x, y - b), (x - b, y), (-x + b, y), (-x, y - b), (-x, -y + b)]


def torus(R, r, n=64, m=12):
    return sweep([(R * math.cos(math.tau * i / n), R * math.sin(math.tau * i / n), 0) for i in range(n)],
                 circle(r, m), up=(0, 0, 1), closed=True)


def tube(points, r, n=10):
    return sweep(points, circle(r, n))


def extrude(poly, width, bevel=0.0):
    """Extrude a (y, z) polygon along X, centred."""
    k = len(poly)
    area = sum(poly[i][0] * poly[(i + 1) % k][1] - poly[(i + 1) % k][0] * poly[i][1] for i in range(k))
    poly = poly if area > 0 else poly[::-1]
    verts = [(x, y, z) for x in (-width / 2, width / 2) for y, z in poly]
    faces = [(i, i + k, (i + 1) % k + k, (i + 1) % k)[::-1] for i in range(k)]
    faces += [tuple(range(k))[::-1], tuple(range(k, 2 * k))]
    return verts, faces


def plate_hole(place, outer, inner, toward, depth=0.0, n=64):
    """Flat plate with a hole. outer/inner map an angle to 2D, place maps to 3D.
    depth > 0 adds the wall of the hole, going away from the viewer."""
    o = [V(place(*outer(math.tau * i / n))) for i in range(n)]
    h = [V(place(*inner(math.tau * i / n))) for i in range(n)]
    c = sum(h, V((0, 0, 0))) / n
    nrm = (h[n // 4] - c).cross(h[0] - c).normalized()
    if nrm.dot(V(toward) - c) < 0:
        nrm = -nrm
    verts = o + h
    faces = []
    for i in range(n):
        j = (i + 1) % n
        f = (i, j, n + j, n + i)
        t = (verts[f[1]] - verts[f[0]]).cross(verts[f[2]] - verts[f[0]])
        faces.append(f if t.dot(nrm) > 0 else f[::-1])
    if depth:
        verts += [p - nrm * depth for p in h]
        for i in range(n):
            j = (i + 1) % n
            f = (n + i, n + j, 2 * n + j, 2 * n + i)
            t = (verts[f[1]] - verts[f[0]]).cross(verts[f[2]] - verts[f[0]])
            m = (verts[f[0]] + verts[f[2]]) / 2
            faces.append(f if t.dot(c - m) > 0 else f[::-1])
    return verts, faces


def super_rect(cx, cy, w, h, p=5):
    def f(a):
        c, s = math.cos(a), math.sin(a)
        d = (abs(c / (w / 2)) ** p + abs(s / (h / 2)) ** p) ** (-1 / p)
        return cx + c * d, cy + s * d
    return f


def poly_ray(poly, cx, cy):
    """Point on a convex polygon seen from (cx, cy) at an angle."""
    def f(a):
        d, best = (math.cos(a), math.sin(a)), 1e9
        for i in range(len(poly)):
            (x1, y1), (x2, y2) = poly[i], poly[(i + 1) % len(poly)]
            ex, ey = x2 - x1, y2 - y1
            den = d[0] * ey - d[1] * ex
            if abs(den) < 1e-9:
                continue
            t = ((x1 - cx) * ey - (y1 - cy) * ex) / den
            s = ((x1 - cx) * d[1] - (y1 - cy) * d[0]) / den
            if t > 0 and -1e-6 <= s <= 1 + 1e-6:
                best = min(best, t)
        return cx + d[0] * best, cy + d[1] * best
    return f


_font = None


def text(string, size, depth=0.004):
    """Flat lettering in the XY plane, centred, facing +Z."""
    global _font
    if _font is None:
        _font = bpy.data.fonts.load("/System/Library/Fonts/Supplemental/DIN Condensed Bold.ttf")
    cu = bpy.data.curves.new("t", "FONT")
    cu.body, cu.size, cu.font, cu.extrude, cu.resolution_u = string, size, _font, depth / 2, 3
    cu.align_x, cu.align_y = "CENTER", "CENTER"
    o = bpy.data.objects.new("t", cu)
    me = bpy.data.meshes.new_from_object(o)
    piece = [tuple(v.co) for v in me.vertices], [tuple(p.vertices) for p in me.polygons]
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    return piece


# ------------------------------------------------------------- materials
def paint(name, color, var=0.12, grime=0.25, wear=0.0, rough=0.5, metal=0.0, plates=0.0, scale=1.0, crease=0.5):
    """Painted surface: piece-to-piece tone, streaky grime, worn edges."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    N, L = t.nodes, t.links
    b = next(n for n in N if n.type == "BSDF_PRINCIPLED")
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal

    def node(kind, **props):
        n = N.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def mth(op, a, c):
        n = node("ShaderNodeMath", operation=op)
        for i, x in enumerate((a, c)):
            if isinstance(x, (int, float)):
                n.inputs[i].default_value = x
            else:
                L.new(x, n.inputs[i])
        return n.outputs[0]

    pos = node("ShaderNodeNewGeometry").outputs["Position"]
    rnd = node("ShaderNodeAttribute", attribute_name="rnd").outputs["Fac"]
    n1 = node("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value, n1.inputs["Detail"].default_value = 3.0 * scale, 8
    n2 = node("ShaderNodeTexNoise")
    n2.inputs["Scale"].default_value, n2.inputs["Detail"].default_value = 38 * scale, 4
    for n in (n1, n2):
        L.new(pos, n.inputs["Vector"])
    tone = mth("ADD", 1 - var, mth("MULTIPLY", rnd, var * 1.6))
    dirt = mth("SUBTRACT", 1.0, mth("MULTIPLY", mth("MAXIMUM", mth("SUBTRACT", n1.outputs[0], 0.46), 0.0), grime * 3))
    fine = mth("ADD", 0.94, mth("MULTIPLY", n2.outputs[0], 0.12))
    ao = node("ShaderNodeAmbientOcclusion", samples=8)
    ao.inputs["Distance"].default_value = 0.06 / scale
    crevice = mth("ADD", 1 - crease, mth("MULTIPLY", ao.outputs["AO"], crease))
    k = mth("MULTIPLY", mth("MULTIPLY", tone, dirt), mth("MULTIPLY", fine, crevice))
    if plates:
        br = node("ShaderNodeTexBrick", offset=0.5)
        br.inputs["Scale"].default_value = plates
        br.inputs["Mortar Size"].default_value = 0.012
        br.inputs["Color1"].default_value = (1, 1, 1, 1)
        br.inputs["Color2"].default_value = (.8, .8, .8, 1)
        br.inputs["Mortar"].default_value = (.3, .3, .3, 1)
        L.new(node("ShaderNodeTexCoord").outputs["Object"], br.inputs["Vector"])
        k = mth("MULTIPLY", k, br.outputs["Color"])
    mix = node("ShaderNodeMix", data_type="RGBA", blend_type="MULTIPLY")
    mix.inputs[0].default_value = 1
    mix.inputs[6].default_value = (*color, 1)
    L.new(k, mix.inputs[7])
    col = mix.outputs[2]
    if wear:
        bev = node("ShaderNodeBevel", samples=4)
        bev.inputs["Radius"].default_value = 0.012 / scale
        dot = node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        L.new(bev.outputs[0], dot.inputs[0])
        L.new(node("ShaderNodeNewGeometry").outputs["Normal"], dot.inputs[1])
        edge = mth("MULTIPLY", mth("SUBTRACT", 0.985, dot.outputs["Value"]), 9 * wear)
        edge = mth("MULTIPLY", edge, mth("GREATER_THAN", n2.outputs[0], 0.5))
        e = node("ShaderNodeMix", data_type="RGBA", clamp_factor=True)
        L.new(edge, e.inputs[0])
        L.new(col, e.inputs[6])
        e.inputs[7].default_value = (.55, .55, .56, 1)
        col = e.outputs[2]
    L.new(col, b.inputs["Base Color"])
    return m


def plain(name, color, rough=0.4, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def glow(name, color, strength=5.0):
    m = plain(name, (0, 0, 0), 1.0)
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value = (*color, 1)
    b.inputs["Emission Strength"].default_value = strength
    return m


# ------------------------------------------------------------- baking
def select(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


def unwrap(objs, margin):
    """One shared UV atlas across several objects."""
    select(objs)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(80), margin_method="FRACTION", island_margin=margin,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    # Pack by true outline, so small parts fill the holes in frames and ribs
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    t0 = time.time()
    bpy.ops.uv.pack_islands(rotate=True, rotate_method="ANY", scale=True, margin_method="FRACTION",
                            margin=margin, shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    world_area = uv_area = 0
    for o in objs:
        uv = np.empty(len(o.data.loops) * 2, dtype=np.float32)
        o.data.uv_layers[0].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        for p in o.data.polygons:
            q = uv[p.loop_start:p.loop_start + p.loop_total]
            r = np.roll(q, -1, axis=0)
            uv_area += abs((q[:, 0] * r[:, 1] - r[:, 0] * q[:, 1]).sum()) / 2
            world_area += p.area
    print(f"  packed {uv_area:.0%} in {time.time() - t0:.0f}s, {math.sqrt(uv_area / world_area) * 4096:.0f} px/m at 4096", flush=True)


def bake(objs, size, kind, samples, passes=None, margin=8):
    img = bpy.data.images.new(f"bake_{kind}", size, size, float_buffer=True, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    for o in objs:
        for slot in o.material_slots:
            t = slot.material.node_tree
            n = t.nodes.get("BAKE") or t.nodes.new("ShaderNodeTexImage")
            n.name, n.image = "BAKE", img
            t.nodes.active = n
    select(objs)
    s = bpy.context.scene
    s.cycles.samples = samples
    s.cycles.use_adaptive_sampling = False
    kw = {"pass_filter": passes} if passes else {}
    t0 = time.time()
    bpy.ops.object.bake(type=kind, margin=margin, use_clear=True, **kw)
    print(f"  pass {kind} {size}px {samples}spp: {time.time() - t0:.0f}s", flush=True)
    a = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(size, size, 4)[:, :, :3].copy()


def denoise(lit, passes=4):
    """Edge-aware blur of a light bake. Unbaked texels never bleed in."""
    a = lit.copy()
    lum = lambda x: np.log1p(x.sum(2) * 4)  # noqa: E731
    valid = (a.sum(2) > 1e-6).astype(np.float32)
    # Tame lone bright and dark specks first
    for _ in range(2):
        near = np.stack([np.roll(a, s, ax) for ax in (0, 1) for s in (-1, 1)])
        a = np.clip(a, near.min(0) * 0.9, near.max(0) * 1.1 + 0.005) * valid[:, :, None]
    for i in range(passes):
        step, sigma = 2 ** min(i, 2), 0.42 / (i * 0.6 + 1)
        base = lum(a)
        total, weight = a * valid[:, :, None], valid.copy()
        for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
            for s in (-1, 1):
                sh = (dy * step * s, dx * step * s)
                b, bl, bv = np.roll(a, sh, (0, 1)), np.roll(base, sh, (0, 1)), np.roll(valid, sh, (0, 1))
                w = np.exp(-((bl - base) / sigma) ** 2) * bv * (0.7 if dy and dx else 1.0)
                total += b * w[:, :, None]
                weight += w
        a = np.where(valid[:, :, None] > 0, total / np.maximum(weight, 1e-6)[:, :, None], a)
    return a


def static(lit):
    """Share of TV static in the worst 64 px tile of a denoised light bake:
    texels far from two neighbours that agree with each other. Good bakes
    stay near .006, spoiled ones reach .02 and more."""
    light = lit.max(2)
    log = np.log(light + .02)
    bad = np.ones(light.shape, bool)
    for ax in (0, 1):
        p, q = np.roll(log, 2, ax), np.roll(log, -2, ax)
        bad &= (np.abs(p - q) < .5) & (np.abs(log - (p + q) / 2) > .8)
    n = light.shape[0] // 64
    return float(bad[:n * 64, :n * 64].reshape(n, 64, n, 64).mean((1, 3)).max())


def upscale(a, k):
    """Bilinear upscale by an integer factor."""
    h, w, _ = a.shape
    y = np.clip((np.arange(h * k) + .5) / k - .5, 0, h - 1)
    x = np.clip((np.arange(w * k) + .5) / k - .5, 0, w - 1)
    y0, x0 = y.astype(int), x.astype(int)
    y1, x1 = np.minimum(y0 + 1, h - 1), np.minimum(x0 + 1, w - 1)
    fy, fx = (y - y0)[:, None, None].astype(np.float32), (x - x0)[None, :, None].astype(np.float32)
    top = a[y0][:, x0] * (1 - fx) + a[y0][:, x1] * fx
    bot = a[y1][:, x0] * (1 - fx) + a[y1][:, x1] * fx
    return top * (1 - fy) + bot * fy


def save_jpeg(a, path, quality=90):
    """`a` is display-ready 0..1 (already sRGB-encoded)."""
    h, w, _ = a.shape
    img = bpy.data.images.new("out", w, h, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), dtype=np.float32)
    px[:, :, :3] = np.clip(a, 0, 1)
    img.pixels.foreach_set(px.ravel())
    img.file_format = "JPEG"
    img.filepath_raw = path
    img.save(quality=quality)
    bpy.data.images.remove(img)


def srgb(a):
    a = np.clip(a, 0, 1)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)


def filmic(a, exposure=1.0):
    """Soft shoulder so bright lamps don't clip."""
    a = a * exposure
    return np.clip(a * (2.51 * a + .03) / (a * (2.43 * a + .59) + .14), 0, 1)


def export(path, objs):
    select(objs)
    want = dict(filepath=path, selected_objects_only=True, export_animation=False, export_materials=True,
                generate_preview_surface=True, convert_orientation=True, export_normals=True,
                export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y")
    known = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
    bpy.ops.wm.usd_export(**{k: v for k, v in want.items() if k in known})


def preview(path, eye, target, lens=20, size=(1200, 760), samples=48):
    s = bpy.context.scene
    cam = bpy.data.objects.get("PreviewCam")
    if not cam:
        cam = bpy.data.objects.new("PreviewCam", bpy.data.cameras.new("PreviewCam"))
        s.collection.objects.link(cam)
    cam.data.type, cam.data.lens, cam.data.clip_end = "PERSP", lens, 5000
    cam.data.clip_start = 0.01
    cam.location = eye
    cam.rotation_euler = (V(target) - V(eye)).to_track_quat("-Z", "Y").to_euler()
    s.camera = cam
    s.render.resolution_x, s.render.resolution_y = size
    s.cycles.samples, s.cycles.use_denoising = samples, True
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)
