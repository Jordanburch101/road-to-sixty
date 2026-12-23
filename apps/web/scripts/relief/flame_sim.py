"""The pictures of fire that blend_render.py stands at campfires, braziers and torches (flames/*.png): burning gas simulated
in Blender (Mantaflow) and drawn as a glowing volume, from the angle the map is seen at. The camera never turns, so a
picture facing it is as good as the fire itself, and costs a block nothing to render.
    python flame_sim.py <work folder> [res]     simulate (in the work folder), draw, and write flames/
Runs itself again inside Blender, under gpu.py's lock."""
import math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
TILT, WIDE, TALL, PX = 35, 3.0, 3.6, 112           # the map's angle; the picture in the fire's own metres; pixels a metre
SHOTS = (34, 42, 50, 58)                            # frames far enough apart to be different fires

def inside(work, res):
    import bpy, numpy as np
    from mathutils import Vector
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene; sc.frame_start, sc.frame_end = 1, max(SHOTS); sc.render.fps = 24
    # where it burns: a ring of small beds, not one disc, so it rises in separate tongues
    for k, (x, y, r) in enumerate(((0, 0, .2), (.27, .06, .12), (-.23, .15, .13), (-.1, -.24, .11), (.15, -.2, .09), (.07, .28, .1))):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=(x, y, .22), segments=16, ring_count=8)
        o = bpy.context.object; o.scale.z = .5; o.hide_render = True
        m = o.modifiers.new("f", "FLUID"); m.fluid_type = "FLOW"; f = m.flow_settings
        f.flow_type = "FIRE"; f.flow_behavior = "INFLOW"; f.fuel_amount = 1.0 if k == 0 else .8; f.temperature = 1.6
        f.surface_distance = .4; f.use_initial_velocity = True; f.velocity_coord = (.1 * math.cos(k * 2.4), .1 * math.sin(k * 2.4), 2.0)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 2.0)); d = bpy.context.object; d.scale = (2.6, 2.6, 4.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    m = d.modifiers.new("f", "FLUID"); m.fluid_type = "DOMAIN"; s = m.domain_settings
    s.domain_type = "GAS"; s.resolution_max = res; s.cache_type = "ALL"; s.cache_directory = work + "/cache"
    s.cache_frame_start, s.cache_frame_end = 1, max(SHOTS)
    s.burning_rate = .2; s.flame_smoke = .2; s.flame_vorticity = .9; s.flame_ignition = 1.5; s.flame_max_temp = 3.4
    s.vorticity = .25; s.use_dissolve_smoke = True; s.dissolve_speed = 12; s.time_scale = .8
    s.use_noise = True; s.noise_scale = 2; s.noise_strength = 1.2
    bpy.context.view_layer.objects.active = d
    print("bake", bpy.ops.fluid.bake_all(), flush=True)
    mat = bpy.data.materials.new("fire"); mat.use_nodes = True; t = mat.node_tree; t.nodes.clear()
    a = t.nodes.new("ShaderNodeAttribute"); a.attribute_name = "flame"
    ramp = t.nodes.new("ShaderNodeValToRGB"); e = ramp.color_ramp; e.interpolation = "EASE"
    e.elements[0].position, e.elements[0].color = .02, (.9, .05, .004, 1)
    e.elements[1].position, e.elements[1].color = .9, (1, .42, .06, 1)
    for p, c in ((.35, (1, .11, .006, 1)), (.65, (1, .23, .02, 1))): e.elements.new(p).color = c
    pw = t.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = 1.9
    ml = t.nodes.new("ShaderNodeMath"); ml.operation = "MULTIPLY"; ml.inputs[1].default_value = 3.2
    em = t.nodes.new("ShaderNodeEmission"); out = t.nodes.new("ShaderNodeOutputMaterial")
    L = t.links.new
    L(a.outputs["Fac"], ramp.inputs[0]); L(ramp.outputs[0], em.inputs["Color"]); L(a.outputs["Fac"], pw.inputs[0])
    L(pw.outputs[0], ml.inputs[0]); L(ml.outputs[0], em.inputs["Strength"]); L(em.outputs[0], out.inputs["Volume"])
    d.data.materials.clear(); d.data.materials.append(mat)
    # the map's own view, the fire's foot a fifth of the way up the picture
    c = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(c); sc.camera = c
    ti = math.radians(TILT); up = Vector((0, math.cos(ti), math.sin(ti))); back = Vector((0, -math.sin(ti), math.cos(ti)))
    c.data.type = "ORTHO"; c.data.sensor_fit = "HORIZONTAL"; c.data.ortho_scale = WIDE; c.rotation_euler = (ti, 0, 0)
    c.location = up * TALL * .3 + back * 30
    r = sc.render; r.engine = "CYCLES"; r.resolution_x, r.resolution_y = int(WIDE * PX), int(TALL * PX); r.film_transparent = True
    p = bpy.context.preferences.addons["cycles"].preferences; p.compute_device_type = "OPTIX"; p.get_devices()
    for v in p.devices: v.use = v.type == "OPTIX"
    sc.cycles.device = "GPU"; sc.cycles.samples = 512; sc.cycles.use_denoising = False
    sc.view_settings.view_transform = "Raw"; r.image_settings.file_format = "OPEN_EXR"
    os.makedirs(HERE + "/flames", exist_ok=True)
    for n, fr in enumerate(SHOTS):
        sc.frame_set(fr); r.filepath = f"{work}/{n}.exr"; bpy.ops.render.render(write_still=True)
        i = bpy.data.images.load(r.filepath); w, h = i.size; q = np.empty(w * h * 4, np.float32); i.pixels.foreach_get(q)
        rgb = q.reshape(h, w, 4)[..., :3]; top = rgb.max(-1)
        # light has no edge of its own: how bright it is, is how much of what is behind it is lost in it
        al = 1 - np.exp(-1.8 * top); al[al < .012] = 0
        col = 1 - np.exp(-rgb * 1.3); col /= np.maximum(col.max(-1, keepdims=True), 1e-4)
        srgb = np.where(col < .0031308, col * 12.92, 1.055 * np.maximum(col, 1e-6) ** (1 / 2.4) - .055)
        o = bpy.data.images.new(f"o{n}", w, h, alpha=True); o.alpha_mode = "STRAIGHT"
        o.pixels.foreach_set(np.dstack([srgb, al]).astype(np.float32).ravel()); o.filepath_raw = f"{HERE}/flames/{n}.png"; o.file_format = "PNG"; o.save()
        print("drawn", n, "brightest", round(float(top.max()), 2), "covers", round(float((al > .1).mean()), 3), flush=True)

if __name__ == "__main__":
    if "--" in sys.argv:
        a = sys.argv[sys.argv.index("--") + 1:]; inside(a[0], int(a[1]))
    else:
        import subprocess, gpu
        work = os.path.abspath(sys.argv[1]).replace("\\", "/"); res = sys.argv[2] if len(sys.argv) > 2 else "96"
        os.makedirs(work, exist_ok=True)               # (Blender leaves its noise there, not here)
        with gpu.turn():
            subprocess.run([os.environ.get("BLENDER", "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe"), "-b", "--python-exit-code", "1", "-P", os.path.abspath(__file__), "--", work, res], check=True, cwd=work)
