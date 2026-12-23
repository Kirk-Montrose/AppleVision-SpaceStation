"""Run AFTER space_station.py, in the same Blender session.
Writes station.usdz and earth.png to a "vision_station" folder in your home folder.
It simplifies the scene, so don't save over your original .blend afterwards.
"""
import os

import bpy

OUT = os.path.join(os.path.expanduser("~"), "vision_station")
os.makedirs(OUT, exist_ok=True)
scene = bpy.context.scene
scene.frame_set(1)


# ---- 1. Bake the procedural Earth into an image ----------------------------
def bake_earth():
    mat = bpy.data.materials["Earth"].copy()
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    output = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    emit = tree.nodes.new("ShaderNodeEmission")
    tree.links.new(bsdf.inputs["Base Color"].links[0].from_socket, emit.inputs["Color"])
    tree.links.new(emit.outputs[0], output.inputs["Surface"])

    image = bpy.data.images.new("earth", 4096, 2048)
    target = tree.nodes.new("ShaderNodeTexImage")
    target.image = image
    tree.nodes.active = target

    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.mesh.primitive_uv_sphere_add(segments=128, ring_count=64, radius=1)
    ball = bpy.context.object
    ball.data.materials.append(mat)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 4
    bpy.ops.object.bake(type="EMIT", margin=8)
    image.filepath_raw = os.path.join(OUT, "earth.png")
    image.file_format = "PNG"
    image.save()
    bpy.data.objects.remove(ball, do_unlink=True)


bake_earth()

# ---- 2. Make materials that survive USD export ------------------------------
flat = {"Hull": (0.55, 0.57, 0.60), "DarkHull": (0.11, 0.12, 0.13)}
for mat in bpy.data.materials:
    if not mat.use_nodes:
        continue
    for n in mat.node_tree.nodes:
        if n.type != "BSDF_PRINCIPLED":
            continue
        if mat.name in flat:
            for link in list(n.inputs["Base Color"].links):
                mat.node_tree.links.remove(link)
            n.inputs["Base Color"].default_value = (*flat[mat.name], 1)
        if n.inputs["Emission Strength"].default_value > 2:
            n.inputs["Emission Strength"].default_value = 2

# ---- 3. Join small parts so the headset has far fewer objects to draw -------
station = bpy.data.objects["Station"]
groups = {}
for obj in station.children_recursive:
    if obj.type == "MESH":
        groups.setdefault((obj.parent.name, obj.data.materials[0].name), []).append(obj)

for parts in groups.values():
    if len(parts) < 2:
        continue
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()

# ---- 4. Export the station --------------------------------------------------
bpy.ops.object.select_all(action="DESELECT")
for obj in [station, *station.children_recursive]:
    obj.select_set(True)

options = dict(
    filepath=os.path.join(OUT, "station.usdz"),
    selected_objects_only=True,
    export_animation=False,
    export_materials=True,
    generate_preview_surface=True,
    convert_orientation=True,
    export_global_forward_selection="NEGATIVE_Z",
    export_global_up_selection="Y",
)
known = bpy.ops.wm.usd_export.get_rna_type().properties.keys()
bpy.ops.wm.usd_export(**{k: v for k, v in options.items() if k in known})
print("Exported to", OUT)
