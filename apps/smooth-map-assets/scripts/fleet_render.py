"""Draws a ship or zeppelin of the game's for the map, seen as the relief is (from above, leaning LEAN degrees, the sun in
the north-west), in TURNS headings, on nothing:

  blender -b -P scripts/fleet_render.py -- <folder> <model file ID> <out folder> [first heading] [step] [pixels] [samples]

<folder> has the model as apps/web/scripts/relief/wmo.py's building() writes it (<id>.npz and its textures), and the parts
that hang on it (sails, ropes) as <id>_parts.npz, if there are any. Heading 0 is east, and they go round to the north."""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

folder, model, out = sys.argv[sys.argv.index("--") + 1:][:3]
first, step, pixels, samples = (int(v) for v in (sys.argv[sys.argv.index("--") + 4:] + [0, 1, 256, 48][len(sys.argv) - sys.argv.index("--") - 4:]))
TURNS, LEAN = 32, math.radians(35)
ZEPPELIN = "116342"
HIGH = 58                       # degrees the sun stands: higher than on the land, so that shadows stay by their boat
folder = Path(folder)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine, scene.cycles.device, scene.cycles.samples = "CYCLES", "CPU", samples
scene.cycles.use_denoising, scene.cycles.denoising_use_gpu = True, False
scene.cycles.max_bounces, scene.cycles.transparent_max_bounces = 2, 6
scene.render.use_persistent_data = True
scene.render.film_transparent, scene.render.resolution_x, scene.render.resolution_y = True, pixels, pixels
scene.view_settings.view_transform = "Standard"
root = bpy.data.objects.new("root", None)
scene.collection.objects.link(root)
low, high = np.full(3, np.inf), np.full(3, -np.inf)
for name in (f"{model}.npz", f"{model}_parts.npz"):
    if not (folder / name).exists():
        continue
    z = np.load(folder / name)
    v, uv, tris, mats, textures = z["verts"], z["uvs"], z["tris"], z["mats"], z["textures"]
    low, high = np.minimum(low, v[np.unique(tris)].min(0)), np.maximum(high, v[np.unique(tris)].max(0))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(v.tolist(), [], tris.tolist())
    layer = mesh.uv_layers.new()
    flat = uv[tris.reshape(-1)].astype(np.float32)
    flat[:, 1] = 1 - flat[:, 1]
    layer.data.foreach_set("uv", flat.reshape(-1))
    for t in textures:
        m = bpy.data.materials.new(str(t))
        m.use_nodes = True
        shader = m.node_tree.nodes["Principled BSDF"]
        shader.inputs["Roughness"].default_value = 0.85
        png = folder / f"tex_{t}.png"
        if png.exists():
            image = m.node_tree.nodes.new("ShaderNodeTexImage")
            image.image = bpy.data.images.load(str(png))
            m.node_tree.links.new(image.outputs["Color"], shader.inputs["Base Color"])
            m.node_tree.links.new(image.outputs["Alpha"], shader.inputs["Alpha"])
        mesh.materials.append(m)
    mesh.polygons.foreach_set("material_index", np.minimum(mats, len(textures) - 1).astype(np.int32))
    mesh.update()
    # The game's triangles don't share their corners across a texture's seam: joined, the light runs smoothly over sails and
    # balloon, and only real edges stay hard. (A sail's two sides stay apart, or their light would cancel out.)
    shape = bmesh.new()
    shape.from_mesh(mesh)
    shape.normal_update()
    sides = {}
    for v in shape.verts:
        sides.setdefault((*(round(c, 3) for c in v.co),), []).append(v)
    joined = {}
    for same in sides.values():
        kept = []
        for v in same:
            to = next((k for k in kept if k.normal.dot(v.normal) > 0.3), None)
            if to:
                joined[v] = to
            else:
                kept.append(v)
    bmesh.ops.weld_verts(shape, targetmap=joined)
    shape.to_mesh(mesh)
    shape.free()
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=math.radians(50))
    one = bpy.data.objects.new(name, mesh)
    one.parent = root
    scene.collection.objects.link(one)
print("size", low, high)
middle = Vector((float(low[0] + high[0]) / 2, float(low[1] + high[1]) / 2, float(low[2] + high[2]) / 2))
for o in root.children:
    o.location = -middle

# A boat lies in the water: that hides its keel, and its shadow falls on it. (0 is the water in the game's ships.)
if model != ZEPPELIN:
    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, -middle.z))
    bpy.context.object.is_shadow_catcher = True

sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy, sun.data.angle = 4.2, math.radians(3)
sun.rotation_euler = Vector((math.sin(math.radians(-45)) * math.cos(math.radians(HIGH)), math.cos(math.radians(-45)) * math.cos(math.radians(HIGH)), math.sin(math.radians(HIGH)))).to_track_quat("Z", "Y").to_euler()
scene.collection.objects.link(sun)
scene.world = bpy.data.worlds.new("sky")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.85, 1, 1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.75
camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
camera.data.type = "ORTHO"
wide = float(np.hypot(high[0] - low[0], high[1] - low[1])) * (1.04 if model == ZEPPELIN else 1.3)     # (a boat with room for its shadow)
camera.data.ortho_scale = wide
camera.location = Vector((0, -math.sin(LEAN), math.cos(LEAN))) * 600
camera.rotation_euler = (LEAN, 0, 0)
camera.data.clip_end = 2000
scene.collection.objects.link(camera)
scene.camera = camera
Path(out).mkdir(parents=True, exist_ok=True)
(Path(out) / f"{model}.txt").write_text(f"{wide:.2f}")
for n in range(first, TURNS, step):
    root.rotation_euler = (0, 0, 2 * math.pi * n / TURNS)
    scene.render.filepath = str(Path(out) / f"{model}_{n}.png")
    bpy.ops.render.render(write_still=True)
