"""Builds earth.usdz, moon.usdz, mars.usdz and jupiter.usdz from real spacecraft maps.

Download the source files for a planet to a folder:
  earth    color.jpg    Blue Marble Next Generation, July, world.topo.bathy.200407.3x21600x10800.jpg
           cloudW.png   Blue Marble clouds, cloud.W.2001210.21600x21600.png, shrunk to 4096x4096
           cloudE.png   the same for cloud.E.2001210.21600x21600.png
                        (shrink with: sips -z 4096 4096 IN --out OUT)
           elev.png     land height, gebco_08_rev_elev_21600x10800.png
           (NASA Earth Observatory; clouds and height are on web.archive.org under eoimages.gsfc.nasa.gov)
  moon     https://science.nasa.gov/svs/cgi-moon-kit
           lroc_color_16bit_srgb_4k.tif   colour, Lunar Reconnaissance Orbiter
           ldem_16.tif                    elevation, LRO laser altimeter
  mars     mars_viking_mdim21_clrmosaic_1km.jpg   colour, Viking orbiters (USGS Astrogeology,
           "Mars Viking Colorized Global Mosaic 232m", the 1km JPEG)
           megt90n000eb.img               elevation, Mars Global Surveyor MOLA (NASA PDS)
  jupiter  PIA07782.tif                   colour, Cassini (NASA/JPL Photojournal)
Then run:
    /Applications/Blender.app/Contents/MacOS/Blender -b --python make_planets.py -- <planet> <folder> <output.usdz>

Every model has a 1 m equatorial radius, Y up (north), and longitude 0 toward +Z.
For the Moon that is the side seen from Earth. Relief is true to life at
NORMAL_STRENGTH = 1. Jupiter is all cloud, so it has no relief. Earth is seen up
close, so its colour map is twice as wide and its clouds are painted on.
"""
import os
import sys
import tempfile

import numpy as np
import OpenImageIO as oiio
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt

PLANET, SRC, OUT = sys.argv[sys.argv.index("--") + 1:][:3]
NAME = PLANET.capitalize()
OUT = os.path.abspath(OUT)
WORK = tempfile.mkdtemp()
# Equatorial radius in km, and polar radius divided by equatorial radius.
RADIUS_KM, POLAR = {"earth": (6378.1, 0.99665), "moon": (1737.4, 1.0), "mars": (3396.2, 0.99411), "jupiter": (71492.0, 0.93513)}[PLANET]
NORMAL_STRENGTH = 1.0
SEGMENTS, RINGS = 256, 128
WIDTH, HEIGHT = 4096, 2048
COLOUR = (8192, 4096) if PLANET == "earth" else (WIDTH, HEIGHT)


def check(ok, what):
    if not ok:
        raise SystemExit(f"{what} failed: {oiio.geterror()}")


def save(pixels, name, quality=None):
    path = os.path.join(WORK, name)
    spec = oiio.ImageSpec(pixels.shape[1], pixels.shape[0], 3, "uint8")
    if quality:
        spec.attribute("Compression", f"jpeg:{quality}")
        spec.attribute("jpeg:subsampling", "4:4:4")
    out = oiio.ImageOutput.create(path)
    check(out and out.open(path, spec), f"opening {name}")
    data = (np.clip(pixels, 0, 1) * 255 + 0.5).astype(np.uint8)
    check(out.write_image(np.ascontiguousarray(data)), f"writing {name}")
    out.close()


def resize_buf(buf, size=(WIDTH, HEIGHT)):
    buf.read(0, 0, True)  # whole file at once: far quicker for the big ones
    out = oiio.ImageBufAlgo.resize(buf, roi=oiio.ROI(0, size[0], 0, size[1], 0, 1, 0, buf.nchannels))
    check(not out.has_error, "resize")
    return out.get_pixels(oiio.FLOAT)


def resized(pixels):
    return resize_buf(oiio.ImageBuf(np.ascontiguousarray(pixels.astype(np.float32))))


