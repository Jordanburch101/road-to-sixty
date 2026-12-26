"""Draws a ship or zeppelin of the game's for the map, seen as the relief is (from above, leaning LEAN degrees, the sun in
the north-west), in TURNS headings, on nothing:

  blender -b -P scripts/fleet_render.py -- <folder> <model file ID> <out folder> [first heading] [step] [pixels] [samples] [night]

<folder> has the model as apps/web/scripts/relief/wmo.py's building() writes it (<id>.npz and its textures), and the parts
that hang on it (sails, ropes) as <id>_parts.npz, if there are any. Heading 0 is east, and they go round to the north.

With "night" it draws only what its own lamps and lit windows give, on black: laid over the first picture where it is dark."""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

night = "night" in sys.argv
if night:
    sys.argv.remove("night")
folder, model, out = sys.argv[sys.argv.index("--") + 1:][:3]
first, step, pixels, samples = (int(v) for v in (sys.argv[sys.argv.index("--") + 4:] + [0, 1, 256, 48][len(sys.argv) - sys.argv.index("--") - 4:]))
TURNS, LEAN = 32, math.radians(35)
FLIES = ("116342", "7893611", "7893610", "202316")      # the zeppelin and the skyships, and a car of the lifts
WARM_SUN = {"202316": (0.66, (1, 0.86, 0.64), (1, 0.9, 0.76), 0.55)}       # how much of the sun one gets, its colour, and the sky's and its strength: the
# lifts' tents are white, and stood out from the land's warm light
HIGH = 58                       # degrees the sun stands: higher than on the land, so that shadows stay by their boat
folder = Path(folder)
# By night: the panes in the textures (where on each, and what colour the light in them is), and the lamps, with what they
# give in watts. The human ship's lanterns are where the game hangs them, but for the one at its bow; the elves' ships and
# the zeppelin have none in the game, and are given theirs here.
WARM, ELVEN = (1.0, 0.56, 0.2), (0.42, 0.8, 1.0)
PANES = {130111: ((0, 0.5, 1, 1), WARM), 129161: ((0, 0, 0.47, 0.44), WARM), 130110: ((0, 0, 1, 1), WARM),
         130407: ((0.5, 0, 1, 0.55), ELVEN), 130406: ((0.8, 0, 1, 0.4), ELVEN)}
LAMPS = {"116317": (WARM, 500, [(37, -5, 20), (37, 5, 20), (3, 11, 13), (3, -10, 13), (-33, 0, 13)]),
         "116324": (ELVEN, 900, [(43, -9, 12), (43, 9, 12), (14, -9, 10), (14, 9, 10), (-10, -9, 9), (-10, 9, 9), (-34, 0, 11)]),
         "116342": (WARM, 800, [(1, -19.5, -13), (1, 4.2, -13), (15, -15.8, -13), (15, 0.4, -13), (-14, -17.6, -12), (-14, 2.4, -12)])}
LAMPS["7893611"] = LAMPS["7893610"] = (ELVEN, 900, [(36, -5.5, 10), (36, 5.5, 10), (20, -7.5, 8.5), (20, 7.5, 8.5), (2, -8, 6), (2, 8, 6), (-20, -6, 6.5), (-20, 6, 6.5), (-36, 0, 8)])


def glowing(m, image, texture, shader):
    """Makes the panes of a texture shine."""
    (x0, y0, x1, y1), colour = PANES[texture]
    w, h = image.size
    p = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(p)
    p = p.reshape(h, w, 4)[::-1]
    red, green, blue = p[..., 0], p[..., 1], p[..., 2]
    pane = (blue > red * 1.15) & (green > 0.3) if colour == ELVEN else (red > 0.75) & (green > 0.5) if texture == 130111 else (green > red * 0.93) & (green > 0.3)
    v, u = np.mgrid[0:h, 0:w]
    pane &= (u >= x0 * w) & (u < x1 * w) & (v >= y0 * h) & (v < y1 * h)
    light = np.zeros((h, w, 4), np.float32)
    light[..., :3] = (pane * np.clip(p[..., :3].max(-1) * 1.4, 0, 1))[..., None] * np.array(colour, np.float32)
    light[..., 3] = 1
    lit = bpy.data.images.new(f"lit{texture}", w, h, float_buffer=True)
    lit.pixels.foreach_set(light[::-1].reshape(-1))
    node = m.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = lit
    m.node_tree.links.new(node.outputs["Color"], shader.inputs["Emission Color"])
    shader.inputs["Emission Strength"].default_value = 3.0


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
            if night and int(t) in PANES:
                glowing(m, image.image, int(t), shader)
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
if model not in FLIES and not night:
    bpy.ops.mesh.primitive_plane_add(size=400, location=(0, 0, -middle.z))
    bpy.context.object.is_shadow_catcher = True

if night:
    colour, watts, places = LAMPS[model]
    flame = bpy.data.materials.new("flame")
    flame.use_nodes = True
    flame.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (*colour, 1)
    flame.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 2.5
    for x, y, z in places:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.55, location=Vector((x, y, z)) - middle)
        ball = bpy.context.object
        ball.data.materials.append(flame)
        ball.visible_shadow = False
        lamp = bpy.data.objects.new("lamp", bpy.data.lights.new("lamp", "POINT"))
        lamp.data.energy, lamp.data.color, lamp.data.shadow_soft_size, lamp.location = watts, colour, 0.6, ball.location
        scene.collection.objects.link(lamp)
        lamp.parent = ball.parent = root

sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy, sun.data.angle = 0 if night else 4.2 * WARM_SUN.get(model, (1,))[0], math.radians(3)
sun.rotation_euler = Vector((math.sin(math.radians(-45)) * math.cos(math.radians(HIGH)), math.cos(math.radians(-45)) * math.cos(math.radians(HIGH)), math.sin(math.radians(HIGH)))).to_track_quat("Z", "Y").to_euler()
scene.collection.objects.link(sun)
scene.world = bpy.data.worlds.new("sky")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.75, 0.85, 1, 1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0 if night else 0.75
if model in WARM_SUN:
    _, sun.data.color, sky, strength = WARM_SUN[model]
    scene.world.node_tree.nodes["Background"].inputs[0].default_value, scene.world.node_tree.nodes["Background"].inputs[1].default_value = (*sky, 1), strength
camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
camera.data.type = "ORTHO"
wide = float(np.hypot(high[0] - low[0], high[1] - low[1])) * (1.2 if model in WARM_SUN else 1.04 if model in FLIES else 1.3)     # (a boat with room for its shadow)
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