def smoothstep(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def earth_colour():
    c = np.clip(resize_buf(oiio.ImageBuf(os.path.join(SRC, "color.jpg")), COLOUR)[..., :3], 0, 1)
    west, east = (oiio.ImageBuf(os.path.join(SRC, f"cloud{h}.png")).get_pixels(oiio.FLOAT)[..., :3].mean(2) for h in "WE")
    cloud = np.hstack([west, east])
    # The halves were taken at different times, so melt them together at both seams
    reach = 200
    mix = 0.5 * (1 - smoothstep(0, reach, np.arange(reach) + 0.5))
    for seam in (0, cloud.shape[1] // 2):
        right = seam + np.arange(reach)
        left = seam - 1 - np.arange(reach)
        a, b = cloud[:, left].copy(), cloud[:, right].copy()
        cloud[:, left], cloud[:, right] = a * (1 - mix) + b * mix, b * (1 - mix) + a * mix
    check(cloud.shape == COLOUR[::-1], "cloud map size check")
    # The air scatters blue over everything, most visibly over the dark sea
    c = c ** 0.92 * np.array([0.93, 0.95, 0.97], np.float32) + np.array([0.012, 0.028, 0.055], np.float32)
    cover = smoothstep(0.06, 0.92, cloud)[..., None]
    shadow = np.roll(cover, (5, 7), (0, 1))
    c = c * (1 - 0.35 * shadow * (1 - cover))
    white = np.array([0.95, 0.965, 0.98], np.float32) * (0.80 + 0.20 * cloud[..., None])
    return (c * (1 - cover) + white * cover).astype(np.float32)


def load_colour():
    if PLANET == "earth":
        return earth_colour()
    if PLANET == "moon":
        return oiio.ImageBuf(os.path.join(SRC, "lroc_color_16bit_srgb_4k.tif")).get_pixels(oiio.FLOAT)[..., :3]
    if PLANET == "mars":
        c = np.clip(resize_buf(oiio.ImageBuf(os.path.join(SRC, "mars_viking_mdim21_clrmosaic_1km.jpg")))[..., :3], 0, 1)
        # The mosaic is colour-enhanced: its dark plains are blue. Bring them back to
        # the rusty browns the eye would see, and leave the white ice alone.
        light = c @ np.array([0.3, 0.59, 0.11], np.float32)
        rust = np.dstack([light ** 0.80, light ** 1.12 * 0.86, light ** 1.35 * 0.68])
        warm = 0.25 * c * np.array([1.12, 0.92, 0.70]) + 0.75 * rust
        ice = smoothstep(0.55, 0.80, c.min(2))[..., None]
        return (warm * (1 - ice) + c * np.array([1.0, 0.97, 0.93]) * ice).astype(np.float32)
    c = resize_buf(oiio.ImageBuf(os.path.join(SRC, "PIA07782.tif")))[..., :3]
    # Cassini could not see the poles, and the map fills them with flat grey. Fade
    # the last real clouds into their own average colour instead.
    c = c * np.array([1.03, 0.98, 0.88], np.float32)
    degrees = 90 - (np.arange(HEIGHT) + 0.5) * 180 / HEIGHT
    for sign, last in ((1, 84), (-1, 80)):
        lat_ = degrees * sign
        cap = c[(lat_ > last - 5) & (lat_ < last - 1)].mean((0, 1))
        fade = smoothstep(last - 7, last - 1, lat_)[:, None, None]
        c = c * (1 - fade) + cap * fade
    return c.astype(np.float32)


def load_elevation():
    """Height in km, longitude 0 in the middle; None when there is no solid surface."""
    if PLANET == "earth":
        return resize_buf(oiio.ImageBuf(os.path.join(SRC, "elev.png")), COLOUR)[..., 0] * 6.4
    if PLANET == "moon":
        return oiio.ImageBuf(os.path.join(SRC, "ldem_16.tif")).get_pixels(oiio.FLOAT)[..., 0]
    if PLANET == "mars":
        metres = np.fromfile(os.path.join(SRC, "megt90n000eb.img"), ">i2").reshape(2880, 5760)
        return np.roll(metres, 2880, axis=1).astype(np.float32) / 1000
    return None


# ---- Colour ----------------------------------------------------------------
colour = load_colour()
check(colour.shape[:2] == COLOUR[::-1], "colour map size check")
print("colour min/mean/max", colour.min(), colour.mean((0, 1)), colour.max())
save(colour, f"{PLANET}_color.jpg", 95)

# ---- Normal map from real elevation ------------------------------------------
km = load_elevation()
if km is not None:
    h, w = km.shape
    print("elevation km min/max", km.min(), km.max())
    lat = np.pi / 2 - (np.arange(h) + 0.5) * np.pi / h
    step = 2 * np.pi / w
    east = np.empty_like(km)
    for y in range(h):  # wider steps near the poles, where columns bunch together
        k = int(min(np.ceil(1 / np.cos(lat[y])), w // 8))
        run = 2 * k * step * RADIUS_KM * np.cos(lat[y])
        east[y] = (np.roll(km[y], -k) - np.roll(km[y], k)) / run
    north = -np.gradient(km, step * RADIUS_KM, axis=0)
    normal = np.dstack([-east * NORMAL_STRENGTH, -north * NORMAL_STRENGTH, np.ones_like(km)])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    normal = resized(normal)
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    save(normal * 0.5 + 0.5, f"{PLANET}_normal.png")

# ---- Mesh: a sphere pushed in and out by the real elevation -------------------
j, i = np.mgrid[0:RINGS + 1, 0:SEGMENTS + 1]
u, v = i / SEGMENTS, 1 - j / RINGS
lon, la = (u - 0.5) * 2 * np.pi, (v - 0.5) * np.pi
unit = np.dstack([np.cos(la) * np.sin(lon), np.sin(la), np.cos(la) * np.cos(lon)])
height = np.zeros(u.shape)
if km is not None:
    by, bx = h // RINGS, w // SEGMENTS  # average the area round each vertex
    rows = np.clip((j[:, 0] * h / RINGS).astype(int), 0, h - 1)
    for r, y in enumerate(rows):
        band = km[max(0, y - by // 2):y + by // 2 + 1].mean(0)
        for c in range(SEGMENTS):
            height[r, c] = band.take(np.arange(-(bx // 2), bx // 2 + 1) + int(c * w / SEGMENTS), mode="wrap").mean()
    height[:, -1] = height[:, 0]
    height[0], height[-1] = height[0].mean(), height[-1].mean()
# Distance from the centre to the squashed sphere along each direction, then relief.
base = 1 / np.sqrt(unit[..., 0] ** 2 + unit[..., 2] ** 2 + (unit[..., 1] / POLAR) ** 2)
points = unit * (base + height / RADIUS_KM)[..., None]
smooth = unit / np.array([1, POLAR ** 2, 1])
smooth /= np.linalg.norm(smooth, axis=2, keepdims=True)
u = u.copy()
u[[0, -1]] += 0.5 / SEGMENTS  # centre each pole triangle's texture coordinate

faces = []
row = SEGMENTS + 1
for r in range(RINGS):
    for c in range(SEGMENTS):
        a, b = r * row + c, (r + 1) * row + c
        if r < RINGS - 1:
            faces.append((a, b, b + 1))
        if r > 0:
            faces.append((a, b + 1, a + 1))
        if r == RINGS - 1:
            faces[-1] = (a, b, a + 1)

# ---- USD ---------------------------------------------------------------------
usd = os.path.join(WORK, f"{PLANET}.usdc")
stage = Usd.Stage.CreateNew(usd)
UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
UsdGeom.SetStageMetersPerUnit(stage, 1)
root = UsdGeom.Xform.Define(stage, f"/{NAME}")
stage.SetDefaultPrim(root.GetPrim())
mesh = UsdGeom.Mesh.Define(stage, f"/{NAME}/{NAME}Surface")
flat = points.reshape(-1, 3).astype(np.float32)
mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(flat))
mesh.CreateFaceVertexCountsAttr([3] * len(faces))
mesh.CreateFaceVertexIndicesAttr([int(n) for f in faces for n in f])
mesh.CreateSubdivisionSchemeAttr("none")
mesh.CreateExtentAttr([Gf.Vec3f(*map(float, flat.min(0))), Gf.Vec3f(*map(float, flat.max(0)))])
# Plain globe normals: the normal map already holds all the relief.
mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(smooth.reshape(-1, 3).astype(np.float32)))
mesh.SetNormalsInterpolation("vertex")
st = UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, "vertex")
st.Set(Vt.Vec2fArray.FromNumpy(np.dstack([u, v]).reshape(-1, 2).astype(np.float32)))

mat = UsdShade.Material.Define(stage, f"/{NAME}/{NAME}Material")
T = Sdf.ValueTypeNames


def shader(name, kind):
    s = UsdShade.Shader.Define(stage, f"/{NAME}/{NAME}Material/{name}")
    s.CreateIdAttr(kind)
    return s


surface = shader("Surface", "UsdPreviewSurface")
surface.CreateInput("roughness", T.Float).Set(1.0)
surface.CreateInput("metallic", T.Float).Set(0.0)
reader = shader("UV", "UsdPrimvarReader_float2")
reader.CreateInput("varname", T.String).Set("st")
uv = reader.CreateOutput("result", T.Float2)
for name, file, space, target, kind in (
        ("Color", f"{PLANET}_color.jpg", "sRGB", "diffuseColor", T.Color3f),
        ("Normal", f"{PLANET}_normal.png", "raw", "normal", T.Normal3f)):
    if name == "Normal" and km is None:
        continue
    tex = shader(name, "UsdUVTexture")
    tex.CreateInput("file", T.Asset).Set(f"./{file}")
    tex.CreateInput("sourceColorSpace", T.Token).Set(space)
    tex.CreateInput("wrapS", T.Token).Set("repeat")
    tex.CreateInput("wrapT", T.Token).Set("clamp")
    tex.CreateInput("st", T.Float2).ConnectToSource(uv)
    if name == "Normal":
        tex.CreateInput("scale", T.Float4).Set((2, 2, 2, 1))
        tex.CreateInput("bias", T.Float4).Set((-1, -1, -1, 0))
    surface.CreateInput(target, kind).ConnectToSource(tex.CreateOutput("rgb", T.Float3))
mat.CreateSurfaceOutput().ConnectToSource(surface.CreateOutput("surface", T.Token))
UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(mat)
stage.Save()
check(UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usd), OUT), "packaging")
print("Wrote", OUT, os.path.getsize(OUT), "bytes,", len(faces), "triangles")
