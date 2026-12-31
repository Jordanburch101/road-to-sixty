"""Blender test, step 2: render blend_prep.py's block as a lit 3D surface, seen from straight above but tilted a
little to the north (so high ground leans north, as on a painted map). Run:
  blender -b -P blend_render.py -- <folder> <x0 tiles in> <y0 tiles in> <w> <h> [settings json]
x0, y0 are where the view starts, in tiles from the block's corner; w, h its size in tiles. Writes <folder>/render.png."""
import os, re, sys, json, math, time
import numpy as np
import bpy
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
folder = argv[0]
vx, vy, vw, vh = (float(a) for a in argv[1:5])
S = dict(exag=2.6, tilt=20, azimuth=315, altitude=40, sun=4.0, sun_angle=2.0, sky=0.55, samples=64, px=512,
         water=(0.03, 0.16, 0.20), water_alpha=0.82, rough=0.85)
if len(argv) > 5: S.update(json.loads(argv[5]))
# A city's own picture (S["city"], city.py's): model, the city's WMO file name; cut, the city cut away (only it, its
# indoor groups, ceilings and near walls seen through, on a dark slab, on a clear background), else the whole scene
CITY = S.get("city") or {}
CITY_AT = []                         # where the city's model stands, once placed
ghosts, inside_ = [], []             # what an opened city has had taken off, kept for its shadows; and what stands in its rooms
CITY_PARTS = {}                      # and, of a city of many models (city's models: Thunder Bluff), each by its name


def wall_strips(tris_of, wanted, plane, kerb, to_cam, wide, colour=(0.42, 0.36, 0.30), glow=0.22, inside=None):
    """The stone tops of walls cut open (a city's model is sheets, its walls have no thickness): along each wall's cut a
    strip, away from its room; the walls turned from the camera, which are gone, as a kerb with its outer face, if kerb
    is their height. tris_of: a name to triangles and their normals, in the world; wanted: a name to which of them. inside: whether a place is
    in the room; a wall with the room on both sides is a boulder, and gets no top."""
    drop_ = float(CITY.get("kerb", 3.0)) + 1.5
    qv, qf, qm, runs = [], [], [], []
    for name_, (t_, n_) in tris_of.items():
        mi = wanted.get(name_)
        ln = np.linalg.norm(n_, axis=1); u_ = n_ / np.maximum(ln, 1e-9)[:, None]
        # (a cave's walls lean and bulge)
        wall_ = (np.abs(u_[:, 2]) < (0.8 if CITY.get("cave") else 0.35)) & (ln > 1e-6) & (mi if mi is not None else True)
        far_ = u_ @ to_cam > 0.01
        for h, sel, outer in ((plane, wall_ & far_, False), (kerb, wall_ & ~far_, True)):
            if h is None: continue
            T3 = t_[sel]; U3 = u_[sel]
            if not len(T3): continue
            dz = T3[:, :, 2] - h; hit = (dz.min(1) < 0) & (dz.max(1) > 0); T3, U3, dz = T3[hit], U3[hit], dz[hit]
            for tri, nn, d_ in zip(T3, U3, dz):
                ends = []
                for a_i, b_i in ((0, 1), (1, 2), (2, 0)):
                    if (d_[a_i] < 0) != (d_[b_i] < 0):
                        k = d_[a_i] / (d_[a_i] - d_[b_i]); ends.append(tri[a_i] + (tri[b_i] - tri[a_i]) * k)
                if len(ends) != 2: continue
                a_, b_ = ends; run_ = b_ - a_; L_ = np.linalg.norm(run_)
                if L_ < 0.05: continue
                if inside:
                    o_ = np.array([nn[0], nn[1]]); o_ /= max(np.linalg.norm(o_), 1e-6); m_ = (a_ + b_)[:2] / 2
                    if any(inside(m_ - o_ * d) for d in (3.5, 6.0)): continue
                run_ /= L_; runs.append((a_.copy(), b_.copy(), L_, len(qf), 2 if outer else 1)); a_ = a_ - run_ * wide * 0.4; b_ = b_ + run_ * wide * 0.4         # past the corners, to close them
                out_ = -np.array([nn[0], nn[1], 0.0]); out_ /= max(np.linalg.norm(out_), 1e-6); out_ *= wide
                k = len(qv); qv += [a_, b_, b_ + out_, a_ + out_]; qf.append((k, k + 1, k + 2, k + 3)); qm.append(0)
                if outer:
                    dn = np.array([0, 0, -drop_])
                    k = len(qv); qv += [a_ + out_, b_ + out_, b_ + out_ + dn, a_ + out_ + dn]; qf.append((k, k + 1, k + 2, k + 3)); qm.append(1)
    if CITY.get("cave") and runs:
        # a cave's boulders reach the cut too, and each got a scrap of wall top: only runs that go on for some way are walls
        up_r = list(range(len(runs))); at_r = {}
        def root_r(k):
            while up_r[k] != k: up_r[k] = up_r[up_r[k]]; k = up_r[k]
            return k
        for k, (a_, b_, *_) in enumerate(runs):
            for p_ in (a_, b_):
                cell_ = (int(p_[0] // 1.5), int(p_[1] // 1.5))
                for i in (-1, 0, 1):
                    for j in (-1, 0, 1):
                        for o_ in at_r.get((cell_[0] + i, cell_[1] + j), ()): up_r[root_r(k)] = root_r(o_)
                at_r.setdefault(cell_, []).append(k)
        long_ = {}
        for k, r_ in enumerate(runs): long_.setdefault(root_r(k), []).extend((r_[0], r_[1]))
        keep_r = {k for k, ps in long_.items() if np.ptp(np.array(ps)[:, :2], axis=0).max() > 13.0}
        stay = [q for k, r_ in enumerate(runs) if root_r(k) in keep_r for q in range(r_[3], r_[3] + r_[4])]
        qf, qm = [qf[q] for q in stay], [qm[q] for q in stay]
    if qf:
        wme = bpy.data.meshes.new("walls"); wme.from_pydata([tuple(v) for v in qv], [], qf)
        for nm, col, glow_ in (("walltop", colour, glow), ("wallside", (0.16, 0.13, 0.11), 0.05)):
            m = bpy.data.materials.new(nm); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
            b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = 0.9
            b.inputs["Emission Color"].default_value = (*col, 1); b.inputs["Emission Strength"].default_value = glow_; wme.materials.append(m)
        wme.polygons.foreach_set("material_index", np.array(qm, np.int32)); wob_ = bpy.data.objects.new("walls", wme); scene.collection.objects.link(wob_)
        print("wall strips:", len(qf))



TILE = 533.333
# Great trees built as buildings that stand whole, though a wild tree would be left out
KEEP_GREAT_TREES = {"21076_set0.obj"}
# Great trees that keep their own leaves (Jordan's choice, for Hyjal's and for the one on Elwynn's border): the leaf materials, the middle of the crown in the
# model's own axes, how much light their shadows let by, how much passes through a leaf, and how bright they are
OWN_LEAVES = {"20543_set0.obj": (("mat_19721_8216300", "mat_19721_8216301"), (-45.0, 420.0, -10.0), 0.8, 0.3, 1.15),
              "21076_set0.obj": (("mat_greattreeleaf_tips04",), (16.0, 150.0, -12.0), 0.4, 0.4, 3.4)}
def lit_leaves(m, middle, by, through, gain):
    """A crown of a few hundred big flat sheets, made to be seen from the ground: from above they shaded one another black.
    Each is lit as part of one round crown (turned outward from its middle), lets light through, and shades less."""
    bpy.context.scene.cycles.transparent_max_bounces = 64        # (its leaves lie many deep: at the usual 8 the light stops, black)
    nt = m.node_tree; N_, L_ = nt.nodes.new, nt.links.new
    im = next(n for n in nt.nodes if n.type == "TEX_IMAGE"); out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    tc = N_("ShaderNodeTexCoord"); sub = N_("ShaderNodeVectorMath"); sub.operation = "SUBTRACT"; sub.inputs[1].default_value = middle
    vt = N_("ShaderNodeVectorTransform"); vt.vector_type = "NORMAL"; vt.convert_from = "OBJECT"; vt.convert_to = "WORLD"
    L_(tc.outputs["Object"], sub.inputs[0]); L_(sub.outputs[0], vt.inputs[0])
    hs = N_("ShaderNodeHueSaturation"); hs.inputs["Saturation"].default_value = 0.92; hs.inputs["Value"].default_value = gain; L_(im.outputs["Color"], hs.inputs["Color"])
    df, tl, mx = N_("ShaderNodeBsdfDiffuse"), N_("ShaderNodeBsdfTranslucent"), N_("ShaderNodeMixShader"); mx.inputs[0].default_value = through
    for q_ in (df, tl): L_(hs.outputs[0], q_.inputs["Color"]); L_(vt.outputs[0], q_.inputs["Normal"])
    L_(df.outputs[0], mx.inputs[1]); L_(tl.outputs[0], mx.inputs[2])
    lp = N_("ShaderNodeLightPath"); less = N_("ShaderNodeMath"); less.operation = "MULTIPLY_ADD"; less.inputs[1].default_value = -by; less.inputs[2].default_value = 1.0
    L_(lp.outputs["Is Shadow Ray"], less.inputs[0]); al = N_("ShaderNodeMath"); al.operation = "MULTIPLY"; L_(im.outputs["Alpha"], al.inputs[0]); L_(less.outputs[0], al.inputs[1])
    f_ = N_("ShaderNodeMixShader"); L_(al.outputs[0], f_.inputs[0]); L_(N_("ShaderNodeBsdfTransparent").outputs[0], f_.inputs[1]); L_(mx.outputs[0], f_.inputs[2]); L_(f_.outputs[0], out.inputs["Surface"])
H = np.load(f"{folder}/heights.npy").astype(np.float64)
W = np.load(f"{folder}/water.npy").astype(np.float64)
Hw = H                                                   # the heights water's depth is measured on, a height cell each
if S.get("fine") and os.path.exists(f"{folder}/heights_fine.npy"):
    H = np.load(f"{folder}/heights_fine.npy").astype(np.float64)
N = H.shape[0]
c = TILE * (W.shape[0] / 128) / (N - 1)                 # yards between the ground's vertices
cw = TILE / 128                                          # and between water cells
if S.get("smooth"):
    k = np.exp(-0.5 * (np.arange(-8, 9) / S["smooth"]) ** 2); k /= k.sum()
    pad = np.pad(H, 8, mode="edge")
    pad = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 0, pad)
    H = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 1, pad)[8:-8, 8:-8]
Z = H * S["exag"]

bpy.ops.wm.read_factory_settings(use_empty=True)
T0_ = time.time()
def mark(what): print(f"[{time.time() - T0_:6.1f} s] {what}", flush=True)
scene = bpy.context.scene

# the ground: one vertex a height cell, the colour image over it
jj, ii = np.mgrid[0:N, 0:N]
verts = np.stack([ii * c, -jj * c, Z], -1).reshape(-1, 3)
q = (jj[:-1, :-1] * N + ii[:-1, :-1]).reshape(-1)
faces = np.stack([q, q + N, q + N + 1, q + 1], -1)
# the game's holes in the ground (holes.npy, a height cell each): no ground there, so buildings below it show
if os.path.exists(f"{folder}/holes.npy") and S.get("holes", 1):
    hole = np.load(f"{folder}/holes.npy")
    k_ = (N - 1) // hole.shape[0]
    cut = np.repeat(np.repeat(hole, k_, 0), k_, 1)[:N - 1, :N - 1].reshape(-1)
    if cut.any() and S.get("map") != "2991":
        # and dark earth well under them, so what no building fills is shadow, not the pale sky under the world (Stormwind's
        # crypt); not round Zephras Isle, where holes are its open sea
        bed_v = verts.copy(); bed_v[:, 2] -= 30.0
        # (reaching on past the hole's edges: from the tilted view one looks in under its north side)
        wide_ = cut.reshape(N - 1, N - 1).copy()
        for _ in range(int(math.ceil(30.0 / c))):
            g_ = wide_.copy(); g_[1:] |= wide_[:-1]; g_[:-1] |= wide_[1:]; g_[:, 1:] |= wide_[:, :-1]; g_[:, :-1] |= wide_[:, 1:]; wide_ = g_
        bedf_ = faces[wide_.reshape(-1)]
        used_ = np.unique(bedf_); at_ = np.zeros(len(verts), np.int64); at_[used_] = np.arange(len(used_))
        hb = bpy.data.meshes.new("holebed"); hb.from_pydata(bed_v[used_].tolist(), [], at_[bedf_].tolist())
        hm = bpy.data.materials.new("holebed"); hm.use_nodes = True
        hm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.02, 0.017, 0.014, 1)
        hm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
        hb.materials.append(hm); scene.collection.objects.link(bpy.data.objects.new("holebed", hb))
    faces = faces[~cut]
    print("ground holes:", int(hole.sum()), "cells")
mesh = bpy.data.meshes.new("ground")
mesh.from_pydata(verts, [], faces)
uv = mesh.uv_layers.new(name="uv")
loops_v = np.zeros(len(mesh.loops), np.int64)
mesh.loops.foreach_get("vertex_index", loops_v)
uvs = np.stack([(loops_v % N) / (N - 1), 1 - (loops_v // N) / (N - 1)], -1)
uv.data.foreach_set("uv", uvs.reshape(-1))
mesh.shade_smooth() if hasattr(mesh, "shade_smooth") else None
ground = bpy.data.objects.new("ground", mesh)
scene.collection.objects.link(ground)

mat = bpy.data.materials.new("ground")
mat.use_nodes = True
nt = mat.node_tree
bsdf = nt.nodes["Principled BSDF"]
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(f"{folder}/" + S.get("colour", "colour.png"))
tex.interpolation = "Cubic"
tex.extension = "EXTEND"
# Fine relief from the texture itself: its light and dark raise and lower the surface a touch (S["bump"]), so grain,
# cracks and rock catch the sun. And crevices darkened where little light reaches (S["ao"], over S["ao_reach"] yards).
colour_out = tex.outputs["Color"]
if S.get("ao", 0.5):
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = S.get("ao_reach", 30.0)
    nt.links.new(tex.outputs["Color"], ao.inputs["Color"])
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = S.get("ao", 0.5)
    nt.links.new(tex.outputs["Color"], mix.inputs[6]); nt.links.new(ao.outputs["AO"], mix.inputs[7])
    colour_out = mix.outputs[2]
nt.links.new(colour_out, bsdf.inputs["Base Color"])
if S.get("bump", 0.35):
    bw = nt.nodes.new("ShaderNodeRGBToBW"); nt.links.new(tex.outputs["Color"], bw.inputs["Color"])
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = S.get("bump", 0.35)
    bump.inputs["Distance"].default_value = S.get("bump_depth", 0.6)
    nt.links.new(bw.outputs["Val"], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
bsdf.inputs["Roughness"].default_value = S["rough"]
for name in ("Specular IOR Level", "Specular"):
    if name in bsdf.inputs: bsdf.inputs[name].default_value = S.get("spec", 0.1)
mesh.materials.append(mat)
# Ground that glows (glow.py: Dalaran's ring): it gives out its own colour where glow.png marks it, and a string of small
# lights just over it lights the land, the trees and the walls round it. The lights do the lighting: sampling the whole
# ground as one great lamp for a thin ring would only be noise.
def Image_open_l(path):
    """A greyscale PNG as an array, read with Blender's own loader (its Python has no image library)."""
    im_ = bpy.data.images.load(path, check_existing=True)
    w_, h_ = im_.size
    px_ = np.empty(w_ * h_ * 4, np.float32); im_.pixels.foreach_get(px_)
    return (px_.reshape(h_, w_, 4)[::-1, :, 0] * 255).astype(np.uint8)


if os.path.exists(f"{folder}/glow.json") and S.get("glow", 1):
    glows = json.load(open(f"{folder}/glow.json"))
    if glows:
        gm = nt.nodes.new("ShaderNodeTexImage"); gm.image = bpy.data.images.load(f"{folder}/glow.png")
        gm.image.colorspace_settings.name = "Non-Color"; gm.extension = "EXTEND"
        gs = nt.nodes.new("ShaderNodeMath"); gs.operation = "MULTIPLY"; gs.inputs[1].default_value = S.get("glow_strength", 2.5)
        nt.links.new(gm.outputs["Color"], gs.inputs[0]); nt.links.new(gs.outputs[0], bsdf.inputs["Emission Strength"])
        bsdf.inputs["Emission Color"].default_value = (*glows[0]["colour"], 1)
        mat.cycles.emission_sampling = "NONE"
    if glows and S.get("glow_mesh", 0):
        # The texture itself as the light (glow_mesh): the glowing patch of ground copied into a small mesh of its own,
        # a hair above the ground, giving out the ring's colour where glow.png marks it and see-through elsewhere.
        # Cycles samples a small emitting mesh well, so the light comes from the painted shape itself, cracks and all.
        gim = np.asarray(Image_open_l(f"{folder}/glow.png"))
        gk = gim.shape[0] / (N - 1)
        cellmask = np.zeros((N - 1, N - 1), bool)
        sub = gim[:int((N - 1) * gk), :int((N - 1) * gk)]
        blk = max(1, int(round(gk)))
        cm = sub[:(N - 1) * blk, :(N - 1) * blk].reshape(N - 1, blk, N - 1, blk).max((1, 3)) > 8
        cellmask[:cm.shape[0], :cm.shape[1]] = cm
        cellmask = np.maximum.reduce([np.roll(np.roll(cellmask, a, 0), b, 1) for a in (-1, 0, 1) for b in (-1, 0, 1)])
        gj_, gi_ = np.nonzero(cellmask)
        q_ = gj_ * N + gi_
        gfaces = np.stack([q_, q_ + N, q_ + N + 1, q_ + 1], -1)
        used = np.unique(gfaces)
        remap = -np.ones(N * N, np.int64); remap[used] = np.arange(len(used))
        gv = verts[used].copy(); gv[:, 2] += S.get("glow_lift", 0.3)
        gme = bpy.data.meshes.new("glowmesh"); gme.from_pydata(gv, [], remap[gfaces])
        guv = gme.uv_layers.new(name="uv")
        lv_ = np.zeros(len(gme.loops), np.int64); gme.loops.foreach_get("vertex_index", lv_)
        ov = used[lv_]
        guv.data.foreach_set("uv", np.stack([(ov % N) / (N - 1), 1 - (ov // N) / (N - 1)], -1).reshape(-1))
        gmat = bpy.data.materials.new("glowmesh"); gmat.use_nodes = True; gt = gmat.node_tree; gt.nodes.clear()
        gtx = gt.nodes.new("ShaderNodeTexImage"); gtx.image = bpy.data.images.load(f"{folder}/glow.png", check_existing=True)
        gtx.image.colorspace_settings.name = "Non-Color"; gtx.extension = "EXTEND"
        gem = gt.nodes.new("ShaderNodeEmission"); gem.inputs["Color"].default_value = (*glows[0]["colour"], 1)
        gsm = gt.nodes.new("ShaderNodeMath"); gsm.operation = "MULTIPLY"; gsm.inputs[1].default_value = S.get("glow_mesh_strength", 40.0)
        gt.links.new(gtx.outputs["Color"], gsm.inputs[0]); gt.links.new(gsm.outputs[0], gem.inputs["Strength"])
        gtr = gt.nodes.new("ShaderNodeBsdfTransparent"); gmx = gt.nodes.new("ShaderNodeMixShader")
        gt.links.new(gtx.outputs["Color"], gmx.inputs["Fac"]); gt.links.new(gtr.outputs[0], gmx.inputs[1]); gt.links.new(gem.outputs[0], gmx.inputs[2])
        gout = gt.nodes.new("ShaderNodeOutputMaterial"); gt.links.new(gmx.outputs[0], gout.inputs["Surface"])
        gmat.cycles.emission_sampling = "FRONT"
        gme.materials.append(gmat)
        gob = bpy.data.objects.new("glowmesh", gme); gob.visible_shadow = False
        scene.collection.objects.link(gob)
        print("glow mesh:", len(gfaces), "faces")
    for g_ in (glows if not S.get("glow_mesh", 0) else []):
        i_, j_ = int(np.clip(round(g_["east"] / c), 0, N - 1)), int(np.clip(round(-g_["north"] / c), 0, N - 1))
        ld = bpy.data.lights.new("glow", "POINT")
        ld.color = g_["colour"]; ld.shadow_soft_size = S.get("glow_soft", 3.0)
        ld.energy = S.get("glow_power", 2500.0) * g_["power"] * min(1.0, g_["area"] / 40.0)
        lo = bpy.data.objects.new("glow", ld)
        lo.location = (g_["east"], g_["north"], Z[j_, i_] + S.get("glow_height", 4.0))
        lo.visible_camera = False
        scene.collection.objects.link(lo)
    print("glow:", len(glows), "lights")

# water: a quad for each water cell, at its level. Each lake and sea first reaches a few cells further at its own level
# (S["shore"]): where the land rises above it the land hides it, so the shore follows the land's own contour, not the
# square cells' steps.
# Each cell's liquid (blend_prep.py's liquid.npy: 0 water, 1 lava, 2 slime) grows with it.
grow_ = int(S.get("shore", 2))
LQ = np.load(f"{folder}/liquid.npy") if os.path.exists(f"{folder}/liquid.npy") else np.zeros(W.shape, np.uint8)
if grow_:
    Wg = W.copy()
    for _ in range(grow_):
        have = np.isfinite(Wg)
        p_ = np.pad(Wg, 1, constant_values=np.nan)
        nb = np.stack([p_[:-2, 1:-1], p_[2:, 1:-1], p_[1:-1, :-2], p_[1:-1, 2:]])
        q_ = np.pad(LQ, 1)
        nq = np.stack([q_[:-2, 1:-1], q_[2:, 1:-1], q_[1:-1, :-2], q_[1:-1, 2:]])
        with np.errstate(all="ignore"):
            fill_ = np.nanmax(nb, 0)
        grew = ~have & np.isfinite(fill_)
        Wg = np.where(grew, fill_, Wg)
        LQ = np.where(grew, nq.max(0), LQ)
    W = Wg
# A river falling gently is stored as flat pieces, each a little lower than the last: drawn so, its steps cast thin
# lines of shadow across it (note 38). Levels are evened out among neighbouring water cells a few times, where they
# differ by little; a waterfall's drop (over 4 yards between neighbours) is kept.
if S.get("smooth_water", 1):
    have = np.isfinite(W)
    Ws = np.where(have, W, 0.0)
    for _ in range(40):                                  # the game's steps are 8 cells long
        p_ = np.pad(Ws, 1); h_ = np.pad(have.astype(np.float64), 1)
        tot = np.zeros_like(Ws); cnt = np.zeros_like(Ws)
        for dj, di in ((0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)):
            nbv = p_[1 + dj:p_.shape[0] - 1 + dj, 1 + di:p_.shape[1] - 1 + di]
            nbh = h_[1 + dj:h_.shape[0] - 1 + dj, 1 + di:h_.shape[1] - 1 + di]
            near_ = nbh * (np.abs(nbv - Ws) < 4.0)
            tot += nbv * near_; cnt += near_
        Ws = np.where(have & (cnt > 0), tot / np.maximum(cnt, 1), Ws)
    W = np.where(have, Ws, np.nan)
wj, wi = np.nonzero(~np.isnan(W))
if len(wj):
    lv = W[wj, wi] * S["exag"]
    x0, y0 = wi * cw, -wj * cw
    corners = np.stack([
        np.stack([x0, y0, lv], -1), np.stack([x0, y0 - cw, lv], -1),
        np.stack([x0 + cw, y0 - cw, lv], -1), np.stack([x0 + cw, y0, lv], -1)], 1).reshape(-1, 3)
    wf = np.arange(len(corners)).reshape(-1, 4)
    wmesh = bpy.data.meshes.new("water")
    wmesh.from_pydata(corners, [], wf)
    water = bpy.data.objects.new("water", wmesh)
    scene.collection.objects.link(water)
    # colour by depth: teal over the shallows, deep blue further out
    floor = (Hw[wj, wi] + Hw[wj + 1, wi] + Hw[wj, wi + 1] + Hw[wj + 1, wi + 1]) / 4
    t = np.clip((W[wj, wi] - floor) / S.get("deep", 60.0), 0, 1) ** 0.6
    sh, dp = np.array(S.get("shallow", (0.06, 0.32, 0.36))), np.array(S.get("deepc", (0.004, 0.035, 0.07)))
    col = sh[None] * (1 - t[:, None]) + dp[None] * t[:, None]
    # lava glows, bright orange in the shallows to a deep red; slime a sickly green (given out as light, as water is)
    lq = LQ[wj, wi]
    lava = np.array(S.get("lava", (0.62, 0.06, 0.008)))[None] * (1 - t[:, None]) + np.array(S.get("lava_deep", (0.32, 0.02, 0.004)))[None] * t[:, None]
    # crust: darker patches fixed to the world (the block's cells offset by its place), so it reads as molten rock
    gi_, gj_ = wi + S.get("block", (0, 0))[0] * 128, wj + S.get("block", (0, 0))[1] * 128
    crust = 0.5 + 0.25 * np.sin(gi_ * 0.31 + np.sin(gj_ * 0.17) * 2.0) + 0.25 * np.sin(gj_ * 0.27 + np.sin(gi_ * 0.13) * 2.0)
    lava = lava * (0.2 + 0.8 * np.clip(crust, 0, 1) ** 2)[:, None]
    col = np.where((lq == 1)[:, None], lava, col)
    col = np.where((lq == 2)[:, None], np.array(S.get("slime", (0.25, 0.55, 0.08)))[None], col)
    # fel glows as lava does, a bright poison green in the shallows, deeper further in, in slow swirls, not a crust
    fel = np.array(S.get("fel", (0.11, 0.52, 0.008)))[None] * (1 - t[:, None]) + np.array(S.get("fel_deep", (0.03, 0.27, 0.008)))[None] * t[:, None]
    col = np.where((lq == 3)[:, None], fel * (0.55 + 0.45 * np.clip(crust, 0, 1))[:, None], col)
    real_ = S.get("water_real", 1) and True
    if real_:
        # Real water (water_real): darker by depth, and see-through by depth, so the lake bed shows in the shallows and
        # fades out further in; its alpha rides in the colour's fourth channel
        sh2 = np.array(S.get("shallow_real", (0.035, 0.13, 0.14))); dp2 = np.array(S.get("deep_real", (0.004, 0.028, 0.045)))
        wcol = sh2[None] * (1 - t[:, None]) + dp2[None] * t[:, None]
        col = np.where((lq == 0)[:, None], wcol, col)
        # water fel has got into: a murky green, less clear; and tar, black all through
        col = np.where((lq == 4)[:, None], np.array(S.get("tainted", (0.03, 0.15, 0.025)))[None] * (1 - 0.6 * t[:, None]), col)
        col = np.where((lq == 5)[:, None], np.array([[0.006, 0.005, 0.004]]), col)
        a_lo, a_hi = S.get("water_alpha_range", (0.35, 0.95))
        alpha = np.where(lq == 0, a_lo + (a_hi - a_lo) * t, np.where(lq == 4, 0.7 + 0.28 * t, 1.0))
        # the open sea quite opaque: a few percent of a deep floor showing let each game tile's sea-floor texture
        # through as a faint square, out where nothing should show
        deep_ = S.get("deep", 60.0)
        t2 = np.clip((W[wj, wi] - floor - deep_) / (deep_ * 1.5), 0, 1)
        alpha = alpha + (1 - alpha) * t2
    else:
        alpha = np.ones(len(col))
    attr = wmesh.color_attributes.new("depth", "FLOAT_COLOR", "CORNER")
    rgba = np.concatenate([np.repeat(col, 4, 0), np.repeat(alpha, 4)[:, None]], 1)
    attr.data.foreach_set("color", rgba.reshape(-1))
    wm = bpy.data.materials.new("water")
    wm.use_nodes = True
    wb = wm.node_tree.nodes["Principled BSDF"]
    ca = wm.node_tree.nodes.new("ShaderNodeVertexColor"); ca.layer_name = "depth"
    if real_:
        # lit by the sun like anything else, smooth enough to mirror the sky and the shores round it (Cycles traces the
        # reflections), with a faint ripple so they break up as on a lake's surface
        wm.node_tree.links.new(ca.outputs["Color"], wb.inputs["Base Color"])
        wm.node_tree.links.new(ca.outputs["Alpha"], wb.inputs["Alpha"])
        wb.inputs["Roughness"].default_value = S.get("water_rough", 0.04)
        wb.inputs["IOR"].default_value = 1.33
        for nm_ in ("Specular IOR Level", "Specular"):
            if nm_ in wb.inputs: wb.inputs[nm_].default_value = S.get("water_spec", 0.6)
        # seen from nearly straight above, water mirrors only a few percent: a clear coat over it gives the mirror more
        # weight, so the sky and the shores show in it
        if "Coat Weight" in wb.inputs:
            wb.inputs["Coat Weight"].default_value = S.get("water_coat", 1.0)
            wb.inputs["Coat Roughness"].default_value = S.get("water_rough", 0.04)
            wb.inputs["Coat IOR"].default_value = S.get("water_coat_ior", 1.8)
        nz = wm.node_tree.nodes.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = S.get("ripple_scale", 0.06)
        nz.inputs["Detail"].default_value = 6.0
        tcw = wm.node_tree.nodes.new("ShaderNodeTexCoord"); wm.node_tree.links.new(tcw.outputs["Object"], nz.inputs["Vector"])
        bw_ = wm.node_tree.nodes.new("ShaderNodeBump"); bw_.inputs["Strength"].default_value = S.get("ripple", 0.15)
        wm.node_tree.links.new(nz.outputs["Fac"], bw_.inputs["Height"]); wm.node_tree.links.new(bw_.outputs["Normal"], wb.inputs["Normal"])
    else:
        # Painted water: its colour given out as light, so no cliff's shadow falls across the sea; a little gloss on top.
        wb.inputs["Base Color"].default_value = (0, 0, 0, 1)
        wm.node_tree.links.new(ca.outputs["Color"], wb.inputs["Emission Color"])
        wb.inputs["Emission Strength"].default_value = S.get("water_glow", 1.0)
        wb.inputs["Roughness"].default_value = 0.35
    wmesh.materials.append(wm)
    if np.isin(lq, (1, 3)).any():
        # Lava gives out light of its own, enough to light the rock round it a deep orange (Cycles lights the scene
        # from any surface that gives out light); its colour is darker to match, so it reads dark red, glowing.
        lm = bpy.data.materials.new("lava"); lm.use_nodes = True
        lb = lm.node_tree.nodes["Principled BSDF"]
        lc = lm.node_tree.nodes.new("ShaderNodeVertexColor"); lc.layer_name = "depth"
        lb.inputs["Base Color"].default_value = (0, 0, 0, 1)
        lm.node_tree.links.new(lc.outputs["Color"], lb.inputs["Emission Color"])
        lb.inputs["Emission Strength"].default_value = S.get("lava_glow", 1.0)
        lb.inputs["Roughness"].default_value = 0.6
        wmesh.materials.append(lm)
        wmesh.polygons.foreach_set("material_index", np.isin(lq, (1, 3)).astype(np.int32))

# The round pools of moonwells and fountains (wmowater.py's pools.json): a disc each, inside its rim
if os.path.exists(f"{folder}/pools.json"):
    for k_, p_ in enumerate(json.load(open(f"{folder}/pools.json"))):
        at_ = [(p_["east"] + p_["r"] * math.cos(a_ * math.pi / 16), p_["north"] + p_["r"] * math.sin(a_ * math.pi / 16), p_["z"] * S["exag"]) for a_ in range(32)]
        pm_ = bpy.data.meshes.new("pool"); pm_.from_pydata(at_, [], [tuple(range(32))])
        po_ = bpy.data.objects.new("pool", pm_); scene.collection.objects.link(po_)
        name_ = f"pool{p_['kind']}"
        mt_ = bpy.data.materials.get(name_)
        if not mt_:
            mt_ = bpy.data.materials.new(name_); mt_.use_nodes = True; pb_ = mt_.node_tree.nodes["Principled BSDF"]
            c_ = {0: (0.03, 0.11, 0.13), 1: S.get("lava", (0.62, 0.06, 0.008)), 2: S.get("slime", (0.25, 0.55, 0.08)), 3: S.get("fel", (0.11, 0.52, 0.008)),
                  4: S.get("tainted", (0.03, 0.15, 0.025)), 5: (0.006, 0.005, 0.004)}.get(p_["kind"], (0.03, 0.11, 0.13))
            pb_.inputs["Roughness"].default_value = S.get("water_rough", 0.04)
            if p_["kind"] in (1, 3):
                pb_.inputs["Base Color"].default_value = (0, 0, 0, 1); pb_.inputs["Emission Color"].default_value = (*c_, 1); pb_.inputs["Emission Strength"].default_value = S.get("lava_glow", 1.0)
            else: pb_.inputs["Base Color"].default_value = (*c_, 1)
        pm_.materials.append(mt_)

# the sun, from the north-west, and a soft sky for the shadows
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = S["sun"]
sun.data.color = S.get("sun_colour", (1.0, 1.0, 1.0))
sun.data.angle = math.radians(S["sun_angle"])
az, al = math.radians(S["azimuth"]), math.radians(S["altitude"])
to_sun = Vector((math.sin(az) * math.cos(al), math.cos(az) * math.cos(al), math.sin(al)))
sun.rotation_euler = to_sun.to_track_quat("Z", "Y").to_euler()
# High land beyond the block (far.py), only to throw its shadow in: Teldrassil's crosses five tiles of sea, and stopped
# at the edge of each block that did not have it
if os.path.exists(f"{folder}/far.npz"):
    far_ = np.load(f"{folder}/far.npz")
    for (fi, fj), fh in zip(far_["at"].tolist(), far_["h"]):
        k_ = fh.shape[0]; gj_, gi_ = np.mgrid[0:k_, 0:k_]
        co = np.stack([(fi + gi_ / (k_ - 1)) * TILE, -(fj + gj_ / (k_ - 1)) * TILE, np.maximum(fh, -60) * S["exag"]], -1).reshape(-1, 3)
        a_ = (gj_[:-1, :-1] * k_ + gi_[:-1, :-1]).ravel()
        fm_ = bpy.data.meshes.new("far"); fm_.from_pydata(co.tolist(), [], np.stack([a_, a_ + k_, a_ + k_ + 1, a_ + 1], 1).tolist())
        fo_ = bpy.data.objects.new("far", fm_); scene.collection.objects.link(fo_)
        fo_.visible_camera = fo_.visible_diffuse = fo_.visible_glossy = fo_.visible_transmission = False
    print("far land casting shadows:", len(far_["at"]), "tiles")
scene.collection.objects.link(sun)
world = bpy.data.worlds.new("sky")
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (*S.get("sky_colour", (0.72, 0.72, 0.70)), 1)
bg.inputs["Strength"].default_value = S["sky"]
if S.get("water_real", 1) and S.get("reflect_sky", 1):
    # What the water mirrors: a sky with soft clouds, pale at the horizon and deeper overhead, seen only in reflections
    # (glossy rays), so the land keeps the even sky light it is lit by now
    wn = world.node_tree
    tc_s = wn.nodes.new("ShaderNodeTexCoord")
    sep_s = wn.nodes.new("ShaderNodeSeparateXYZ"); wn.links.new(tc_s.outputs["Generated"], sep_s.inputs["Vector"])
    grad = wn.nodes.new("ShaderNodeValToRGB")
    grad.color_ramp.elements[0].position = 0.0; grad.color_ramp.elements[0].color = (*S.get("reflect_horizon", (0.78, 0.84, 0.92)), 1)
    grad.color_ramp.elements[1].position = 0.6; grad.color_ramp.elements[1].color = (*S.get("reflect_zenith", (0.25, 0.42, 0.72)), 1)
    wn.links.new(sep_s.outputs["Z"], grad.inputs["Fac"])
    cl = wn.nodes.new("ShaderNodeTexNoise"); cl.inputs["Scale"].default_value = 3.0; cl.inputs["Detail"].default_value = 6.0
    wn.links.new(tc_s.outputs["Generated"], cl.inputs["Vector"])
    clr = wn.nodes.new("ShaderNodeValToRGB")
    clr.color_ramp.elements[0].position = 0.5; clr.color_ramp.elements[0].color = (0, 0, 0, 1)
    clr.color_ramp.elements[1].position = 0.7; clr.color_ramp.elements[1].color = (1, 1, 1, 1)
    wn.links.new(cl.outputs["Fac"], clr.inputs["Fac"])
    mixc = wn.nodes.new("ShaderNodeMixRGB"); mixc.blend_type = "MIX"
    wn.links.new(clr.outputs["Color"], mixc.inputs["Fac"]); wn.links.new(grad.outputs["Color"], mixc.inputs["Color1"])
    mixc.inputs["Color2"].default_value = (0.95, 0.95, 0.97, 1)
    bg_r = wn.nodes.new("ShaderNodeBackground"); bg_r.inputs["Strength"].default_value = S.get("reflect_strength", 1.4)
    wn.links.new(mixc.outputs["Color"], bg_r.inputs["Color"])
    lp = wn.nodes.new("ShaderNodeLightPath")
    mixs = wn.nodes.new("ShaderNodeMixShader")
    wn.links.new(lp.outputs["Is Glossy Ray"], mixs.inputs["Fac"])
    wn.links.new(bg.outputs["Background"], mixs.inputs[1]); wn.links.new(bg_r.outputs["Background"], mixs.inputs[2])
    outw = wn.nodes["World Output"]; wn.links.new(mixs.outputs["Shader"], outw.inputs["Surface"])
scene.world = world

# The game's buildings (wmo.py's models.json), on the ground, their heights raised a little less than the land's
# (S["build_up"]) so towers stand tall without stretching out of shape.
import os
if os.path.exists(f"{folder}/models.json") and S.get("buildings", 1):
    from mathutils import Matrix
    def turn(axis, deg):
        a = math.radians(deg); c_, s_ = math.cos(a), math.sin(a)
        if axis == "x": return np.array([[1, 0, 0], [0, c_, -s_], [0, s_, c_]])
        if axis == "y": return np.array([[c_, 0, s_], [0, 1, 0], [-s_, 0, c_]])
        return np.array([[c_, -s_, 0], [s_, c_, 0], [0, 0, 1]])
    FIX = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]])        # a model's (x, y, z up) into placement space (y up)
    TO_BL = np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]])      # placement space (x east, y up, z south) into ours
    meshes, mats = {}, {}
    def material(tex):
        if tex not in mats:
            m = bpy.data.materials.new(f"t{tex}"); m.use_nodes = True
            b = m.node_tree.nodes["Principled BSDF"]
            b.inputs["Roughness"].default_value = 0.8
            png = f"{folder}/tex_{tex}.png"
            if os.path.exists(png):
                t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(png)
                m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
            mats[tex] = m
        return mats[tex]
    def model(fid):
        if fid not in meshes:
            d = np.load(f"{folder}/{fid}.npz")
            me = bpy.data.meshes.new(f"wmo{fid}")
            me.from_pydata(d["verts"].astype(np.float64), [], d["tris"])
            lv = np.zeros(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", lv)
            uvl = me.uv_layers.new(name="uv"); uv = d["uvs"][lv].astype(np.float64); uv[:, 1] = 1 - uv[:, 1]
            uvl.data.foreach_set("uv", uv.reshape(-1))
            used = sorted(set(int(k) for k in d["mats"]))
            for k in used:
                tex = int(d["textures"][k]) if k < len(d["textures"]) else 0
                me.materials.append(material(tex))
            slot = {k: n for n, k in enumerate(used)}
            me.polygons.foreach_set("material_index", np.array([slot[int(k)] for k in d["mats"]], np.int32))
            me.update()
            meshes[fid] = me
        return meshes[fid]
    up = S.get("build_up", 1.3)
    for p in json.load(open(f"{folder}/models.json")):
        rx, ry, rz = p["rot"]
        R = turn("y", ry - 90) @ turn("z", -rx) @ turn("x", rz)
        L = np.diag([1, 1, up]) @ TO_BL @ R @ FIX * p["scale"]
        ob = bpy.data.objects.new("b", model(p["file"]))
        m4 = Matrix.Identity(4)
        for i_ in range(3):
            for j_ in range(3): m4[i_][j_] = L[i_, j_]
        m4[0][3], m4[1][3], m4[2][3] = p["at"][0], p["at"][1], p["at"][2] * S["exag"]
        ob.matrix_world = m4
        scene.collection.objects.link(ob)
    print("buildings", len(meshes), "models")

# Models from a wow.export export (S["wowexport"]: its folder; S["block"]: the block's top-left map tile, as the
# game numbers them): every building and doodad its tiles' placement lists put inside the block. Placed as
# wow.export's own Blender add-on places them (its Euler angles, 90 degrees about x from the OBJ's y-up), turned
# half round to our frame (east and north where its x and y run west and south).
if S.get("wowexport"):
    import csv, glob
    from mathutils import Matrix, Euler, Quaternion
    root = S["wowexport"]; c0, r0 = S["block"]
    TILE_ = 533.33333
    up_ = S.get("build_up", 1.3)
    half = Matrix.Rotation(math.pi, 4, "Z")
    models = {}
    _fm = {}
    def finished_material(spec):
        key = (spec["wall"], spec["top"], spec.get("broken"), spec.get("dim"))
        if key in _fm: return _fm[key]
        m = bpy.data.materials.new("finished"); m.use_nodes = True
        t = m.node_tree; b = t.nodes["Principled BSDF"]
        tc = t.nodes.new("ShaderNodeTexCoord")
        def boxed(png, size):
            mp = t.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (1 / size, 1 / size, 1 / size)
            t.links.new(tc.outputs["Object"], mp.inputs["Vector"])
            im = t.nodes.new("ShaderNodeTexImage"); im.image = bpy.data.images.load(png, check_existing=True)
            im.projection = "BOX"; im.projection_blend = 0.3
            t.links.new(mp.outputs["Vector"], im.inputs["Vector"]); return im
        wall = boxed(spec["wall"], spec.get("wall_size", 6.0)); top = boxed(spec["top"], spec.get("top_size", 4.0))
        geo = t.nodes.new("ShaderNodeNewGeometry"); sep = t.nodes.new("ShaderNodeSeparateXYZ")
        t.links.new(geo.outputs["Normal"], sep.inputs["Vector"])
        ramp = t.nodes.new("ShaderNodeMapRange"); ramp.inputs["From Min"].default_value = 0.35; ramp.inputs["From Max"].default_value = 0.6
        t.links.new(sep.outputs["Z"], ramp.inputs["Value"])
        # tops high up are towers' and walls' tops, stone, not lawn (spec["stone_above"], yards)
        pos = t.nodes.new("ShaderNodeSeparateXYZ"); t.links.new(geo.outputs["Position"], pos.inputs["Vector"])
        high = t.nodes.new("ShaderNodeMath"); high.operation = "LESS_THAN"; high.inputs[1].default_value = spec.get("stone_above", 245.0) * S["exag"]
        t.links.new(pos.outputs["Z"], high.inputs[0])
        lawn = t.nodes.new("ShaderNodeMath"); lawn.operation = "MULTIPLY"
        t.links.new(ramp.outputs["Result"], lawn.inputs[0]); t.links.new(high.outputs[0], lawn.inputs[1])
        hsv = t.nodes.new("ShaderNodeHueSaturation"); hsv.inputs["Saturation"].default_value = 0.8; hsv.inputs["Value"].default_value = 0.85
        t.links.new(top.outputs["Color"], hsv.inputs["Color"])
        mix = t.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
        t.links.new(lawn.outputs[0], mix.inputs["Factor"])
        t.links.new(wall.outputs["Color"], mix.inputs[6]); t.links.new(hsv.outputs["Color"], mix.inputs[7])
        out = mix.outputs[2]
        if spec.get("broken"):
            # a wide wall of one rock: its pattern showed as tiles. A second copy, turned and of another size, takes its place in
            # patches, and the whole is lighter and darker over many yards
            other = boxed(spec["wall"], spec["wall_size"] * 1.63); turn = other.inputs["Vector"].links[0].from_node
            turn.inputs["Rotation"].default_value = (0.5, 0.9, 2.1); turn.inputs["Location"].default_value = (0.37, 0.61, 0.13)
            def patches(yards, low, high, a, z):
                n = t.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 1 / yards; n.inputs["Detail"].default_value = 3.0
                t.links.new(tc.outputs["Object"], n.inputs["Vector"]); r = t.nodes.new("ShaderNodeMapRange")
                for k, v in (("From Min", low), ("From Max", high), ("To Min", a), ("To Max", z)): r.inputs[k].default_value = v
                t.links.new(n.outputs["Fac"], r.inputs["Value"]); return r.outputs["Result"]
            two = t.nodes.new("ShaderNodeMix"); two.data_type = "RGBA"
            t.links.new(patches(spec["wall_size"] * 0.8, 0.44, 0.56, 0.0, 1.0), two.inputs["Factor"]); t.links.new(out, two.inputs[6]); t.links.new(other.outputs["Color"], two.inputs[7])
            tone = t.nodes.new("ShaderNodeHueSaturation"); tone.inputs["Saturation"].default_value = 0.9
            t.links.new(patches(110.0, 0.35, 0.65, 0.62 * spec.get("dim", 1.0), 1.12 * spec.get("dim", 1.0)), tone.inputs["Value"]); t.links.new(two.outputs[2], tone.inputs["Color"]); out = tone.outputs["Color"]
        t.links.new(out, b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.85
        _fm[key] = m; return m
    _gw = []
    def ground_world():
        """The ground's colour image on any surface, by its place in the world (as the ground's own uv), shaded as the
        ground is."""
        if _gw: return _gw[0]
        m = bpy.data.materials.new("ground_world"); m.use_nodes = True
        t = m.node_tree; b = t.nodes["Principled BSDF"]
        geo = t.nodes.new("ShaderNodeNewGeometry"); sep = t.nodes.new("ShaderNodeSeparateXYZ")
        t.links.new(geo.outputs["Position"], sep.inputs["Vector"])
        size = N * c
        mu = t.nodes.new("ShaderNodeMath"); mu.operation = "DIVIDE"; mu.inputs[1].default_value = size
        t.links.new(sep.outputs["X"], mu.inputs[0])
        mv = t.nodes.new("ShaderNodeMath"); mv.operation = "MULTIPLY_ADD"; mv.inputs[1].default_value = 1 / size; mv.inputs[2].default_value = 1.0
        t.links.new(sep.outputs["Y"], mv.inputs[0])
        uvv = t.nodes.new("ShaderNodeCombineXYZ"); t.links.new(mu.outputs[0], uvv.inputs["X"]); t.links.new(mv.outputs[0], uvv.inputs["Y"])
        im = t.nodes.new("ShaderNodeTexImage"); im.image = tex.image; im.extension = "EXTEND"
        t.links.new(uvv.outputs["Vector"], im.inputs["Vector"]); t.links.new(im.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = S["rough"]
        _gw.append(m); return m
    leafy_ = {}
    def vegetation(path):
        """A tree, bush or plant: by its name, or (Forever's new models have only numbers for names) by its textures:
        one with many cut-out pixels whose colour is mostly green is leaves."""
        if path in leafy_: return leafy_[path]
        name = os.path.basename(path).lower()
        found = any(k in name for k in S.get("skip", ("tree", "bush", "shrub", "canopy", "fern", "palm", "willow", "foliage",
                                                      "plant", "pine", "oak", "seaweed", "grass", "lilypad", "reed", "vine",
                                                      "butterfl", "firefl", "flower", "leaf", "ivy", "kelp",
                                                      # plants with other names, and things not to be drawn from above
                                                      # (birds, insects, webs, drips), once caught by their textures
                                                      "cattail", "shurb", "hedge", "cactus", "wheat", "corn", "bramble",
                                                      "lillypad", "coral", "crop", "melon", "root", "stick",
                                                      "branch", "stump", "log", "web", "bird", "insect", "drip",
                                                      "lightning")))
        meta = os.path.splitext(path)[0] + ".json"
        # (mushrooms are not on the list: scatter.py plants no mushrooms in their place, so the Plaguelands' great
        # mushrooms were lost, note 44; drawn as the game's models they stand where the game has them)
        # by textures only for models with numbers for names: a named one is judged by its name, as one leafy texture
        # among several (Dark Shire's statue has a bush in a planter) left whole statues out (note 39)
        numbered = os.path.splitext(name)[0].replace("_", "").isdigit()
        if not found and numbered and os.path.exists(meta):
            try:
                import json as _j
                for t in _j.load(open(meta, encoding="utf-8")).get("textures", []):
                    png = os.path.normpath(os.path.join(os.path.dirname(path), t.get("fileNameExternal", "")))
                    if not png.lower().endswith(".png") or not os.path.exists(png): continue
                    # read with Blender's own loader (its Python has no image library)
                    bimg = bpy.data.images.load(png, check_existing=True)
                    wd, ht = bimg.size
                    px_ = np.empty(wd * ht * 4, np.float32); bimg.pixels.foreach_get(px_)
                    im = px_.reshape(ht, wd, 4)[::max(1, ht // 64), ::max(1, wd // 64)] * 255
                    cut = (im[..., 3] < 128).mean()
                    seen = im[..., 3] >= 128
                    if seen.any():
                        r_, g_, b_ = (im[..., k][seen].mean() for k in range(3))
                        if cut > 0.15 and g_ > r_ * 0.95 and g_ > b_:
                            found = True; break
            except Exception as e:
                print("cannot read", meta, e)
        leafy_[path] = found
        return found
    fire_of = {}
    def glow_cards(path):
        """The materials of a small model that the game adds onto what is behind them (blending 3 and up): the glow round a
        fire or a lamp, with the colour the game gives each. wow.export's OBJ names only their pictures; its JSON has both."""
        try:
            m_ = json.load(open(os.path.splitext(path)[0] + ".json", encoding="utf-8")); out = {}
            for u_ in m_.get("skin", {}).get("textureUnits", []):
                if m_["materials"][u_["materialIndex"]]["blendingMode"] < 3: continue
                c_ = (1.0, 1.0, 1.0)
                try: c_ = tuple(float(v) for v in m_["colors"][u_["colorIndex"]]["color"]["values"][0][0][:3])
                except (KeyError, IndexError, TypeError): pass
                out[m_["textures"][m_["textureCombos"][u_["textureComboIndex"]]]["mtlName"].lower()] = c_
            return out
        except (OSError, KeyError, IndexError, ValueError): return {}
    def alight(path, made):
        """Those cards made light, not black sheets; and a fire or torch given a flame, which in the game is made of
        particles, with a warm light over it (place)."""
        nm = os.path.basename(path).lower(); glows = glow_cards(path); pts = []
        fire = re.search(r"campfire|bonfire|firepit|brazier|torch|cookfire|fireplace", nm) and not re.search(r"dead|unlit|empty|holder", nm)
        for o in made:
            if o.type != "MESH": continue
            for i, m in enumerate(o.data.materials):
                if not m or re.sub(r"\.\d+$", "", m.name.lower()) not in glows or not m.use_nodes: continue
                pts += [o.matrix_world @ o.data.vertices[v].co for p in o.data.polygons if p.material_index == i for v in p.vertices]
                img = next((n for n in m.node_tree.nodes if n.type == "TEX_IMAGE"), None)
                if not img: continue
                t = m.node_tree; out = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL")
                e = t.nodes.new("ShaderNodeEmission"); e.inputs["Strength"].default_value = 2.5
                mx = t.nodes.new("ShaderNodeMixRGB"); mx.blend_type = "MULTIPLY"; mx.inputs["Fac"].default_value = 1.0
                mx.inputs["Color2"].default_value = (*(v ** 2.2 for v in glows[re.sub(r"\.\d+$", "", m.name.lower())]), 1)
                t.links.new(img.outputs["Color"], mx.inputs["Color1"]); t.links.new(mx.outputs["Color"], e.inputs["Color"])
                tr = t.nodes.new("ShaderNodeBsdfTransparent"); ad = t.nodes.new("ShaderNodeAddShader")
                t.links.new(tr.outputs[0], ad.inputs[0]); t.links.new(e.outputs[0], ad.inputs[1]); t.links.new(ad.outputs[0], out.inputs["Surface"])
                m.cycles.emission_sampling = "NONE"
        if not fire: return []
        body = [o.matrix_world @ Vector(b) for o in made if o.type == "MESH" for b in o.bound_box]
        if not body: return []
        torch = "torch" in nm
        lo = Vector([min(p[k] for p in body) for k in range(3)]); hi = Vector([max(p[k] for p in body) for k in range(3)])
        at = sum(pts, Vector()) / len(pts) if pts else Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, hi.z))
        size = 0.45 if torch else max(0.7, min(1.4, 0.35 * max(hi.x - lo.x, hi.y - lo.y))) if "brazier" not in nm else 0.8
        base = at.z - (0.2 if torch else size * 0.5)
        hue = next((h for h in ("purple", "blue", "green") if h in nm), "")
        key = ("torch" if torch else "fire") + hue
        if key not in bpy.data.lights:
            ld = bpy.data.lights.new(key, "POINT"); ld.energy = (400.0 if torch else 1300.0) * S.get("fire_power", 6.0); ld.color = HUES[hue][0]; ld.shadow_soft_size = 0.8
        fire_of[path] = (Vector((at.x, at.y, base + size * 2.7)), bpy.data.lights[key], Vector((at.x, at.y, base)), size * (1.35 if torch else 1.5), hue)
        return []
    # fire of other colours, by the model's name: its light, and how far round the colour wheel the pictures are turned
    HUES = {"": ((1.0, 0.42, 0.12), 0.5), "purple": ((0.62, 0.22, 1.0), 0.21), "blue": ((0.2, 0.5, 1.0), 0.03), "green": ((0.35, 1.0, 0.15), 0.72)}
    def flame_card(n, seen=2.0, kind="flame", hue=""):
        """A picture of simulated fire (flame_sim.py, flames/) on a card, its foot at the card's origin: light, so it throws
        no shadow, and lights nothing itself (the point light over it does)."""
        kind += hue
        if f"{kind}{n}" in bpy.data.meshes: return bpy.data.meshes[f"{kind}{n}"]
        me = bpy.data.meshes.new(f"{kind}{n}")
        me.from_pydata([(-1.5, -0.72, 0), (1.5, -0.72, 0), (1.5, 2.88, 0), (-1.5, 2.88, 0)], [], [(0, 1, 2, 3)])
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", (0, 0, 1, 0, 1, 1, 0, 1))
        m = bpy.data.materials.new(f"{kind}{n}"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); N_ = t.nodes.new; L_ = t.links.new
        im = N_("ShaderNodeTexImage"); im.extension = "CLIP"
        im.image = bpy.data.images.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), "flames", f"{n}.png"), check_existing=True)
        e = N_("ShaderNodeEmission"); e.inputs["Strength"].default_value = seen; tr = N_("ShaderNodeBsdfTransparent"); mx = N_("ShaderNodeMixShader"); out = N_("ShaderNodeOutputMaterial")
        hs = N_("ShaderNodeHueSaturation"); hs.inputs["Hue"].default_value = HUES[hue][1]
        L_(im.outputs["Color"], hs.inputs["Color"]); L_(hs.outputs["Color"], e.inputs["Color"]); L_(im.outputs["Alpha"], mx.inputs[0]); L_(tr.outputs[0], mx.inputs[1]); L_(e.outputs[0], mx.inputs[2]); L_(mx.outputs[0], out.inputs["Surface"])
        m.cycles.emission_sampling = "NONE"; me.materials.append(m)
        return me
    def halo_card(hue=""):
        """The glow in the air round a fire: a soft round of its light, added to what is behind it."""
        nm_ = "flamehalo" + hue
        if nm_ in bpy.data.meshes: return bpy.data.meshes[nm_]
        me = bpy.data.meshes.new(nm_); me.from_pydata([(-4, -4, 0), (4, -4, 0), (4, 4, 0), (-4, 4, 0)], [], [(0, 1, 2, 3)])
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", (-1, -1, 1, -1, 1, 1, -1, 1))
        m = bpy.data.materials.new(nm_); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); N_ = t.nodes.new; L_ = t.links.new
        uv = N_("ShaderNodeUVMap"); ln = N_("ShaderNodeVectorMath"); ln.operation = "LENGTH"
        mr = N_("ShaderNodeMapRange"); mr.inputs["From Min"].default_value = 1.0; mr.inputs["From Max"].default_value = 0.0
        pw = N_("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = 3.0
        ml = N_("ShaderNodeMath"); ml.operation = "MULTIPLY"; ml.inputs[1].default_value = S.get("fire_halo", 0.5)
        e = N_("ShaderNodeEmission"); e.inputs["Color"].default_value = (*(v ** 1.4 for v in HUES[hue][0]), 1); tr = N_("ShaderNodeBsdfTransparent"); ad = N_("ShaderNodeAddShader"); out = N_("ShaderNodeOutputMaterial")
        L_(uv.outputs[0], ln.inputs[0]); L_(ln.outputs["Value"], mr.inputs["Value"]); L_(mr.outputs[0], pw.inputs[0]); L_(pw.outputs[0], ml.inputs[0])
        L_(ml.outputs[0], e.inputs["Strength"]); L_(tr.outputs[0], ad.inputs[0]); L_(e.outputs[0], ad.inputs[1]); L_(ad.outputs[0], out.inputs["Surface"])
        m.cycles.emission_sampling = "NONE"; me.materials.append(m)
        return me
    def obj_model(path, cutout=False, tint=None):
        if path not in models:
            cut_ = CITY.get("cut") and os.path.basename(path).lower() == CITY["model"].lower()
            try:
                # into a scene of its own, emptied each time: Blender goes over the whole scene it loads into at every
                # import, and over thousands of placed objects, hundreds of times, that was most of a render's time
                if "loading" not in bpy.data.scenes: bpy.data.scenes.new("loading")
                ls_ = bpy.data.scenes["loading"]
                with bpy.context.temp_override(scene=ls_, view_layer=ls_.view_layers[0], collection=ls_.collection):
                    bpy.ops.wm.obj_import(filepath=path, use_split_groups=bool(cut_ or ((CITY.get("open") or CITY.get("cave")) and os.path.basename(path).lower() in (CITY["model"].lower(), *CITY.get("models", [])))))
            except Exception as e:
                print("cannot import", path, e); models[path] = None; return None
            made_ = sorted(ls_.objects, key=lambda o: o.name)
            if cut_:
                # a city cut away (S["city"]): only its indoor groups (the WMO's flag 0x2000), not the outdoor shell round
                # them (Ironforge's facade). wow.export names each group's pieces by the group and a batch number.
                meta_ = json.load(open(os.path.splitext(path)[0] + ".json", encoding="utf-8"))
                outdoor = [g_["groupName"].lower() for g_ in meta_.get("groups", [])
                           if not g_.get("flags", 0) & 0x2000 and g_.get("groupName")
                           # (CITY["also"]: outdoor groups that belong all the same, as the Undercity's sewers do)
                           and not any(k in g_["groupName"].lower() for k in CITY.get("also", []))]
                # (a piece is of the longest group name it starts with: Gnomeregan's outdoor "entrance" is not its hall, "entrance01")
                all_ = sorted({g_["groupName"].lower() for g_ in meta_.get("groups", []) if g_.get("groupName")}, key=len, reverse=True)
                def group_of(nm): return next((g_ for g_ in all_ if re.search(r"(^|_)" + re.escape(g_) + r"\d*(\.\d+)?$", nm)), "")
                gone = [o for o in made_ if o.type == "MESH" and group_of(o.name.lower()) in outdoor]
                for o in gone: bpy.data.objects.remove(o, do_unlink=True)
                made_ = [o for o in made_ if o not in gone]
                if CITY.get("only"):
                    # one level of a city by itself: these groups, and of them what lies over a height in the model's yards
                    import bmesh
                    gone += (off_ := [o for o in made_ if o.type == "MESH" and not re.search(CITY["only"], group_of(o.name.lower()))])
                    for o in off_: made_.remove(o); bpy.data.objects.remove(o, do_unlink=True)
                    for o in [o for o in made_ if o.type == "MESH"]:
                        bm = bmesh.new(); bm.from_mesh(o.data); low_ = [f for f in bm.faces if max((o.matrix_world @ v.co).z for v in f.verts) < CITY["over"]]
                        for x0_, y0_, x1_, y1_, z0_, (cx_, cy_, r_), *of_ in CITY.get("off", []):
                            if of_[1:] and not re.search(of_[1], group_of(o.name.lower())): continue
                            # (a front with no room behind it, over other rooms: a box, how high from, outside a circle, and of which materials)
                            mine_ = {i_ for i_, m_ in enumerate(o.data.materials) if m_ and re.search(of_[0], m_.name.lower())} if of_ else None
                            if of_[1:]:
                                # (with a group named too, cut along the box and the circle: by whole faces the big ones were left standing out in spikes)
                                Mo_ = o.matrix_world; Mb_ = Mo_.inverted(); Mn_ = Mo_.to_3x3().transposed(); own_f = lambda f: f.is_valid and f not in low_ and f.material_index in mine_
                                def split_(fs, at_, no_):
                                    if fs: bmesh.ops.bisect_plane(bm, geom=list({e for f in fs for e in (f, *f.edges, *f.verts)}), plane_co=Mb_ @ Vector(at_), plane_no=(Mn_ @ Vector(no_)).normalized())
                                def spans_(f, no_, d_): s_ = [(Mo_ @ v.co).dot(Vector(no_)) - d_ for v in f.verts]; return min(s_) < -.01 and max(s_) > .01
                                for no_, d_ in (((1, 0, 0), x0_), ((1, 0, 0), x1_), ((0, 1, 0), y0_), ((0, 1, 0), y1_), ((0, 0, 1), z0_)): split_([f for f in bm.faces if own_f(f) and spans_(f, no_, d_)], [q * d_ for q in no_], no_)
                                def far_v(v): q = Mo_ @ v.co; return math.hypot(q.x - cx_, q.y - cy_)
                                for f in [f for f in bm.faces if own_f(f) and min(map(far_v, f.verts)) < r_ - .05 and max(map(far_v, f.verts)) > r_ + .05]:
                                    if not f.is_valid: continue
                                    q = Mo_ @ f.calc_center_median(); u_ = Vector((q.x - cx_, q.y - cy_, 0)).normalized(); split_([f], Vector((cx_, cy_, 0)) + u_ * r_, u_)
                            low_ += [f for f in bm.faces if f not in low_ and (mine_ is None or f.material_index in mine_) and (lambda q: x0_ < q.x < x1_ and y0_ < q.y < y1_ and q.z > z0_ and math.hypot(q.x - cx_, q.y - cy_) > r_)(o.matrix_world @ f.calc_center_median())]
                        if low_: bmesh.ops.delete(bm, geom=low_, context="FACES"); bm.to_mesh(o.data)
                        bm.free()
                    for o in [o for o in made_ if o.type == "MESH" and not len(o.data.vertices)]: made_.remove(o); bpy.data.objects.remove(o, do_unlink=True)
                print("city cut away:", len(gone), "outdoor pieces left out of", os.path.basename(path), outdoor[:8])
            if CITY.get("past") and os.path.basename(path).lower() == CITY["model"].lower():
                # what the game sets out of reach past a portal, for a backdrop: every face that goes over all the lines
                # (each x, y, how far, in the model's yards)
                import bmesh
                lines_ = CITY["past"]
                for o in [o for o in made_ if o.type == "MESH"]:
                    bm = bmesh.new(); bm.from_mesh(o.data); at_ = [o.matrix_world @ v.co for v in bm.verts]
                    over = [f for f in bm.faces if any(all(at_[v.index].x * a_ + at_[v.index].y * b_ > c_ for a_, b_, c_ in lines_) for v in f.verts)]
                    if over: bmesh.ops.delete(bm, geom=over, context="FACES"); bm.to_mesh(o.data)
                    bm.free()
                for o in [o for o in made_ if o.type == "MESH" and not len(o.data.vertices)]: made_.remove(o); bpy.data.objects.remove(o, do_unlink=True)
            # A building's materials the game cuts out by their texture's alpha (blendMode 1: leaves, vines, grates), by
            # the model's own list: drawn solid, the leaves of Hyjal's great tree were black-backed sheets (note 58)
            cut_out_ = set()
            if not cutout and os.path.exists(os.path.splitext(path)[0] + ".json"):
                try:
                    mj_ = json.load(open(os.path.splitext(path)[0] + ".json", encoding="utf-8"))
                    tn_ = {t_["fileDataID"]: t_.get("mtlName") for t_ in mj_.get("textures", [])}
                    # (one texture can serve both a cut-out and a solid material: then it stays solid)
                    solid_ = {tn_.get(q_.get("texture1")) for q_ in mj_.get("materials", []) if q_.get("blendMode", 0) == 0}
                    cut_out_ = {tn_.get(q_.get("texture1")) for q_ in mj_.get("materials", []) if q_.get("blendMode", 0) == 1} - solid_ - {None}
                except (ValueError, KeyError): pass
            for o in made_:
                for m in (o.data.materials if o.type == "MESH" else []):
                    if m and m.use_nodes:
                        b = m.node_tree.nodes.get("Principled BSDF")
                        img = next((n for n in m.node_tree.nodes if n.type == "TEX_IMAGE"), None)
                        if b and img:
                            # Only props' textures cut out by their alpha (fences, banners); a building's texture
                            # keeps other things there (shine, glow), and as see-through it turns the walls to glass.
                            # (but a building's own trees, Darnassus' great crowns, have leaf cards as any tree's: drawn
                            # solid they were black sheets)
                            leaf_ = re.search(r"treebranch|leaves|canopy|foliage", os.path.basename(img.image.filepath if img.image else "").lower())
                            if cutout or leaf_ or re.sub(r"\.\d+$", "", m.name) in cut_out_:
                                m.node_tree.links.new(img.outputs["Alpha"], b.inputs["Alpha"])
                            else:
                                # ignore the alpha channel entirely: no see-through, and no colour darkened by it
                                for l in list(m.node_tree.links):
                                    if l.to_socket == b.inputs["Alpha"]: m.node_tree.links.remove(l)
                                b.inputs["Alpha"].default_value = 1.0
                                if img.image: img.image.alpha_mode = "CHANNEL_PACKED"
                            b.inputs["Roughness"].default_value = 0.8
                            own_ = OWN_LEAVES.get(os.path.basename(path).lower())
                            if own_ and re.sub(r"\.\d+$", "", m.name) in own_[0] and "lit" not in m: lit_leaves(m, *own_[1:]); m["lit"] = 1
                            nm_ = (img.image.filepath if img.image else "").lower()
                            # (a city cut away: its slime glows too, the Undercity's canals; not a floor stained with it)
                            slime_ = bool(CITY.get("cut")) and "slime" in os.path.basename(nm_) and "floor" not in os.path.basename(nm_)
                            if slime_ or any(k in os.path.basename(nm_) for k in ("lava", "magma", "molten")):
                                # a model's own lava (Blackrock Mountain's pools): darker, and giving out light, as
                                # the ground's lava is, so it glows on the rock round it
                                dk = m.node_tree.nodes.new("ShaderNodeMixRGB"); dk.blend_type = "MULTIPLY"
                                dk.inputs["Fac"].default_value = 1.0
                                dk.inputs["Color2"].default_value = (*(CITY.get("slime_tint", (0.55, 1.0, 0.25)) if slime_ else S.get("model_lava_tint", (0.7, 0.32, 0.22))), 1)
                                m.node_tree.links.new(img.outputs["Color"], dk.inputs["Color1"])
                                m.node_tree.links.new(dk.outputs["Color"], b.inputs["Emission Color"])
                                b.inputs["Emission Strength"].default_value = float(CITY.get("slime_glow", 3.0)) if slime_ else S.get("lava_glow", 1.0)
                                b.inputs["Base Color"].default_value = (0, 0, 0, 1)
                                for l in list(m.node_tree.links):
                                    if l.to_socket == b.inputs["Base Color"]: m.node_tree.links.remove(l)
                                if slime_:
                                    # seen at its own strength, so it stays green, but throwing far more light on what
                                    # is round it: at one strength for both it either bleached or lit nothing
                                    lp_ = m.node_tree.nodes.new("ShaderNodeLightPath"); mr_ = m.node_tree.nodes.new("ShaderNodeMapRange")
                                    mr_.inputs["To Min"].default_value = float(CITY.get("slime_light", 20.0))
                                    mr_.inputs["To Max"].default_value = float(CITY.get("slime_glow", 3.0))
                                    m.node_tree.links.new(lp_.outputs["Is Camera Ray"], mr_.inputs["Value"])
                                    m.node_tree.links.new(mr_.outputs["Result"], b.inputs["Emission Strength"])
                            if tint:
                                # our scattered trees toned to sit with the ground: darker, a little less saturated
                                hsv = m.node_tree.nodes.new("ShaderNodeHueSaturation")
                                hsv.inputs["Saturation"].default_value = tint[0]; hsv.inputs["Value"].default_value = tint[1]
                                m.node_tree.links.new(img.outputs["Color"], hsv.inputs["Color"])
                                m.node_tree.links.new(hsv.outputs["Color"], b.inputs["Base Color"])
                o.hide_render = True; o.hide_viewport = True
            models[path] = [o for o in made_ if o.type == "MESH"]
            if cutout: flame_ = alight(path, made_)
            else: flame_ = []
            for o in made_:
                M_ = o.matrix_world.copy(); ls_.collection.objects.unlink(o); o.matrix_world = M_
            models[path] += flame_
            for o in models[path]: o["file"] = path
        return models[path]
    count = 0
    pad = 0.6 * TILE_ + abs(math.tan(math.radians(S["tilt"]))) * S.get("high", 400) * S["exag"]   # a margin, more for a steep view's lean
    view_e = (vx * TILE_ - pad, (vx + vw) * TILE_ + pad)
    view_n = (-(vy + vh) * TILE_ - pad, -vy * TILE_ + pad)
    if S.get("yaw"):
        view_e = (-1e9, 1e9); view_n = (-1e9, 1e9)
    bare_ = {}; bare_mats = {}
    def without_leaves(path, parts):
        """A tree of the game's with its leaves off (S["game_trees"] "bare"): copies of its parts, their cards' pictures
        changed by leafless.py. The forests we plant use some of the same models and keep theirs."""
        if path in bare_: return bare_[path]
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))) if os.path.dirname(os.path.abspath(__file__)) not in sys.path else None
        import leafless
        def pixels(img):
            w_, h_ = img.size; a_ = np.empty(w_ * h_ * 4, np.float32); img.pixels.foreach_get(a_)
            return a_.reshape(h_, w_, 4)[::-1]                                   # Blender's first row is the bottom one
        def bare_mat(m):
            if m.name in bare_mats: return bare_mats[m.name]
            node = next((n for n in m.node_tree.nodes if n.type == "TEX_IMAGE"), None) if m.use_nodes else None
            new = None
            if node and node.image and node.image.size[0]:
                twig = pixels(bpy.data.images.load(os.path.join(root, leafless.TWIG), check_existing=True))
                new = leafless.bare(os.path.basename(node.image.filepath), pixels(node.image), twig)
            m2 = m
            if new is not None:
                m2 = m.copy(); im2 = bpy.data.images.new(node.image.name + "_bare", new.shape[1], new.shape[0], alpha=True)
                im2.pixels.foreach_set(np.ascontiguousarray(new[::-1], np.float32).reshape(-1)); im2.update()
                for n in m2.node_tree.nodes:
                    if n.type == "TEX_IMAGE" and n.image == node.image: n.image = im2
            bare_mats[m.name] = m2
            return m2
        out = []
        for o in parts:
            o2 = o.copy(); o2.data = o.data.copy(); scene.collection.objects.link(o2); o2.hide_render = True; o2.hide_viewport = True
            for i, m in enumerate(o2.data.materials):
                if m: o2.data.materials[i] = bare_mat(m)
            out.append(o2)
        bare_[path] = out
        return out
    _fx = {}
    def effect(path):
        """A light effect, not a thing: every material blended or added onto what is behind it (wow.export's
        blendingMode 2 and up: fog, light beams, glows). Drawn as solid they are black shapes, so they are left out."""
        if path not in _fx:
            # particle emitters too: their only shape is a placeholder box (Blackrock's lava splash, a blue cube)
            found = "particle" in path.lower()
            meta = os.path.splitext(path)[0] + ".json"
            if not found and os.path.exists(meta):
                try:
                    import json as _j
                    modes = [m.get("blendingMode") for m in _j.load(open(meta, encoding="utf-8")).get("materials", []) if isinstance(m, dict)]
                    found = bool(modes) and all(isinstance(v, int) and v >= 2 for v in modes)
                except Exception as e:
                    print("cannot read", meta, e)
            _fx[path] = found
        return _fx[path]
    _gt = {}
    def great_tree(path):
        """A great tree made as a building: "tree" in its name (the world tree), or textured mostly from the game's
        trees folder (Forever's night elf great trees have only numbers for names)."""
        if path not in _gt:
            # the night elf grove's great tree by the moonwell in Redridge stands whole and was missed (note 24)
            if os.path.basename(path).lower() in KEEP_GREAT_TREES:
                _gt[path] = False
                return False
            found = "tree" in os.path.basename(path).lower()
            meta = os.path.splitext(path)[0] + ".json"
            if not found and os.path.exists(meta):
                try:
                    import json as _j
                    tex = _j.load(open(meta, encoding="utf-8")).get("textures", [])
                    tex = [t for t in tex if isinstance(t, dict)]
                    trees = sum(bool(re.search(r"[\\/]trees[\\/]", str(t.get("fileNameExternal", "")).lower())) for t in tex)
                    found = bool(tex) and trees / len(tex) > 0.4      # a city's park trees are one texture of hundreds
                except Exception as e:
                    print("cannot read", meta, e)
            _gt[path] = found
        return _gt[path]
    _ext = {}
    def extent(path):
        """A model's largest size across, from its OBJ's corners (yards, unscaled)."""
        if path not in _ext:
            lo, hi = [1e9] * 3, [-1e9] * 3
            try:
                with open(path) as f_:
                    for line in f_:
                        if line.startswith("v "):
                            v_ = line.split()
                            for k_ in range(3):
                                q_ = float(v_[k_ + 1]); lo[k_] = min(lo[k_], q_); hi[k_] = max(hi[k_], q_)
            except OSError:
                pass
            _ext[path] = max(0.0, max(hi[k_] - lo[k_] for k_ in range(3)))
        return _ext[path]
    fires_lit = []
    in_city = [False, ""]                   # placing the city's own model or its props (S["city"]): marked, to keep when cut
    growing = [False]                    # what is placed is one of a city's own plants
    def place(parts, M, lamp=False, roof=False, ghost=False):
        f_ = fire_of.get(parts[0].get("file")) if parts else None
        if f_ and not CITY.get("cut"):             # (a city cut away has lights of its own: city_lamps)
            lo = bpy.data.objects.new("fire", f_[1]); lo.location = M @ f_[0]; lo.visible_glossy = False; scene.collection.objects.link(lo); fires_lit.append(lo)
            # its flame faces the camera, and stands a little towards it, clear of its own logs; which of the pictures, and
            # which way round, by where it stands, so neighbours differ and a block drawn again is the same
            foot = M @ f_[2]; k_ = int(abs(foot.x) * 7 + abs(foot.y) * 13); s_ = f_[3] * M.to_scale().x
            V_ = Euler((math.radians(S["tilt"]), 0, math.radians(S.get("yaw", 0))), "XYZ").to_matrix().to_4x4()
            fo = bpy.data.objects.new("flame", flame_card(k_ % 4, hue=f_[4])); scene.collection.objects.link(fo)
            fo.matrix_world = Matrix.Translation(foot) @ V_ @ Matrix.Translation((0, 0, 2.0 * s_)) @ Matrix.Diagonal((-s_ if k_ // 4 % 2 else s_, s_, s_, 1))
            fo.visible_shadow = fo.visible_diffuse = fo.visible_glossy = False
            if ghost: fo.hide_render = True
            # what water shows of it: the flame upright at its own place (the lamp would be a bright disc there, and the card
            # above stands off from where the fire is), brighter, as water seen from so high gives back little
            fw = bpy.data.objects.new("flamewater", flame_card(k_ % 4, S.get("fire_mirror", 30.0), "flamewater", f_[4])); scene.collection.objects.link(fw)
            fw.matrix_world = Matrix.Translation(foot) @ Euler((math.radians(90), 0, math.radians(S.get("yaw", 0))), "XYZ").to_matrix().to_4x4() @ Matrix.Diagonal((-s_ if k_ // 4 % 2 else s_, s_ * 1.4, s_, 1))
            fw.visible_camera = fw.visible_shadow = fw.visible_diffuse = fw.visible_transmission = False; fw.hide_render = ghost
            if S.get("fire_halo", 0.5):
                ho = bpy.data.objects.new("flamehalo", halo_card(f_[4])); scene.collection.objects.link(ho); ho.hide_render = ghost
                ho.matrix_world = Matrix.Translation(foot) @ V_ @ Matrix.Translation((0, 0.5 * s_, 3.0 * s_)) @ Matrix.Diagonal((s_, s_, s_, 1))
                ho.visible_shadow = ho.visible_diffuse = ho.visible_glossy = False
        for o in parts:
            ob = bpy.data.objects.new("m", o.data)
            ob.matrix_world = M @ o.matrix_world
            scene.collection.objects.link(ob)
            if ghost: ghosts.append(ob); ob["tree"] = 1
            if in_city[0]: ob["city"] = in_city[0]; ob["of"] = in_city[1]
            if roof: ob["roof"] = 1
            if growing[0]: ob["plant"] = 1
            if lamp: ob["lamp"] = 1; ob.visible_shadow = False     # its light shines out of it (city_lamps)          # 2: a piece of the city's own model, 1: one of its props
    def building_props(wmo_path, M_wmo):
        """A building's own props (its WMO set, wow.export's <model>_ModelPlacementInformation.csv beside it): each at
        its spot inside the building, turned by its quaternion, as the add-on places them."""
        n = 0
        was_city = in_city[0]; in_city[0] = 1 if was_city else 0      # a city's props, marked apart from its own pieces
        sets = os.path.splitext(wmo_path)[0] + "_ModelPlacementInformation.csv"
        if not os.path.exists(sets): return 0
        sbase = os.path.dirname(sets)
        bare_ = os.path.splitext(wmo_path)[0] + ".bare.json"; bare_ = set(json.load(open(bare_))) if os.path.exists(bare_) else ()        # (trees under roofs the game has not: stormwind.py)
        cut_ = os.path.splitext(wmo_path)[0] + ".cuts.json"; way_ = [z_ for z_ in CITY.get("open") or [] if z_.get("sections")] if was_city and os.path.exists(cut_) else []          # (and those that would grow up through an open room's cut stone)
        for c_ in json.load(open(cut_)) if way_ else []:
            if any(re.search(z_.get("only", ""), c_["room"]) and not (z_.get("but") and re.search(z_["but"], c_["room"])) for z_ in way_): bare_ = {*bare_, *c_.get("plants", ())}
        for i_d, d in enumerate(csv.DictReader(open(sets, encoding="utf-8"), delimiter=";")):
            if i_d in bare_: continue
            p_ = os.path.normpath(os.path.join(sbase, d["ModelFile"]))
            q = Quaternion((float(d["RotationW"]), float(d["RotationX"]), float(d["RotationY"]), float(d["RotationZ"])))
            sd = float(d["ScaleFactor"] or 1)
            Md = M_wmo @ Matrix.Translation((float(d["PositionX"]), float(d["PositionY"]), float(d["PositionZ"]))) @ q.to_matrix().to_4x4() @ Matrix.Diagonal((sd, sd, sd, 1))
            # a city's lanterns, torches and candles (and its fires, effects left out) light it from inside: their spots
            # are kept for lights (city_lamps), their models cast no shadow over their own light
            lamp = bool(was_city) and any(k in os.path.basename(p_).lower() for k in LAMPS) and "firework" not in os.path.basename(p_).lower()
            if lamp: city_lamps.append(tuple(Md.translation))
            # (CITY["plants"]: the city's own trees, bushes and planters are drawn too, but for what flies or drips and the one-sided trees it
            # stands behind its walls to look like a wood)
            green = vegetation(p_); low_n = os.path.basename(p_).lower()
            if green and not (was_city and CITY.get("plants") and not re.search(r"facade|butterfl|firefl|web|bird|insect|drip|lightning", low_n)) or effect(p_): continue
            # steam, smoke and emitters are effects whatever their blending (Ironforge's lava steam stood as grey crumple)
            # (and lava's bubbles are flat red blobs from above)
            if any(k in os.path.basename(p_).lower() for k in ("steam", "smoke", "emitter", "lavabubble")): continue
            parts_ = obj_model(p_, cutout=True, tint=None if not green or re.search(r"planter|cloak", low_n) else (0.9, 1.05) if "bush" in low_n else S.get("fill_tint", (0.8, 0.72)))
            if not parts_: continue
            growing[0] = green
            place(parts_, Md, lamp=lamp, roof=bool(was_city) and "roof" in os.path.basename(p_).lower()); n += 1; growing[0] = False
        in_city[0] = was_city
        return n
    props = 0
    effects_at = []
    LAMPS = ("lantern", "torch", "candle", "lamp", "brazier", "sconce", "chandelier", "spotlight", "fire", "lavapot")
    city_lamps = []
    files = [(f, True) for f in glob.glob(f"{root}/maps/{S.get('map', 'azeroth')}/adt_*_ModelPlacementInformation.csv")]
    files += [(f, False) for f in S.get("extra_csv", [])]            # our own scattered trees and rocks (scatter.py)
    placed_ids = set()
    FILLED = np.load(f"{folder}/filled.npy") if os.path.exists(f"{folder}/filled.npy") else None
    for f, skip_veg in files:
        base = os.path.dirname(f)
        for row in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
            if row["Type"] not in ("m2", "wmo"): continue
            # a model across several tiles is listed in each of their lists: placed once, by its unique id
            uid = (row["Type"], row.get("ModelId") or "")
            if uid[1] and uid[1] != "0":
                if uid in placed_ids: continue
                placed_ids.add(uid)
            # Trees, bushes and plants are left to the ground's own painted forest: as models they read as solid blobs.
            model_path = os.path.normpath(os.path.join(base, row["ModelFile"]))
            # a city cut away keeps nothing but the city (and its own props, placed with it): nothing else is loaded
            if CITY.get("cut") and os.path.basename(model_path).lower() != CITY["model"].lower(): continue
            if CITY.get("cut") and CITY.get("uid") and uid[1] != CITY["uid"]: continue
            # S["game_trees"]: the game's own trees and bushes stand where it places them, their leaves cut out by alpha and
            # toned as our scattered trees are (grass, flowers and the like still left out: specks from above)
            own_tree = False
            # S["wooded"]: places whose every tree and plant is drawn, leaves and all, whatever game_trees says elsewhere
            # (Teldrassil): map tiles, x and y from and to. With "trees_below" only those standing lower than that (yards): people
            # walk all over its crown, where trees would hide where a journey went, but not round its foot and roots
            wooded = any(w_["map"] == S.get("map") and w_["x"][0] < float(row["PositionX"]) / TILE_ < w_["x"][1] and w_["y"][0] < float(row["PositionZ"]) / TILE_ < w_["y"][1]
                         for w_ in S.get("wooded", []))
            trees_ = all(float(row["PositionY"]) < w_.get("trees_below", 1e9) for w_ in S.get("wooded", []))
            # (S["clearing"], map tiles x0, y0, x1, y1: but no tall ones there, a city seen close up under its canopy)
            cl_ = S.get("clearing")
            if wooded and cl_ and cl_[0] < float(row["PositionX"]) / TILE_ < cl_[2] and cl_[1] < float(row["PositionZ"]) / TILE_ < cl_[3] \
                    and row["Type"] == "m2" and vegetation(model_path) and extent(model_path) * float(row["ScaleFactor"] or 1) > 25: cleared = True
            else: cleared = False
            if skip_veg and row["Type"] == "m2" and FILLED is not None and vegetation(model_path):          # (what grew in a pit since filled: its top would stand out of the new ground)
                i_, j_ = (int(v_ / (N * c) * FILLED.shape[0]) for v_ in (float(row["PositionX"]) - c0 * TILE_, float(row["PositionZ"]) - r0 * TILE_))
                if 0 <= i_ < FILLED.shape[1] and 0 <= j_ < FILLED.shape[0] and (FILLED[j_, i_] == 255 or FILLED[j_, i_] and "browntree" in model_path.lower()): continue          # (nor Duskwood's dead trees at its edge)
            if skip_veg and row["Type"] == "m2" and vegetation(model_path):
                nm_t = os.path.basename(model_path).lower()
                numbered_t = os.path.splitext(nm_t)[0].replace("_", "").isdigit()      # Forever's, leafy by its textures
                # ("bushes": only the small plants. Forever's have numbers for names, told from its trees by their size)
                if wooded and trees_: own_tree = not re.search(r"web|bird|insect|drip|lightning|butterfl|firefl|grass|seaweed|kelp", nm_t)
                elif S.get("game_trees") == "bushes":
                    own_tree = bool((numbered_t and extent(model_path) < 8.0) or (re.search(r"bush|shrub|shurb|hedge|fern|plant(?!er)|cactus|flower|reed|cattail|lill?ypad|bramble|wheat|corn|crop|melon", nm_t)
                                and not re.search(r"tree|canopy|root|stump|log|branch|trunk|web|leaf", nm_t)))
                else: own_tree = bool(S.get("game_trees")) and (numbered_t or any(k in nm_t for k in ("tree", "bush", "shrub", "pine", "oak", "palm", "willow", "canopy"))) \
                    and not any(k in nm_t for k in ("root", "stump", "log", "branch", "fallen", "trunk", "leaf", "lilypad"))
                if not own_tree: continue
            # great trees made as buildings (the world tree over Quel'Danil): their leaves are cards cut out by alpha,
            # which buildings ignore, so they would stand as solid shells
            if skip_veg and row["Type"] == "wmo" and great_tree(model_path) and not wooded: continue
            px, py, pz = float(row["PositionX"]), float(row["PositionY"]), float(row["PositionZ"])
            east, north = px - c0 * TILE_, -(pz - r0 * TILE_)
            if row["Type"] == "m2" and effect(model_path):
                # left out, but where it stands is kept (effects.json): lights can be added there later
                if 0 <= east < N * c and -N * c < north <= 0:
                    effects_at.append(dict(model=os.path.basename(model_path), east=round(east, 1), north=round(north, 1),
                                           z=round(py, 1), scale=float(row["ScaleFactor"] or 1)))
                continue
            if not (-TILE_ < east < N * c + TILE_ and -(N * c + TILE_) < north < TILE_): continue
            # only models in or near the view (a close-up need not load the whole block's)
            if not (view_e[0] < east < view_e[1] and view_n[0] < north < view_n[1]): continue
            # small props too small to see at this scale (S["min_size"], yards across): left out, which also saves
            # loading thousands of them for a large view
            if S.get("min_size") and row["Type"] == "m2" and extent(model_path) * float(row["ScaleFactor"] or 1) < S["min_size"]:
                continue
            # (the great trees kept as buildings have leaf cards cut out by alpha, as small models do: drawn solid
            # their crowns stood as hollow shells, notes 24 and 43)
            parts = obj_model(model_path, cutout=row["Type"] == "m2" or os.path.basename(model_path).lower() in KEEP_GREAT_TREES, tint=None if skip_veg and not own_tree else (0.92, 0.95) if wooded
                              else (0.9, 1.4) if FILLED is not None and os.path.basename(model_path).lower() == "elwynnbush09.obj" else S.get("fill_tint", (0.8, 0.72)))          # (its leaves are half as bright as the trees': dark holes in the lawn)
            if not parts: continue
            rx, ry, rz = float(row["RotationX"]), float(row["RotationY"]), float(row["RotationZ"])
            s_ = float(row["ScaleFactor"] or 1)
            if own_tree and not wooded and S.get("game_trees") == "bare":
                if not any(q in os.path.basename(model_path).lower() for q in ("tree", "pine")): continue     # a bush is all leaves
                parts = without_leaves(model_path, parts)
            R = half @ Euler((math.radians(rz), math.radians(rx), math.radians(90 + ry)), "XYZ").to_matrix().to_4x4()
            M = Matrix.Translation((east, north, pz * 0 + py * S["exag"])) @ Matrix.Diagonal((1, 1, up_, 1)) @ R @ Matrix.Diagonal((s_, s_, s_, 1))
            nm_c = os.path.basename(model_path).lower()
            in_city[0] = 2 if CITY and nm_c in (CITY["model"].lower(), *CITY.get("models", [])) and CITY.get("uid") in (None, "", uid[1]) else 0
            in_city[1] = nm_c
            if in_city[0]: CITY_AT.append(M); CITY_PARTS[nm_c] = M
            place(parts, M, ghost=cleared)
            count += 1
            if row["Type"] == "wmo" and S.get("building_props", 1):
                props += building_props(model_path, M)
            in_city[0] = False
    # effects in the block (east, north: yards from the block's top left corner, as the ground's; z: height)
    json.dump(dict(block=S["block"], effects=effects_at), open(f"{folder}/effects.json", "w"))
    # an opened city's slices (sections.py), in a file of their own beside its model
    cuts_ = next((os.path.splitext(k)[0] + ".sections.obj" for k in list(models) if CITY.get("open") and os.path.basename(k).lower() == CITY.get("model", "").lower()), "")
    if CITY_AT and os.path.exists(cuts_):
        had_ = set(scene.objects); in_city[0] = 2; place(obj_model(cuts_), CITY_AT[0]); in_city[0] = 0
        for o in set(scene.objects) - had_: o["opened"] = 1
    print("fires lit:", len(fires_lit)); mark("models"); print("wow.export models placed", count, "and", props, "props inside buildings, from", len([m for m in models.values() if m]), "files")

# A city under the open sky with some of its buildings opened (S["city"]["open"], a list of zones: groups, a pattern for
# the names of the model's groups; plane, the height they are cut at, in the model's own yards; within, a box on the
# model's plan they must stand in; lit, which of the rooms' floors get a soft light over them, with its power, as walls
# keep a low sun out). The city and its land stay as they are, in the sun: only the zone's roofs, upper
# floors and what stands on them go, its walls given a stone top (wall_strips), and the ground
# over its rooms is cut down with them ("lifts": a pattern for pieces that go whole, the outside stormwind.py stands over Stormwind's keep).
if CITY.get("open") and CITY_AT:
    import bmesh
    Mc = np.array(CITY_AT[0]); Mi = np.linalg.inv(Mc); tilt_ = math.radians(S["tilt"])
    to_cam = np.array([0.0, -math.sin(tilt_), math.cos(tilt_)])
    pieces_o = [o for o in scene.objects if o.type == "MESH" and o.get("city") == 2]
    props_o = [o for o in scene.objects if o.type == "MESH" and o.get("city") == 1]
    gv = np.empty(len(ground.data.vertices) * 3); ground.data.vertices.foreach_get("co", gv); gv = gv.reshape(-1, 3)
    def heartwood(v_):
        """The face of a sawn trunk: growth rings round its middle, wavering, darker to the rim."""
        m_ = bpy.data.materials.new("heartwood"); m_.use_nodes = True; t = m_.node_tree; N_ = t.nodes.new; b = t.nodes["Principled BSDF"]
        lo, hi = v_[:, :2].min(0), v_[:, :2].max(0); mid = (lo + hi) / 2; half_ = float((hi - lo).max()) / 2
        tc = N_("ShaderNodeTexCoord"); mp = N_("ShaderNodeMapping"); mp.vector_type = "TEXTURE"; mp.inputs["Location"].default_value = (*mid, 0); mp.inputs["Scale"].default_value = (half_, half_, 1e6)
        wv = N_("ShaderNodeTexWave"); wv.wave_type = "RINGS"; wv.rings_direction = "Z"; wv.inputs["Scale"].default_value = 4.0; wv.inputs["Distortion"].default_value = 2.5; wv.inputs["Detail"].default_value = 3.0; wv.inputs["Detail Scale"].default_value = 0.8
        cr = N_("ShaderNodeValToRGB"); cr.color_ramp.elements[0].color = (0.20, 0.115, 0.055, 1); cr.color_ramp.elements[1].color = (0.42, 0.27, 0.14, 1)
        ln = N_("ShaderNodeVectorMath"); ln.operation = "LENGTH"; rm = N_("ShaderNodeMapRange"); rm.inputs["From Min"].default_value = 0.55; rm.inputs["To Min"].default_value = 1.0; rm.inputs["To Max"].default_value = 0.45
        mx = N_("ShaderNodeVectorMath"); mx.operation = "SCALE"
        t.links.new(tc.outputs["Object"], mp.inputs["Vector"]); t.links.new(mp.outputs[0], wv.inputs["Vector"]); t.links.new(mp.outputs[0], ln.inputs[0]); t.links.new(ln.outputs["Value"], rm.inputs["Value"])
        t.links.new(wv.outputs["Fac"], cr.inputs["Fac"]); t.links.new(cr.outputs["Color"], mx.inputs[0]); t.links.new(rm.outputs[0], mx.inputs["Scale"]); t.links.new(mx.outputs[0], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.85
        return m_
    def by_rooms(z_):
        """A street of buildings opened one by one, each a storey over its own floor ("rooms", a pattern for the groups that
        are a building's ground floor; "shells", for the groups that hold many buildings' walls and roofs at once): each
        room's plan, grown a little to take in its walls and eaves, claims the pieces over it, cut apart from their shells,
        and becomes a zone of its own. Buildings the game gave no inside keep their roofs."""
        path_ = next(k for k in models if os.path.basename(k).lower() == CITY["model"].lower())
        names_ = sorted({g_["groupName"].lower() for g_ in json.load(open(os.path.splitext(path_)[0] + ".json", encoding="utf-8"))["groups"] if g_.get("groupName")}, key=len, reverse=True)
        def of(o):
            nm = o.data.name.lower(); return next((g_ for g_ in names_ if nm.startswith(g_)), nm)
        def tris_of(o):
            me_ = o.data; me_.calc_loop_triangles(); co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); Mw = Mi @ np.array(o.matrix_world)
            P_ = co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3]; vi = np.empty(len(me_.loop_triangles) * 3, np.int64); me_.loop_triangles.foreach_get("vertices", vi); return P_, P_[vi.reshape(-1, 3)]
        def whole_roofs(P_, me_, cen, ids, planes):
            """A house's roof, porch or chimney (faces joined to one another, no wider than a house) goes with its room or
            stays, whole: sorted face by face, half a roof was left hanging, its edge torn."""
            _, at_ = np.unique(np.round(P_, 1), axis=0, return_inverse=True); at_ = at_.reshape(-1); up_ = list(range(int(at_.max()) + 1))
            def root(a):
                while up_[a] != a: up_[a] = up_[up_[a]]; a = up_[a]
                return a
            for p in me_.polygons:
                r_ = root(at_[p.vertices[0]])
                for v in p.vertices[1:]: up_[root(at_[v])] = r_
            part = np.array([root(at_[p.vertices[0]]) for p in me_.polygons]); area = np.array([p.area for p in me_.polygons]); ids = ids.copy()
            for c_ in np.unique(part):
                f_ = part == c_; v_ = np.isin(at_, np.unique(np.concatenate([at_[list(me_.polygons[int(i)].vertices)] for i in np.flatnonzero(f_)])))
                if np.ptp(P_[v_][:, :2], axis=0).max() > 45: continue
                got = {k: area[f_ & (ids == k)].sum() for k in np.unique(ids[f_]) if k in planes}
                if not got: continue
                k = max(got, key=got.get); ids[f_] = k if got[k] > 0.25 * area[f_].sum() else 0
            return ids
        mine = [(o, of(o)) for o in pieces_o if not o.get("opened")]; rooms_ = {}
        for o, g_ in mine:
            if re.search(z_["rooms"], g_): rooms_.setdefault(g_, []).append(tris_of(o)[1])
        lo_, hi_ = np.array([-1000.0, -1000.0]), np.array([1000.0, 1000.0]); lab = np.zeros((2000, 2000), np.int32); plane_of = {}
        for k_, (g_, ts) in enumerate(sorted(rooms_.items()), 1):
            T_ = np.concatenate(ts); n_ = np.cross(T_[:, 1] - T_[:, 0], T_[:, 2] - T_[:, 0]); a_ = np.linalg.norm(n_, axis=1); up_ = np.abs(n_[:, 2]) > 0.9 * np.maximum(a_, 1e-9)
            if not up_.any(): continue
            h_ = T_[up_][:, :, 2].mean(1); bins = np.arange(np.floor(h_.min()) - 1, h_.max() + 2, 1.0); hist, ed = np.histogram(h_, bins=bins, weights=a_[up_])
            # its floor: the lowest level with a good part of the room's own, not the ceiling
            floor_ = float(ed[np.flatnonzero(hist > 0.7 * hist.max())[0]] + 0.5); plane_of[k_] = floor_ + float(z_.get("up", 6.5))
            low_ = T_[T_[:, :, 2].min(1) < plane_of[k_]]; q = low_.reshape(-1, 3); i0, j0 = np.floor(q[:, :2].min(0) - lo_).astype(int); i1, j1 = np.ceil(q[:, :2].max(0) - lo_).astype(int)
            for t in low_:
                m_ = int(max(1, min(40, np.ceil(np.linalg.norm(t - np.roll(t, 1, 0), axis=1).max()))))
                ij = np.array([(a, b) for a in range(m_ + 1) for b in range(m_ + 1 - a)], float) / m_
                p = t[0] + ij[:, :1] * (t[1] - t[0]) + ij[:, 1:] * (t[2] - t[0]); c_ = np.floor(p[:, :2] - lo_).astype(int); lab[c_[:, 1], c_[:, 0]] = k_
        if z_.get("only"):                    # the few that come away clean; the others still hold their own ground
            plane_of = {k_: p_ for k_, (g_, _) in enumerate(sorted(rooms_.items()), 1) if (p_ := plane_of.get(k_)) is not None and re.search(z_["only"], g_)}
        for _ in range(int(z_.get("grow", 5))):                    # every plan a yard wider at a time, so neighbours meet halfway
            nb = np.zeros_like(lab)
            for ax in (0, 1):
                for s_ in (1, -1): r_ = np.roll(lab, s_, ax); nb = np.where(nb == 0, r_, nb)
            lab = np.where(lab == 0, nb, lab)
        made = 0
        for o, g_ in mine:
            if not (re.search(z_["rooms"], g_) or re.search(z_["shells"], g_)): continue
            me_ = o.data; co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); Mw = Mi @ np.array(o.matrix_world); P_ = co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3]
            cen = np.array([P_[list(p.vertices)].mean(0) for p in me_.polygons]); ij = np.clip(np.floor(cen[:, :2] - lo_).astype(int), 0, 1999); ids = lab[ij[:, 1], ij[:, 0]]
            ids = whole_roofs(P_, me_, cen, ids, plane_of)
            for k_ in [int(v) for v in np.unique(ids) if v and int(v) in plane_of]:
                keep_ = ids == k_; c_ = o.copy(); c_.data = me_.copy(); bm = bmesh.new(); bm.from_mesh(c_.data); bm.faces.ensure_lookup_table()
                bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.flatnonzero(~keep_)], context="FACES"); bm.to_mesh(c_.data); bm.free()
                c_.data.name = f"openroom{k_}x"; scene.collection.objects.link(c_); pieces_o.append(c_); made += 1
            if ids.any():
                own = me_.copy(); bm = bmesh.new(); bm.from_mesh(own); bm.faces.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.flatnonzero(np.isin(ids, list(plane_of)))], context="FACES"); bm.to_mesh(own); bm.free(); o.data = own
        print("open: buildings one by one:", len(plane_of), "rooms,", made, "pieces")
        return [dict({q: v for q, v in z_.items() if q not in ("rooms", "shells", "only", "up", "grow")}, groups=rf"^openroom{k_}x", plane=p_) for k_, p_ in plane_of.items()]
    zones_ = []
    def by_sections(z_):
        """Buildings sliced beforehand (sections.py): a zone to each room, that lifts what stood over its cut."""
        path_ = next(k for k in models if os.path.basename(k).lower() == CITY["model"].lower())
        return [dict({q: v for q, v in z_.items() if q != "sections"}, groups=c_.get("groups") or rf"^{c_['room']}", box=c_.get("box"), plane=c_["plane"], lifts=rf"^over_{c_['room']}_") for c_ in json.load(open(os.path.splitext(path_)[0] + ".cuts.json"))
                if re.search(z_.get("only", ""), c_["room"]) and not (z_.get("but") and re.search(z_["but"], c_["room"]))]
    for z_ in CITY["open"]: zones_ += by_rooms(z_) if z_.get("rooms") else by_sections(z_) if z_.get("sections") else [z_]
    if any(z_.get("sections") for z_ in CITY["open"]):          # (the slices of what stays closed are not drawn)
        for o in pieces_o:
            m_ = re.match(r"section_([a-z]+\d*)", o.data.name.lower())
            if m_ and not any(z_.get("lifts", "").startswith("^castle_" if m_[1] == "keep" else f"^over_{m_[1]}_") for z_ in zones_): o.hide_render = True; o["opened"] = 1
    for z_ in zones_:
        if z_.get("model"):                       # one of a city's many models, with yards of its own
            if z_["model"] not in CITY_PARTS: print("open: not placed", z_["model"]); continue
            Mc = np.array(CITY_PARTS[z_["model"]]); Mi = np.linalg.inv(Mc)
        plane_ = float((Mc @ np.array([0, 0, z_["plane"], 1]))[2]); floors, tris, taken, lit_, way_ = [], {}, 0, [], []
        if z_.get("without"):
            # rooms left out: inside a sliced mountain their tops would stand out of it
            for o in [o_ for o_ in pieces_o if not o_.get("opened") and re.search(z_["without"], re.sub(r"\.\d+$", "", o_.data.name.lower()))]:
                bb_ = np.array([o.matrix_world @ Vector(b) for b in o.bound_box]); lo_b, hi_b = bb_.min(0) - 1, bb_.max(0) + 1
                if z_.get("way"):
                    # a way out of the city, open in its own picture as it climbs (CITY["back"]): the ground is opened along it, down to
                    # the tops of its cut walls, so less and less until it comes out
                    me_ = o.data; me_.calc_loop_triangles(); vi = np.empty(len(me_.loop_triangles) * 3, np.int64); me_.loop_triangles.foreach_get("vertices", vi)
                    co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); Mw = np.array(o.matrix_world); way_.append((co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3])[vi.reshape(-1, 3)])
                    for p_o in props_o:                                  # (what stands in it too, and is in the city's own picture)
                        m_ = np.array([p_o.matrix_world @ Vector(b) for b in p_o.bound_box]).mean(0)
                        if (m_ > lo_b - 4).all() and (m_ < hi_b + 4).all(): p_o.hide_render = True
                    ghosts.append(o); o["city"] = 3; o["opened"] = 1; continue
                if z_.get("below") is not None and (hi_b[2] - 1 - Mc[2, 3]) / np.linalg.det(Mc[:3, :3]) ** (1 / 3) > z_["below"]: continue      # (what shows above the ground stays)
                for p_o in props_o:
                    m_ = np.array([p_o.matrix_world @ Vector(b) for b in p_o.bound_box]).mean(0)
                    if (m_ > lo_b).all() and (m_ < hi_b).all(): p_o.hide_render = True
                o.hide_render = True; o["opened"] = 1
        if z_.get("lifts"):
            # an outside stood over the rooms (stormwind.py's): all of it off, down to its foot
            for o in [o_ for o_ in pieces_o if not o_.get("opened") and re.search(z_["lifts"], o_.data.name.lower())]:
                ghosts.append(o); o["city"] = 3; o["opened"] = 1
        if z_.get("whole"):
            # what stands in the rooms and is taller than the cut stays whole, by its material (Blackrock's statues and the
            # chains they hold): taken out of its piece, and left as it is
            for o in list(pieces_o):
                sl_ = [i for i, m_ in enumerate(o.data.materials) if m_ and re.search(z_["whole"], m_.name.lower())]
                if not sl_ or o.get("opened"): continue
                for keep_ in (True, False):
                    q_ = o.copy() if keep_ else o; me_ = o.data.copy(); bm = bmesh.new(); bm.from_mesh(me_)
                    bmesh.ops.delete(bm, geom=[f for f in bm.faces if (f.material_index in sl_) != keep_], context="FACES"); bm.to_mesh(me_); bm.free()
                    if keep_: kept_ = (q_, me_)
                    else: me_.name = o.data.name; o.data = me_
                kept_[0].data = kept_[1]; kept_[0]["opened"] = 1; scene.collection.objects.link(kept_[0]); inside_.append(kept_[0]); pieces_o.append(kept_[0])
        for lid in z_.get("lids", []):
            # a tower left open at its top, as nobody sees it from above: a stone lid (x, y, x, y, height, in the model's yards)
            c4 = (np.array([[lid[a], lid[b], lid[4], 1] for a, b in ((0, 1), (2, 1), (2, 3), (0, 3))]) @ Mc.T)[:, :3]
            lm_ = bpy.data.meshes.new("lid"); lm_.from_pydata(c4.tolist(), [], [(0, 1, 2, 3)]); lm_.materials.append(finished_material(dict(wall=z_["lid"], top=z_["lid"], top_size=9.0, stone_above=0)))
            lo_ = bpy.data.objects.new("lid", lm_); scene.collection.objects.link(lo_); inside_.append(lo_)
        if z_.get("pours"):
            # what pours from the walls (falls of lava) starts at the cut, not in the air over it
            for o in props_o:
                if not re.search(z_["pours"], (o.name + " " + o.data.name + " " + " ".join(m_.name for m_ in o.data.materials if m_)).lower()): continue
                if max((o.matrix_world @ Vector(b)).z for b in o.bound_box) > plane_ + 20: ghosts.append(o); o["city"] = 3; o["poured"] = 1; continue    # (from high on a wall that is gone)
                me_ = o.data.copy(); me_.transform(o.matrix_world); o.matrix_world = Matrix.Identity(4); bm = bmesh.new(); bm.from_mesh(me_)
                bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=(0, 0, plane_), plane_no=(0, 0, 1), clear_outer=True)
                bm.to_mesh(me_); bm.free(); o.data = me_; print("open: poured", o.name)
        for o in pieces_o:
            nm = re.sub(r"\.\d+$", "", o.data.name.lower())
            if o.get("opened") or not re.search(z_["groups"], nm) or (z_.get("model") and o.get("of") != z_["model"]): continue
            me_ = o.data; co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co)
            Mw = np.array(o.matrix_world); P_ = co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3]
            if z_.get("within"):
                q = (P_.mean(0) @ Mi[:3, :3].T + Mi[:3, 3]); b_ = z_["within"]
                if not (b_[0] <= q[0] <= b_[2] and b_[1] <= q[1] <= b_[3]): continue
            if z_.get("below") is not None and ((P_ - Mc[:3, 3]) @ Mc[:3, :3] / np.linalg.det(Mc[:3, :3]) ** (2 / 3))[:, 2].max() > z_["below"]: continue      # (only what lies under the ground)
            taken += 1; o["opened"] = 1
            if (P_[:, 2] > plane_).any():          # its part over the cut, before it goes
                gh = o.copy(); gh.data = me_.copy(); gh.matrix_world = o.matrix_world.copy(); scene.collection.objects.link(gh); ghosts.append(gh); gh["above"] = plane_
            if re.search(z_.get("lit") or ".", nm): inside_.append(o)
            me_.calc_loop_triangles(); vi = np.empty(len(me_.loop_triangles) * 3, np.int64); me_.loop_triangles.foreach_get("vertices", vi)
            t_ = P_[vi.reshape(-1, 3)]; n_ = np.cross(t_[:, 1] - t_[:, 0], t_[:, 2] - t_[:, 0])
            tris[o.name] = (t_, n_)
            up_ = n_[:, 2] > 0.8 * np.maximum(np.linalg.norm(n_, axis=1), 1e-9)
            low_ = t_[up_ & (t_[:, :, 2].max(1) < plane_)]
            if z_.get("ground") and len(low_): floors.append(low_)
            if z_.get("lit") and re.search(z_["lit"], nm) and len(low_): lit_.append(low_)
            for a in [a for a in me_.attributes if a.name == "custom_normal"]: me_.attributes.remove(a)
            me_.vertices.foreach_set("co", P_.reshape(-1)); o.matrix_world = Matrix.Identity(4); me_.update()
            bm = bmesh.new(); bm.from_mesh(me_); bm.normal_update()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.dot(Vector(to_cam)) < 0.01 and f.calc_area() > 1e-6], context="FACES")
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=(0, 0, plane_), plane_no=(0, 0, 1), clear_outer=True)
            if z_.get("tidy"):
                # small bits left hanging just under the cut, joined to nothing ("tidy" yards deep at most): ends of railings and boughs
                key_ = {}; up_p = {}
                def root_(a):
                    while up_p[a] != a: up_p[a] = up_p[up_p[a]]; a = up_p[a]
                    return a
                for v in bm.verts: key_[v] = k_ = tuple(round(q, 1) for q in v.co); up_p.setdefault(k_, k_)
                for f in bm.faces:
                    r_ = root_(key_[f.verts[0]])
                    for v in f.verts[1:]: up_p[root_(key_[v])] = r_
                parts_ = {}
                for f in bm.faces: parts_.setdefault(root_(key_[f.verts[0]]), []).append(f)
                loose = []
                for fs in parts_.values():
                    q_ = np.array([v.co for f in fs for v in f.verts])
                    wide_ = np.ptp(q_[:, :2], axis=0).max()
                    if q_[:, 2].max() > plane_ - 1 and (wide_ < 4 or q_[:, 2].min() > plane_ - float(z_["tidy"]) and wide_ < 20): loose += fs
                bmesh.ops.delete(bm, geom=loose, context="FACES")
            bm.to_mesh(me_); bm.free()
        if not tris: print("open: nothing named", z_["groups"]); continue
        had_ = set(scene.objects)
        if z_.get("tidy"):                        # no cut edge drawn for a bit that is gone, nor on leaves
            tris_c = {}
            for k_, (t_, n_) in tris.items():
                me_ = bpy.data.objects[k_].data; co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); on_ = co.reshape(-1, 3); on_ = on_[np.abs(on_[:, 2] - plane_) < 0.05]
                if "leaves" in me_.name.lower() or not len(on_): continue
                near_ = {(int(a) + i, int(b) + j) for a, b in on_[:, :2] for i in (-1, 0, 1) for j in (-1, 0, 1)}
                cut_ = (t_[:, :, 2].min(1) <= plane_) & (t_[:, :, 2].max(1) >= plane_)
                keep_ = ~cut_
                def met(i, j):
                    dz = t_[:, j, 2] - t_[:, i, 2]; f_ = (plane_ - t_[:, i, 2]) / np.where(np.abs(dz) < 1e-6, 1e-6, dz); p_ = t_[:, i] + np.clip(f_, 0, 1)[:, None] * (t_[:, j] - t_[:, i]); return (f_ >= 0) & (f_ <= 1), p_
                for i, j in ((0, 1), (1, 2), (2, 0)):
                    ok_, p_ = met(i, j)
                    for q in np.flatnonzero(cut_ & ok_ & ~keep_): keep_[q] = (int(p_[q, 0]), int(p_[q, 1])) in near_
                tris_c[k_] = (t_[keep_], n_[keep_])
        else: tris_c = tris
        wall_strips(tris_c, {}, plane_, None, to_cam, float(z_.get("wide", 1.6)), tuple(z_.get("cap", (0.60, 0.56, 0.50))), 0.0)
        inside_ += [o for o in scene.objects if o not in had_]
        # what stood on the floors and roofs taken off, over the zone's own plan
        allt = np.concatenate([t for t, _ in tris.values()] + way_); cs_ = 3.0; ox, oy = allt[:, :, 0].min() - 9, allt[:, :, 1].min() - 9
        plan = np.zeros((int((allt[:, :, 1].max() - oy) / cs_) + 6, int((allt[:, :, 0].max() - ox) / cs_) + 6), bool)
        def cells(P):
            return np.clip(((P[:, 1] - oy) / cs_).astype(int), 0, plan.shape[0] - 1), np.clip(((P[:, 0] - ox) / cs_).astype(int), 0, plan.shape[1] - 1)
        def across(T):
            """Points across triangles, close enough to fill the plan's cells."""
            k = np.clip(np.ceil(np.max(np.linalg.norm(T - np.roll(T, 1, axis=1), axis=2), axis=1) / 2.0), 1, 60).astype(int); out_ = []
            for q in np.unique(k):
                G = T[k == q]; ij = np.array([(i, j) for i in range(q + 1) for j in range(q + 1 - i)], float) / q
                out_.append((G[:, None, 0] + ij[None, :, :1] * (G[:, None, 1] - G[:, None, 0]) + ij[None, :, 1:] * (G[:, None, 2] - G[:, None, 0])).reshape(-1, 3))
            return np.concatenate(out_)
        plan[cells(across(allt))] = True
        if lit_:
            # a light every 12 yards, over the floor's middle there, wherever there is floor enough
            Q = across(np.concatenate(lit_)); ij_, at_, n_in = np.unique(np.floor(Q[:, :2] / 12.0).astype(int), axis=0, return_inverse=True, return_counts=True); at_ = at_.reshape(-1)
            many = 0
            for k_ in np.flatnonzero(n_in > 0.3 * np.median(n_in)):
                m_ = Q[at_ == k_].mean(0); ld = bpy.data.lights.new("room", "POINT"); ld.energy = float(z_.get("power", 220.0)); ld.color = (1.0, 0.86, 0.68); ld.shadow_soft_size = 3.0
                lo = bpy.data.objects.new("room", ld); lo.location = (m_[0], m_[1], min(m_[2] + 10.0, plane_ - 2.0)); scene.collection.objects.link(lo); many += 1
            print("open: room lights:", many)
        if z_.get("fill"):
            # a shell the game left hollow but for a room (Darnassus' great houses): a plain floor laid inside its walls at
            # fill's height, or the earth shows through it. Inside is where nothing from without can reach, doors shut
            lv_ = float((Mc @ np.array([0, 0, z_["fill"], 1]))[2]); q_ = np.concatenate([t for t, _ in tris.values()]); nn_ = np.concatenate([n for _, n in tris.values()])
            wall_f = (np.abs(nn_[:, 2]) < 0.35 * np.maximum(np.linalg.norm(nn_, axis=1), 1e-9)) & (q_[:, :, 2].min(1) < plane_) & (q_[:, :, 2].max(1) > lv_ + 1)
            Wp = across(q_[wall_f]); Wp = Wp[(Wp[:, 2] > lv_ - 1) & (Wp[:, 2] < plane_ + 2)]
            x0_, y0_ = Wp[:, 0].min() - 12, Wp[:, 1].min() - 12; g_ = np.zeros((int(Wp[:, 1].max() - y0_) + 13, int(Wp[:, 0].max() - x0_) + 13), bool)
            g_[(Wp[:, 1] - y0_).astype(int), (Wp[:, 0] - x0_).astype(int)] = True
            def grown(a, k):
                for _ in range(k):
                    b = a.copy(); b[1:] |= a[:-1]; b[:-1] |= a[1:]; b[:, 1:] |= a[:, :-1]; b[:, :-1] |= a[:, 1:]; a = b
                return a
            shut = grown(g_, 5); out_ = np.zeros_like(g_); out_[0] = out_[-1] = True; out_[:, 0] = out_[:, -1] = True
            while True:
                b = grown(out_, 1) & ~shut
                b |= out_
                if (b == out_).all(): break
                out_ = b
            jj, ii = np.nonzero(~grown(out_, 5))
            if len(jj):
                v_ = np.stack([np.stack([x0_ + ii + a, y0_ + jj + b, np.full(len(ii), lv_ - 0.15)], 1) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))], 1).reshape(-1, 3)
                fm_ = bpy.data.meshes.new("floor"); fm_.from_pydata(v_.tolist(), [], np.arange(len(v_)).reshape(-1, 4).tolist()); fm_.materials.append(heartwood(v_) if z_.get("rings") else finished_material(dict(wall=z_["floor"], top=z_["floor"], top_size=9.0)))
                fo_ = bpy.data.objects.new("floor", fm_); scene.collection.objects.link(fo_); inside_.append(fo_); print("open: floor laid,", len(jj), "square yards")
                q4 = v_.reshape(-1, 4, 3); floors += [q4[:, [0, 1, 2]], q4[:, [0, 2, 3]]]      # and the earth dug out from under it
        gone_ = 0
        for o in props_o:
            if o.get("poured"): continue
            try: mid = np.array(o.matrix_world @ (sum((Vector(b) for b in o.bound_box), Vector()) / 8))
            except ReferenceError: continue
            if o.get("plant"):
                # a tree of the rooms' own garden ("garden": x, y, x, y) stands; any other goes if it stands over a room, or before one
                foot_ = Mi @ np.array([*o.matrix_world.translation, 1.0]); g_ = z_.get("garden")
                if g_ and g_[0] < foot_[0] < g_[2] and g_[1] < foot_[1] < g_[3]:
                    inside_.append(o); continue
                mid = mid - to_cam * max(0.0, (mid[2] - plane_) / to_cam[2]) + np.array([0, 0, .1])
            # what hung on a sliced house's walls outside its rooms goes with them
            if z_.get("box") and mid[2] > plane_ - 1:
                q_ = (Mi @ np.array([*mid, 1.0]))[:2] - z_["box"][:2]; u_ = np.array(z_["box"][2:4]); a_, b_ = q_ @ u_, q_ @ np.array([-u_[1], u_[0]])
                if -2 < a_ < z_["box"][4] + 2 and -2 < b_ < z_["box"][5] + 2 and o.get("city") != 3: ghosts.append(o); o["city"] = 3; gone_ += 1; continue
            if mid[2] > plane_ and ox < mid[0] < allt[:, :, 0].max() + 6 and oy < mid[1] < allt[:, :, 1].max() + 6 and plan[cells(mid[None])][0]:
                ghosts.append(o); o["city"] = 3; gone_ += 1
            elif plane_ - 20 < mid[2] <= plane_ and ox < mid[0] < allt[:, :, 0].max() + 6 and oy < mid[1] < allt[:, :, 1].max() + 6 and plan[cells(mid[None])][0]:
                inside_.append(o)
        if floors:
            # the ground: down under the rooms' floors
            fl = across(np.concatenate(floors)); low = np.full(plan.shape, np.inf); np.minimum.at(low, cells(fl), fl[:, 2])
            for _ in range(1):
                for ax in (0, 1):
                    for s_ in (1, -1): low = np.minimum(low, np.roll(low, s_, ax))
            inb = (gv[:, 0] > ox) & (gv[:, 0] < ox + plan.shape[1] * cs_) & (gv[:, 1] > oy) & (gv[:, 1] < oy + plan.shape[0] * cs_)
            if z_.get("slice"):
                # a cavern has no floor over its lava: the ground there, and in what the rooms close in, goes as deep as the
                # floors next to it, or it stood up through the lava in pillars
                def wider(a, k):
                    for _ in range(k): q_ = np.pad(a, 1); a = a | q_[1:-1, :-2] | q_[1:-1, 2:] | q_[:-2, 1:-1] | q_[2:, 1:-1]
                    return a
                pad_ = np.pad(plan, 8); shut_ = ~wider(~wider(pad_, 6), 6) | pad_; open_ = np.zeros_like(shut_); open_[0] = open_[-1] = True; open_[:, 0] = open_[:, -1] = True
                while True:
                    b = (wider(open_, 1) & ~shut_) | open_
                    if (b == open_).all(): break
                    open_ = b
                in_ = ~open_[8:-8, 8:-8]
                for _ in range(300):
                    q_ = np.pad(low, 1, constant_values=np.inf); nb_ = np.minimum.reduce([q_[1:-1, :-2], q_[1:-1, 2:], q_[:-2, 1:-1], q_[2:, 1:-1]])
                    new_ = np.where(in_ & np.isinf(low), nb_, low)
                    if (new_ == low).all(): break
                    low = new_
                # and a little further back behind a deep room's walls: the ground's own cut stood in front of the rock the game has there
                for _ in range(3):
                    q_ = np.pad(np.where(low < plane_ - 40, low, np.inf), 1, constant_values=np.inf); nb_ = np.minimum.reduce([q_[1:-1, :-2], q_[1:-1, 2:], q_[:-2, 1:-1], q_[2:, 1:-1]])
                    low = np.where(np.isinf(low), nb_, low)
            f_ = np.where(inb, low[cells(gv)], np.inf)
            shelf_v = np.zeros(len(gv), bool)
            for poly_, h_ in z_.get("shelves", []):
                # where a room's bed runs on outside its walls (Blackrock's lava, under the mountain): rock again, at a height
                # that lets the room's own ledges stand against it (a polygon in the model's yards)
                c_ = gv @ Mi[:3, :3].T + Mi[:3, 3]; in_p = np.zeros(len(gv), bool)
                for (x_a, y_a), (x_b, y_b) in zip(poly_, poly_[1:] + poly_[:1]):
                    in_p ^= ((y_a > c_[:, 1]) != (y_b > c_[:, 1])) & (c_[:, 0] < (x_b - x_a) * (c_[:, 1] - y_a) / ((y_b - y_a) or 1e-9) + x_a)
                shelf_v |= in_p & np.isfinite(f_)
                f_ = np.where(in_p & np.isfinite(f_), np.maximum(f_, float((Mc @ np.array([0, 0, h_, 1]))[2]) + 1.0), f_)
            if z_.get("bare"): f_ = np.full(len(gv), np.inf)          # (only the mountain is wanted, cut level: city.py sets the city's own picture into it)
            gv0_ = gv.copy()
            # (a room that runs on under higher ground stays under it there: dug out, it was a ditch in the lawn over it)
            if z_.get("lifts"): f_ = np.where(gv[:, 2] > plane_ + 2.0, np.inf, f_)
            gv[:, 2] = np.where(np.isfinite(f_), np.minimum(gv[:, 2], f_ - 1.0), gv[:, 2])
            if z_.get("slice"):
                # halls inside a mountain that is ground, not a model (Blackrock's): it is cut level with them over their
                # plan and "slice" yards round it, then rises again at a slope the tilted view can see over
                far_ = np.where(in_ if z_.get("bare") else plan, 0.0, 1e6); far_ = np.pad(far_, 200, constant_values=1e6)
                for _ in range(200):
                    p_ = np.pad(far_, 1, constant_values=1e6)
                    far_ = np.minimum(far_, np.minimum.reduce([p_[1:-1, :-2], p_[1:-1, 2:], p_[:-2, 1:-1], p_[2:, 1:-1]]) + cs_)
                    far_ = np.minimum(far_, np.minimum.reduce([p_[:-2, :-2], p_[:-2, 2:], p_[2:, :-2], p_[2:, 2:]]) + cs_ * 1.414)
                ii_, jj_ = np.floor((gv[:, 0] - ox) / cs_).astype(int) + 200, np.floor((gv[:, 1] - oy) / cs_).astype(int) + 200
                # (read between the cells and evened out: a step a cell made the slope a staircase)
                sm_ = np.minimum(far_, 5000.0)
                for _ in range(6): p_ = np.pad(sm_, 1, mode="edge"); sm_ = (p_[1:-1, 1:-1] * 4 + p_[1:-1, :-2] + p_[1:-1, 2:] + p_[:-2, 1:-1] + p_[2:, 1:-1]) / 8
                ok_ = (ii_ >= 1) & (jj_ >= 1) & (ii_ < far_.shape[1] - 2) & (jj_ < far_.shape[0] - 2); d_ = np.full(len(gv), 1e6)
                u_, w_ = (gv[ok_, 0] - ox) / cs_ + 199.5, (gv[ok_, 1] - oy) / cs_ + 199.5; i_, j_ = np.floor(u_).astype(int), np.floor(w_).astype(int); u_, w_ = u_ - i_, w_ - j_
                d_[ok_] = (sm_[j_, i_] * (1 - u_) + sm_[j_, i_ + 1] * u_) * (1 - w_) + (sm_[j_ + 1, i_] * (1 - u_) + sm_[j_ + 1, i_ + 1] * u_) * w_
                rise_ = np.maximum(d_ - float(z_["slice"]), 0) * float(z_.get("rise", 1.2))
                if z_.get("rise"):
                    # a pit's walls are steep, but for its south one: the tilted view must see over that, or the ground in front hid
                    # the rooms along it (they were drawn over the lake)
                    up_ = np.where(far_ <= float(z_["slice"]), 0.0, 1e6)
                    if way_:
                        # how high the way's floor is at each spot (the lowest there: over it are its roof and the rock), and round it
                        W_ = np.concatenate(way_); n_w = np.cross(W_[:, 1] - W_[:, 0], W_[:, 2] - W_[:, 0]); Q_ = across(W_[np.abs(n_w[:, 2]) > 0.7 * np.maximum(np.linalg.norm(n_w, axis=1), 1e-9)])
                        run_ = np.full(plan.shape, np.inf); np.minimum.at(run_, cells(Q_), Q_[:, 2]); run_ = np.pad(run_, 200, constant_values=np.inf)
                        for k_ in range(int(np.ceil(float(z_["slice"]) / cs_)) + 1):
                            p_ = np.pad(run_, 1, constant_values=np.inf); near_ = np.minimum.reduce([p_[1:-1, :-2], p_[1:-1, 2:], p_[:-2, 1:-1], p_[2:, 1:-1]]); run_ = np.where(np.isinf(run_), near_, run_)
                        own_w = np.isfinite(run_); rooms_ = np.zeros_like(own_w); rooms_[200:-200, 200:-200][cells(across(np.concatenate([t for t, _ in tris.values()])))] = True
                        # (out past the city's own rooms only the way is cut: what it winds round was dug out as deep as they are)
                        up_[:, :np.flatnonzero(rooms_.any(0))[0] - 3] = 1e6; up_[:, np.flatnonzero(rooms_.any(0))[-1] + 4:] = np.where(far_[:, np.flatnonzero(rooms_.any(0))[-1] + 4:] <= float(z_["slice"]), 0.0, 1e6)
                        on_w = np.clip((W_[:, :, 0].max() - (ox + (np.arange(run_.shape[1]) - 199.5) * cs_)) / 150.0, 0, 1); on_w = (on_w * on_w * (3 - 2 * on_w))[None, :]      # (as its picture is lifted)
                        up_ = np.where(own_w & ~rooms_, np.maximum(run_ + float(z_.get("walls", 14.0)) - plane_, 0.0) * on_w, up_)
                        print("open: a way", int(own_w.sum()), "cells, its floor from", round(float(run_[own_w].min())), "to", round(float(run_[own_w].max())), "the cut at", round(plane_))
                    st_, ea_ = float(z_["rise"]) * cs_, 1.2 * cs_
                    for _ in range(200):
                        p_ = np.pad(up_, 1, constant_values=1e6)
                        up_ = np.minimum.reduce([up_, p_[1:-1, :-2] + st_, p_[1:-1, 2:] + st_, p_[:-2, 1:-1] + st_, p_[2:, 1:-1] + ea_,
                                                 p_[:-2, :-2] + st_ * 1.414, p_[:-2, 2:] + st_ * 1.414, p_[2:, :-2] + st_ * 0.8, p_[2:, 2:] + st_ * 0.8])
                    for _ in range(4): p_ = np.pad(np.minimum(up_, 600.0), 1, mode="edge"); up_ = (p_[1:-1, 1:-1] * 4 + p_[1:-1, :-2] + p_[1:-1, 2:] + p_[:-2, 1:-1] + p_[2:, 1:-1]) / 8
                    rise_ = np.full(len(gv), 1e6)
                    rise_[ok_] = (up_[j_, i_] * (1 - u_) + up_[j_, i_ + 1] * u_) * (1 - w_) + (up_[j_ + 1, i_] * (1 - u_) + up_[j_ + 1, i_ + 1] * u_) * w_
                if z_.get("shut"):              # (its rim rounded: where the cut met the land at an angle, inside the ground's own cells, it was a saw)
                    b_r = plane_ - 0.6 + np.minimum(rise_, 5000.0); h_r = np.clip(.5 + (b_r - gv[:, 2]) / 24.0, 0, 1); gv[:, 2] = np.minimum(b_r * (1 - h_r) + gv[:, 2] * h_r - 12.0 * h_r * (1 - h_r), gv[:, 2])
                gv[:, 2] = np.minimum(gv[:, 2], plane_ - 0.6 + rise_)
                for held_, by_, top_h, *only_h in z_.get("holds", []):
                    # what lies under other rooms, cut before these and higher: the rock those stand on stays, "by" yards round
                    # them and up to their own cut (Blackrock's quarries run in under its ring road)
                    H_t = []
                    for o in [o_ for o_ in pieces_o if re.search(held_, re.sub(r"\.\d+$", "", o_.data.name.lower()))]:
                        me_ = o.data; me_.calc_loop_triangles(); vi = np.empty(len(me_.loop_triangles) * 3, np.int64); me_.loop_triangles.foreach_get("vertices", vi)
                        co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); Mw = np.array(o.matrix_world); H_t.append((co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3])[vi.reshape(-1, 3)])
                    if not H_t: print("open: nothing held by", held_); continue
                    H_p = across(np.concatenate(H_t))
                    for cx_, cy_, r_ in only_h:             # (of a cavern, only what lies in a circle: its ring road)
                        q_ = H_p @ Mi[:3, :3].T + Mi[:3, 3]; H_p = H_p[np.hypot(q_[:, 0] - cx_, q_[:, 1] - cy_) < r_]
                    i_, j_ = np.floor((H_p[:, 0] - ox) / cs_).astype(int) + 200, np.floor((H_p[:, 1] - oy) / cs_).astype(int) + 200
                    own_h = np.zeros(far_.shape, bool); in_h = (i_ >= 0) & (j_ >= 0) & (i_ < far_.shape[1]) & (j_ < far_.shape[0]); own_h[j_[in_h], i_[in_h]] = True
                    for _ in range(int(round(by_ / cs_))): p_ = np.pad(own_h, 1); own_h = own_h | p_[1:-1, :-2] | p_[1:-1, 2:] | p_[:-2, 1:-1] | p_[2:, 1:-1]
                    # (its clefts closed, and its edge evened over a few cells and read between them: by the cell it stood in fins, with slots a hundred yards deep)
                    for _ in range(6): p_ = np.pad(own_h, 1); own_h = own_h | p_[1:-1, :-2] | p_[1:-1, 2:] | p_[:-2, 1:-1] | p_[2:, 1:-1]
                    for _ in range(6): p_ = np.pad(own_h, 1, constant_values=True); own_h = own_h & p_[1:-1, :-2] & p_[1:-1, 2:] & p_[:-2, 1:-1] & p_[2:, 1:-1]
                    soft_h = own_h.astype(float)
                    for _ in range(8): p_ = np.pad(soft_h, 1, mode="edge"); soft_h = (p_[1:-1, 1:-1] * 4 + p_[1:-1, :-2] + p_[1:-1, 2:] + p_[:-2, 1:-1] + p_[2:, 1:-1]) / 8
                    uh_, wh_ = (gv[ok_, 0] - ox) / cs_ + 199.5, (gv[ok_, 1] - oy) / cs_ + 199.5; ih_, jh_ = np.floor(uh_).astype(int), np.floor(wh_).astype(int); uh_, wh_ = uh_ - ih_, wh_ - jh_
                    stay_ = np.zeros(len(gv)); stay_[ok_] = (soft_h[jh_, ih_] * (1 - uh_) + soft_h[jh_, ih_ + 1] * uh_) * (1 - wh_) + (soft_h[jh_ + 1, ih_] * (1 - uh_) + soft_h[jh_ + 1, ih_ + 1] * uh_) * wh_
                    stay_ = np.clip((stay_ - .15) / .7, 0, 1); stay_ = stay_ * stay_ * (3 - 2 * stay_)
                    gv[:, 2] += np.maximum(np.minimum(gv0_[:, 2], float((Mc @ np.array([0, 0, top_h, 1]))[2]) - 0.6) - gv[:, 2], 0) * stay_
                # and what stood on the mountain goes with it (a gate tower and a hall hung in the air)
                fell_ = gv0_[:, 2] - gv[:, 2] > 8; high_ = set(zip(ii_[fell_].tolist(), jj_[fell_].tolist())); own_ = {o_.name for o_ in pieces_o}
                if z_.get("below") is not None:
                    # a city under the ground: what of its own model stands over the pit goes, face by face, and the rest stays round the
                    # edge (Lordaeron's ruins); so does the water that lay over it
                    rim_ = float(np.median(gv0_[fell_, 2])) if fell_.any() else plane_
                    def over_pit(P):
                        i_, j_ = np.clip(np.floor((P[:, 0] - ox) / cs_).astype(int) + 200, 0, far_.shape[1] - 1), np.clip(np.floor((P[:, 1] - oy) / cs_).astype(int) + 200, 0, far_.shape[0] - 1)
                        return plane_ + up_[j_, i_] < rim_ - 4
                    for o in [o_ for o_ in pieces_o if not o_.get("opened")] + [o_ for o_ in scene.objects if o_.type == "MESH" and o_.name == "water"]:
                        me_ = o.data; Mw = np.array(o.matrix_world); nf_ = len(me_.polygons)
                        if not nf_: continue
                        cf_ = np.empty(nf_ * 3); me_.polygons.foreach_get("center", cf_); go_ = over_pit(cf_.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3])
                        if not go_.any(): continue
                        for keep_ in ((True, False) if o.name != "water" else (True,)):
                            m2 = me_.copy(); bm = bmesh.new(); bm.from_mesh(m2); bm.faces.ensure_lookup_table()
                            bmesh.ops.delete(bm, geom=[bm.faces[k] for k in np.flatnonzero(go_ if keep_ else ~go_)], context="FACES"); bm.to_mesh(m2); bm.free()
                            if keep_: rest_ = m2
                            else: gh = o.copy(); gh.data = m2; scene.collection.objects.link(gh); ghosts.append(gh)
                        rest_.name = me_.name; o.data = rest_
                stood_ = []
                for o in [o_ for o_ in scene.objects if o_.type == "MESH" and o_.name not in own_ and o_ is not ground]:
                    bb_ = np.array([o.matrix_world @ Vector(b) for b in o.bound_box]); m_ = bb_.mean(0)
                    if np.ptp(bb_[:, :2], axis=0).max() < 300 and bb_[:, 2].max() > plane_ + 4 and m_[2] > plane_:
                        stood_.append((o, m_, (int((m_[0] - ox) // cs_) + 200, int((m_[1] - oy) // cs_) + 200) in high_))
                went_ = np.array([m_ for _, m_, g_ in stood_ if g_]).reshape(-1, 3)
                for o, m_, g_ in stood_:             # (and the rest of the same buildings: a piece on uncut ground was left as a ruin)
                    if g_ or len(went_) and np.linalg.norm(went_ - m_, axis=1).min() < 60: ghosts.append(o); o["city"] = 3
            ground.data.vertices.foreach_set("co", gv.reshape(-1)); ground.data.update()
            low_v = gv0_[:, 2] - gv[:, 2] > 3.0                    # ground cut down with the rooms: its shadow too
            if low_v.any():
                gm_ = ground.data; lt_ = np.empty(len(gm_.polygons), np.int64); gm_.polygons.foreach_get("loop_total", lt_); lv2 = np.empty(len(gm_.loops), np.int64); gm_.loops.foreach_get("vertex_index", lv2)
                if (lt_ == lt_[0]).all():
                    f4 = lv2.reshape(-1, int(lt_[0])); f4 = f4[low_v[f4].any(1)]; u_, inv_ = np.unique(f4, return_inverse=True)
                    hm_ = bpy.data.meshes.new("hill"); hm_.from_pydata(gv0_[u_].tolist(), [], inv_.reshape(f4.shape).tolist()); ho_ = bpy.data.objects.new("hill", hm_); scene.collection.objects.link(ho_); ghosts.append(ho_)
            if z_.get("rock") and low_v.any() and (lt_ == lt_[0]).all():
                # the walls of the cut in the mountain's own rock: the ground's colour is laid from above, and ran down them in streaks
                f4 = lv2.reshape(-1, int(lt_[0])); at4 = gv[f4]; nn4 = np.cross(at4[:, 2] - at4[:, 0], at4[:, 3 % f4.shape[1]] - at4[:, 1]) if f4.shape[1] == 4 else np.cross(at4[:, 1] - at4[:, 0], at4[:, 2] - at4[:, 0])
                steep_ = low_v[f4].all(1) & (np.abs(nn4[:, 2]) < 0.35 * np.maximum(np.linalg.norm(nn4, axis=1), 1e-9))
                if z_.get("rock_all"): steep_ |= low_v[f4].any(1)      # (a pit is rock all through)
                steep_ |= shelf_v[f4].all(1)                    # (and what was put back is rock, not the paint of the slope that was over it)
                gm_.materials.append(finished_material(dict(wall=z_["rock"], top=z_["rock"], wall_size=float(z_.get("rock_size", 22.0)), top_size=float(z_.get("rock_size", 22.0)), broken=bool(z_.get("rock_all")), **({"dim": z_["rock_dim"]} if z_.get("rock_dim") else {}))))
                mi_ = np.empty(len(gm_.polygons), np.int32); gm_.polygons.foreach_get("material_index", mi_); mi_[steep_] = len(gm_.materials) - 1
                gm_.polygons.foreach_set("material_index", mi_); gm_.update(); print("open: rock on", int(steep_.sum()), "faces")
        if z_.get("bare"):
            for o in [o for o in scene.objects if o.type == "MESH" and (o.get("city") in (1, 2) or o not in had_)]:
                if z_.get("below") is not None and o.name != "walls" and not o.name.startswith("walls."):
                    zb_ = max((o.matrix_world @ Vector(b)).z for b in o.bound_box)
                    if not o.get("opened") and zb_ > plane_ + 60: continue           # (the ruins left standing)
                if z_.get("stays") and o.get("city") == 2 and re.search(z_["stays"], o.data.name.lower()): continue      # (a gate outside the mountain)
                o.hide_render = True
        props_o = [o for o in scene.objects if o.type == "MESH" and o.get("city") == 1]
        print("open:", z_["groups"][:50], taken, "pieces cut at", round(plane_, 1), ";", gone_, "props off")
    if any(z_.get("shut") for z_ in zones_):           # (Blackrock's alone: the pits of the other cities are lit by theirs)
        # the lamps of rooms that stay shut, and of those with a picture of their own, are not to shine through the rock over them
        gv = np.empty(len(ground.data.vertices) * 3); ground.data.vertices.foreach_get("co", gv); low_g = gv.reshape(N, N, 3)[..., 2]; hid_ = 0
        for o in [o for o in scene.objects if o.type == "LIGHT" and o.data.type != "SUN" or o.name.startswith("flame")]:
            x_, y_, z_o = o.matrix_world.translation if o.type == "MESH" else o.location; i_, j_ = int(np.clip(x_ / c, 0, N - 1)), int(np.clip(-y_ / c, 0, N - 1))
            if z_o < Z[j_, i_] - 3 or low_g[j_, i_] < Z[j_, i_] - 3: o.hide_render = True; hid_ += 1
        print("open: lamps shut in:", hid_)
        # and the land runs over the edge of the cut a little way, thinning out: its own paint over the rock, which begins cell by cell
        gm_ = ground.data; deep_g = (Z - low_g).reshape(-1); fade_ = np.clip(1 - (deep_g - 2.0) / 16.0, 0, 1); fade_ = fade_ * fade_ * (3 - 2 * fade_)
        mi_ = np.empty(len(gm_.polygons), np.int32); gm_.polygons.foreach_get("material_index", mi_); lv2 = np.empty(len(gm_.loops), np.int64); gm_.loops.foreach_get("vertex_index", lv2); f4 = lv2.reshape(len(gm_.polygons), -1)
        rocks_ = [k for k, m in enumerate(gm_.materials) if m and m.name.startswith("finished")]; off_ = ~(np.isin(mi_, rocks_) & (fade_[f4].max(1) > 0))
        em_ = gm_.copy(); em_.attributes.new("fade", "FLOAT", "POINT").data.foreach_set("value", fade_.astype(np.float32)); bm = bmesh.new(); bm.from_mesh(em_); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[k] for k in np.flatnonzero(off_)], context="FACES")
        for f in bm.faces: f.material_index = 0
        bm.to_mesh(em_); bm.free(); pm_ = gm_.materials[0].copy(); pt_ = pm_.node_tree; po_ = next(n for n in pt_.nodes if n.type == "OUTPUT_MATERIAL"); was_ = po_.inputs["Surface"].links[0].from_socket
        fa_ = pt_.nodes.new("ShaderNodeAttribute"); fa_.attribute_name = "fade"; ms_ = pt_.nodes.new("ShaderNodeMixShader"); pt_.links.new(fa_.outputs["Fac"], ms_.inputs[0]); pt_.links.new(pt_.nodes.new("ShaderNodeBsdfTransparent").outputs[0], ms_.inputs[1])
        pt_.links.new(was_, ms_.inputs[2]); pt_.links.new(ms_.outputs[0], po_.inputs["Surface"]); em_.materials.clear(); em_.materials.append(pm_)
        eo_ = bpy.data.objects.new("rim", em_); scene.collection.objects.link(eo_); eo_.matrix_world = Matrix.Translation((0, 0, 0.12)) @ ground.matrix_world; eo_.visible_shadow = False; print("open: the land over the rim:", len(em_.polygons), "faces")
    if any(z_.get("bare") for z_ in zones_):           # how the land lies now, for what is set into it (city.py: "under")
        gv = np.empty(len(ground.data.vertices) * 3); ground.data.vertices.foreach_get("co", gv); np.save(f"{folder}/city_ground.npy", gv.reshape(-1, 3).astype(np.float32))

# A mine or a cave (S["city"]["cave"], how high over its floor it is cut, in yards): its hill is dug open down to it, as
# Ironforge's mountain is, but by the cave's own floor, which climbs and winds. Over the cave and "slice" yards round it the
# land lies as high as its walls are cut, and rises from there to where it was: a crag behind it and beside it, so that the hole
# is little wider than the cave, and gently before it, so that the leaning view sees over. Where the cave comes out, land and floor meet, and nothing is cut. The cave itself
# is a picture of its own (cut, with cave), which city.py sets in.
CAVE_FACE = []
if CITY.get("cave") and not CITY.get("cut") and CITY_AT:
    meta_ = json.load(open(next(os.path.splitext(k)[0] + ".json" for k in models if os.path.basename(k).lower() == CITY["model"].lower()), encoding="utf-8"))
    outdoors_ = sorted({g_["groupName"].lower() for g_ in meta_["groups"] if g_.get("groupName") and not g_["flags"] & 0x2000}, key=len, reverse=True)
    known_ = sorted({g_["groupName"].lower() for g_ in meta_["groups"] if g_.get("groupName")}, key=len, reverse=True)
    tall_, slice_, margin_, cs_ = float(CITY["cave"]) - 0.8, float(CITY.get("slice", 5.0)), 300.0, 2.0
    in_ = []; floor_ = []
    for o in [o for o in scene.objects if o.type == "MESH" and o.get("city") == 2]:
        name_ = next((k for k in known_ if re.match(r"(.*_)?" + re.escape(k) + r"\d*(\.\d+)?$", o.data.name.lower())), "")
        if name_ in outdoors_: CAVE_FACE.append(o); continue
        in_.append(o); me_ = o.data; me_.calc_loop_triangles(); vi = np.empty(len(me_.loop_triangles) * 3, np.int64); me_.loop_triangles.foreach_get("vertices", vi)
        co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); Mw = np.array(o.matrix_world); t_ = (co.reshape(-1, 3) @ Mw[:3, :3].T + Mw[:3, 3])[vi.reshape(-1, 3)]
        n_ = np.cross(t_[:, 1] - t_[:, 0], t_[:, 2] - t_[:, 0]); floor_.append(t_[n_[:, 2] > 0.7 * np.maximum(np.linalg.norm(n_, axis=1), 1e-9)])
    floor_ = np.concatenate(floor_); Q_ = []
    for q in floor_:                                            # points across its floors, one a yard or so
        k = int(np.clip(np.ceil(np.linalg.norm(q - np.roll(q, 1, axis=0), axis=1).max() / 1.4), 1, 60)); ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], float) / k
        Q_.append(q[0] + ij[:, :1] * (q[1] - q[0]) + ij[:, 1:] * (q[2] - q[0]))
    Q_ = np.concatenate(Q_); ox, oy = Q_[:, 0].min() - margin_, Q_[:, 1].min() - margin_
    shape_ = (int((Q_[:, 1].max() + margin_ - oy) / cs_) + 1, int((Q_[:, 0].max() + margin_ - ox) / cs_) + 1); lie_ = np.full(shape_, np.inf)
    np.minimum.at(lie_, (((Q_[:, 1] - oy) / cs_).astype(int), ((Q_[:, 0] - ox) / cs_).astype(int)), Q_[:, 2])
    own_ = np.isfinite(lie_)
    def beside_(a, fill): p = np.pad(a, 1, constant_values=fill); return np.stack([p[1:-1, :-2], p[1:-1, 2:], p[:-2, 1:-1], p[2:, 1:-1]])
    known_c = own_.copy(); lie_ = np.where(own_, lie_, 0.0)
    while not known_c.all():                                    # everywhere else, the floor nearest to it
        many_ = beside_(known_c.astype(float), 0.0); sum_ = (beside_(lie_, 0.0) * many_).sum(0); n_ = many_.sum(0); new_ = ~known_c & (n_ > 0)
        lie_ = np.where(new_, sum_ / np.maximum(n_, 1), lie_); known_c |= new_
    for _ in range(14): p_ = np.pad(lie_, 1, mode="edge"); lie_ = (p_[1:-1, 1:-1] * 4 + p_[1:-1, :-2] + p_[1:-1, 2:] + p_[:-2, 1:-1] + p_[2:, 1:-1]) / 8
    near_ = own_.copy()
    for _ in range(int(round(slice_ / cs_))): near_ |= beside_(near_, False).any(0)
    out_c = np.zeros_like(near_); out_c[0] = out_c[-1] = out_c[:, 0] = out_c[:, -1] = True      # (what its tunnels go round goes too, or stumps of the hill stood in it)
    while True:
        g_ = (beside_(out_c, False).any(0) | out_c) & ~near_
        if (g_ == out_c).all(): break
        out_c = g_
    near_ = ~out_c
    # how steep, uneven as rock is: a few sizes of noise, the same for the same cave
    rng_ = np.random.default_rng(int(CITY.get("uid") or 1)); rough_ = np.zeros(shape_)
    for yards_, much_ in ((46, .5), (20, .32), (9, .18)):
        k_ = yards_ / cs_; q_ = rng_.random((int(shape_[0] / k_) + 3, int(shape_[1] / k_) + 3)); v_, u_ = np.arange(shape_[0]) / k_, np.arange(shape_[1]) / k_
        a_, b_ = v_.astype(int), u_.astype(int); fv_, fu_ = (v_ - a_)[:, None], (u_ - b_)[None]; fv_, fu_ = fv_ * fv_ * (3 - 2 * fv_), fu_ * fu_ * (3 - 2 * fu_)
        rough_ += much_ * ((q_[a_][:, b_] * (1 - fu_) + q_[a_][:, b_ + 1] * fu_) * (1 - fv_) + (q_[a_ + 1][:, b_] * (1 - fu_) + q_[a_ + 1][:, b_ + 1] * fu_) * fv_)
    rough_ = np.clip((rough_ - .5) * 2.6 + .5, 0, 1)
    up_ = np.where(near_, 0.0, 1e6); back_, side_, front_ = (float(v) * cs_ * (.35 + 1.3 * rough_) for v in CITY.get("rise", (7.0, 6.0, 0.8))); front_ = np.minimum(front_, 0.95 * cs_)
    for _ in range(int(margin_ / cs_)):                         # (rows go north: a cell's north side is before the cave's south wall)
        p_ = np.pad(up_, 1, constant_values=1e6)
        up_ = np.minimum.reduce([up_, p_[1:-1, :-2] + side_, p_[1:-1, 2:] + side_, p_[:-2, 1:-1] + back_, p_[2:, 1:-1] + front_, p_[:-2, :-2] + 1.414 * (back_ + side_) / 2, p_[:-2, 2:] + 1.414 * (back_ + side_) / 2,
                                 p_[2:, :-2] + 1.414 * (front_ + side_) / 2, p_[2:, 2:] + 1.414 * (front_ + side_) / 2])
    top_ = lie_ + tall_ + np.minimum(up_, 2000.0)
    for _ in range(5): p_ = np.pad(top_, 1, mode="edge"); top_ = (p_[1:-1, 1:-1] * 4 + p_[1:-1, :-2] + p_[1:-1, 2:] + p_[:-2, 1:-1] + p_[2:, 1:-1]) / 8
    def cut_at(P):
        """How high the land may lie at a place now."""
        u, v = (P[:, 0] - ox) / cs_ - 0.5, (P[:, 1] - oy) / cs_ - 0.5; i, j = np.floor(u).astype(int), np.floor(v).astype(int); ok = (i >= 0) & (j >= 0) & (i < shape_[1] - 1) & (j < shape_[0] - 1)
        out_ = np.full(len(P), 1e6); i, j, u, v = i[ok], j[ok], (u - np.floor(u))[ok], (v - np.floor(v))[ok]
        out_[ok] = (top_[j, i] * (1 - u) + top_[j, i + 1] * u) * (1 - v) + (top_[j + 1, i] * (1 - u) + top_[j + 1, i + 1] * u) * v; return out_
    gv = np.empty(len(ground.data.vertices) * 3); ground.data.vertices.foreach_get("co", gv); gv = gv.reshape(-1, 3); gv0_ = gv.copy()
    gv[:, 2] = np.fmin(gv[:, 2], cut_at(gv)) if not np.isnan(gv[:, 2]).any() else np.where(np.isnan(gv[:, 2]), gv[:, 2], np.fmin(gv[:, 2], cut_at(gv))); fell_ = np.nan_to_num(gv0_[:, 2] - gv[:, 2]); ground.data.vertices.foreach_set("co", gv.reshape(-1)); ground.data.update()
    # where the land has gone down, by eight yards, and how high it was
    down_ = gv0_[fell_ > 2.0]; grid_ = {(int(a), int(b)): z for a, b, z in np.c_[np.floor(down_[:, :2] / 8), down_[:, 2]]}; lands_ = grid_
    inside_c = set(in_); face_ = set(CAVE_FACE)
    for o in in_: o.hide_render = True
    # of its mouth, what the hill buried goes with the hill: the back of its rock stood in the pit as pale glass
    import bmesh
    hill_z = gv0_[:, 2].reshape(N, N)
    lean_ = math.radians(S["tilt"]); to_cam = np.array([0.0, -math.sin(lean_), math.cos(lean_)])
    for o in list(CAVE_FACE):
        me_ = o.data.copy(); bm = bmesh.new(); bm.from_mesh(me_); Mw = o.matrix_world; gone_f = []
        for f in bm.faces:
            q = Mw @ f.calc_center_median()             # (in the hill, or behind it from where one looks)
            for far_ in range(0, 90, 3):
                j, i = int(round(-(q.y + to_cam[1] * far_) / c)), int(round(q.x / c))
                if 0 <= i < N and 0 <= j < N and q.z + to_cam[2] * far_ < hill_z[j, i] + (1.0 if far_ == 0 else 0.0): gone_f.append(f); break
        if gone_f: bmesh.ops.delete(bm, geom=gone_f, context="FACES"); bm.to_mesh(me_); o.data = me_
        bm.free()
    if CITY.get("unroof"):                                      # (a way in that stands over the middle of the cave goes with the hill, as a roof does: the barrow dens' great roots)
        for o in CAVE_FACE: ghosts.append(o); o["city"] = 3
        CAVE_FACE.clear()
    went_ = 0
    for o in [o for o in scene.objects if o.type in ("MESH", "LIGHT") and o is not ground and o not in inside_c and o not in face_ and o.name not in ("water", "holebed")]:
        at_ = np.array([o.matrix_world @ Vector(b) for b in o.bound_box]).mean(0) if o.type == "MESH" else np.array(o.location)      # (a light just made has no matrix yet: read from it, each lay at the corner, and shone through the rock)
        cell_ = (int(at_[0] // 8), int(at_[1] // 8))
        if cell_ not in grid_: continue
        if at_[2] < lands_.get(cell_, -1e9) - 3 or o.type == "LIGHT": o.hide_render = True              # (what stands in the cave is in its own picture)
        elif o.type == "MESH" and np.ptp(np.array([o.matrix_world @ Vector(b) for b in o.bound_box])[:, :2], axis=0).max() < 120: ghosts.append(o); o["city"] = 3; went_ += 1
    # (nor do the lamps outside it light its hole: a purple brazier by the way in lay as a blot on the rock. The map has them where they stand)
    for o in scene.objects:
        if (o.type == "LIGHT" and o.data.type != "SUN") or o.name.startswith(("flame", "fire")): o.hide_render = True
    if "water" in bpy.data.objects:                             # (a pool on the hill goes with it; its bed is the map's water table)
        import bmesh
        wo_ = bpy.data.objects["water"]; bm = bmesh.new(); bm.from_mesh(wo_.data); fc_ = np.array([wo_.matrix_world @ f.calc_center_median() for f in bm.faces]).reshape(-1, 3)
        bm.faces.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.faces[k] for k in np.flatnonzero(cut_at(fc_) < fc_[:, 2] - 0.5)], context="FACES") if len(fc_) else None; bm.to_mesh(wo_.data); bm.free()
    low_v = fell_ > 1.5; gm_ = ground.data; lt_ = np.empty(len(gm_.polygons), np.int64); gm_.polygons.foreach_get("loop_total", lt_); lv2 = np.empty(len(gm_.loops), np.int64); gm_.loops.foreach_get("vertex_index", lv2)
    if low_v.any():
        f4 = lv2.reshape(-1, int(lt_[0])); f5 = f4[low_v[f4].any(1)]; u_, inv_ = np.unique(f5, return_inverse=True)
        hm_ = bpy.data.meshes.new("hill"); hm_.from_pydata(gv0_[u_].tolist(), [], inv_.reshape(f5.shape).tolist()); ho_ = bpy.data.objects.new("hill", hm_); scene.collection.objects.link(ho_); ghosts.append(ho_)
        # bare rock all through, the zone's own
        steep_ = low_v[f4].any(1)
        gm_.materials.append(finished_material(dict(wall=CITY["rock"], top=CITY["rock"], wall_size=52.0, top_size=52.0, broken=True, dim=0.72)))
        mi_ = np.empty(len(gm_.polygons), np.int32); gm_.polygons.foreach_get("material_index", mi_); mi_[steep_] = len(gm_.materials) - 1; gm_.polygons.foreach_set("material_index", mi_); gm_.update()
    mark("cave dug"); print("cave: floor from", round(float(Q_[:, 2].min())), "to", round(float(Q_[:, 2].max())), "; land down by up to", round(float(fell_.max())), "yards;", len(in_), "rooms' pieces,", len(CAVE_FACE), "of its mouth,", went_, "things gone")

# What was taken off goes on casting its shadow, unseen, so that nothing changes but the things removed: on the streets, the
# land and the other houses, though not in the rooms, which a roof would leave dark. A second sun, for the rooms alone,
# shines past it (Cycles' light linking). city.py draws the opened picture only where something was removed (the "gone"
# pass below), and the map itself is seen everywhere else.
ghosts = list(dict.fromkeys(ghosts))
if ghosts:
    import bmesh
    for o in ghosts:
        if o.get("above") is not None:
            bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world); o.matrix_world = Matrix.Identity(4)
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=(0, 0, float(o["above"])), plane_no=(0, 0, 1), clear_inner=True)
            bm.to_mesh(o.data); bm.free()
        o.visible_camera = o.visible_diffuse = o.visible_glossy = o.visible_transmission = False
        o.hide_render = False
        # (CITY["roof_shade"] 0: they cast none. The ground a high roof hid lay black in that roof's shadow, note 54)
        if not CITY.get("roof_shade", 1): o.visible_shadow = False
    gone_c, room_c, past_c, out_c = (bpy.data.collections.new(n) for n in ("gone", "rooms", "past", "out"))
    for o in ghosts: past_c.objects.link(o)
    for o in dict.fromkeys(inside_):
        try: room_c.objects.link(o); out_c.objects.link(o)
        except (RuntimeError, ReferenceError): pass
    for co_ in past_c.collection_objects: co_.light_linking.link_state = "EXCLUDE"
    for co_ in out_c.collection_objects: co_.light_linking.link_state = "EXCLUDE"
    sun2 = sun.copy(); sun2.data = sun.data.copy(); scene.collection.objects.link(sun2)
    sun.light_linking.receiver_collection = out_c                       # the sun as it was, for everything but the rooms
    sun2.light_linking.receiver_collection = room_c; sun2.light_linking.blocker_collection = past_c
    print("open:", len(ghosts), "things kept for their shadows,", len(room_c.objects), "in the rooms")

# A city cut away (S["city"] with cut): everything but the city's own pieces goes (the ground, the mountain's other
# models), and the city is opened as a plan of a building is.
#  - Its model is one-sided, so a ceiling is a face turned away from the camera, as the near side of a wall is: those
#    go, and floors, far walls and what stands on the floors show.
#  - What is left is cut by one level plane CITY["clip"] yards over the main floor (the height most floor lies at).
#  - What lies deep under the main floor is drawn up towards it (CITY["squeeze"] of its depth past CITY["shallow"]
#    yards): Ironforge's canal lava is 86 yards down and its throne room 60, and from the tilted view both would hide
#    under, or show past the edge of, the halls over them.
#  - It is lit by the light the game bakes into it (citylight.py's baked.npz), its lava, and its lanterns; no sun.
# The dark rock round and between the halls is laid behind the picture afterwards (city.py).
if CITY.get("cut"):
    import bmesh
    from mathutils.kdtree import KDTree
    keep = [o for o in scene.objects if o.type == "MESH" and o.get("city")]
    for o in [o for o in scene.objects if o.type == "MESH" and not o.get("city") and o.name != "water"]:
        bpy.data.objects.remove(o, do_unlink=True)
    for o in [o for o in scene.objects if o.type == "LIGHT"]:
        bpy.data.objects.remove(o, do_unlink=True)
    if CITY.get("only"):                       # (and what stands in the levels under it)
        low_ = float((np.array(CITY_AT[0]) @ np.array([0, 0, CITY["over"], 1]))[2])
        for o in [o for o in keep if o.get("city") == 1 and max((o.matrix_world @ Vector(b)).z for b in o.bound_box) < low_]: keep.remove(o); bpy.data.objects.remove(o, do_unlink=True)
    clip = float(CITY.get("clip", 14.0)); squeeze = float(CITY.get("squeeze", 0.25)); shallow = float(CITY.get("shallow", 12.0))
    tilt_ = math.radians(S["tilt"])
    to_cam = np.array([0.0, -math.sin(tilt_), math.cos(tilt_)])
    shells = [o for o in keep if o.get("city") == 2]                        # the city's own model's groups
    def mw_(o): return np.array(o.matrix_world)
    def read(o):
        """A piece's corners in the world, and its faces' normals and areas as wound (the file's own normals turn)."""
        me_ = o.data; co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co)
        M_ = mw_(o); return co.reshape(-1, 3) @ M_[:3, :3].T + M_[:3, 3]
    # the model's materials cut out by their texture's alpha (blendMode 1: grates, bars, vines), unlike the rest of a building
    CUTOUT = set()
    for f_ in [k for k in models if os.path.basename(k).lower() == CITY["model"].lower()]:
        meta_ = json.load(open(os.path.splitext(f_)[0] + ".json", encoding="utf-8"))
        name_ = {t["fileDataID"]: t.get("mtlName") for t in meta_["textures"]}
        CUTOUT |= {name_.get(m.get("texture1")) for m in meta_["materials"] if m.get("blendMode", 0) == 1}
    round_ = None
    if CITY.get("round"):                       # what lies deep is shown inside a circle only (Blackrock's ring road): the model's x, y, how far, and how deep is deep
        cx_, cy_, far_, deep_ = CITY["round"]; at0_ = np.array(CITY_AT[0]); mid0_ = (at0_ @ np.array([cx_, cy_, 0, 1]))[:3]
        far_ *= float(np.linalg.norm(at0_[:3, 0])); round_ = (mid0_[0], mid0_[1], far_); deep_ = float((at0_ @ np.array([cx_, cy_, deep_, 1]))[2])
        for o in shells:
            M_ = mw_(o); bm = bmesh.new(); bm.from_mesh(o.data)
            off_ = [f for f in bm.faces if (lambda q: q[2] < deep_ and math.hypot(q[0] - round_[0], q[1] - round_[1]) > far_)(M_[:3, :3] @ np.array(f.calc_center_median()) + M_[:3, 3])]
            bed_ = {k for k, m in enumerate(o.data.materials) if m and "lavarock" in m.name.lower()}                  # (and none of the lake's own bed past its shore)
            off_ = list({*off_, *(f for f in bm.faces if f.material_index in bed_ and (lambda q: math.hypot(q[0] - round_[0], q[1] - round_[1]) > far_ * .9)(M_[:3, :3] @ np.array(f.calc_center_median()) + M_[:3, 3]))})
            if off_: bmesh.ops.delete(bm, geom=off_, context="FACES"); bm.to_mesh(o.data)
            bm.free()
        shells = [o for o in shells if len(o.data.polygons)]
    if CITY.get("only"):                        # (and nothing that stands in rooms left out)
        spots_ = np.concatenate([read(o) for o in shells]); kd0_ = KDTree(len(spots_))
        for i_, q in enumerate(spots_): kd0_.insert((q[0], q[1], 0), i_)
        kd0_.balance(); far_props = [o for o in keep if o.get("city") == 1 and (lambda q: kd0_.find((q[0], q[1], 0))[2] > float(CITY.get("reach", 7.0)))(o.matrix_world @ (sum((Vector(b) for b in o.bound_box), Vector()) / 8))]
        for x0_, y0_, x1_, y1_ in CITY.get("clear", []):        # (or right beside a room that is drawn: a box in the model's yards)
            in_m = np.linalg.inv(np.array(CITY_AT[0])); far_props += [o for o in keep if o.get("city") == 1 and o not in far_props and (lambda q: x0_ < q[0] < x1_ and y0_ < q[1] < y1_)(in_m @ np.array([*(o.matrix_world @ (sum((Vector(b) for b in o.bound_box), Vector()) / 8)), 1.0]))]
        for o in far_props: keep.remove(o); bpy.data.objects.remove(o, do_unlink=True)
        print("props of other rooms:", len(far_props))
    if CITY.get("lid"):                         # (a black sheet the game lays over a tunnel, so that nobody sees past it: by its picture)
        import bmesh
        for o in shells:
            k_ = {i for i, m in enumerate(o.data.materials) if m and CITY["lid"] in m.name.lower()}
            if not k_: continue
            bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in k_], context="FACES"); bm.to_mesh(o.data); bm.free()
        shells = [o for o in shells if len(o.data.polygons)]
    pieces = {}
    for o in shells:
        P_ = read(o); o.data.calc_loop_triangles()
        vi = np.empty(len(o.data.loop_triangles) * 3, np.int64); o.data.loop_triangles.foreach_get("vertices", vi)
        t_ = P_[vi.reshape(-1, 3)]; n_ = np.cross(t_[:, 1] - t_[:, 0], t_[:, 2] - t_[:, 0])
        pieces[o.name] = (P_, t_, n_)
    ups = [(t_[:, :, 2].mean(1)[n_[:, 2] > 0.9 * np.linalg.norm(n_, axis=1)], np.linalg.norm(n_, axis=1)[n_[:, 2] > 0.9 * np.linalg.norm(n_, axis=1)])
           for _, t_, n_ in pieces.values()]
    hz, ha = np.concatenate([u[0] for u in ups]), np.concatenate([u[1] for u in ups])
    hist, edges = np.histogram(hz, bins=np.arange(hz.min() - 1, hz.max() + 2, 1.0), weights=ha)
    level = float(np.percentile(hz, 1)) if CITY.get("cave") else float(CITY["level"]) if "level" in CITY else float(edges[hist.argmax()] + 0.5)
    plane = level + clip
    print("city: main floor at", round(level, 1), "cut at", round(plane, 1), "; floors by area:",
          [(round(float(edges[k])), int(hist[k] / 2)) for k in np.argsort(-hist)[:8]])
    def drawn(z):
        """A height drawn up towards the main floor past `shallow` yards under it."""
        deep_ = level - shallow - z
        return np.where(deep_ > 0, level - shallow - deep_ * squeeze, z)
    def slid(z):
        """How far north a spot at the drawn height z goes: what lies low shows south of its place in the tilted view, so
        past a few yards down it is slid back, and stands in the picture where it stands on a plan, under its opening."""
        return np.maximum(level - 7.0 - z, 0) * math.tan(tilt_)

    # A way that climbs out of the city (CITY["climbs"], its groups: the Undercity's sewer, up 55 yards to its mouth)
    # would go with the cut: it is let down to the main floor, by its own floor's height at each spot, its walls as high
    # over that as they are, so it is opened as the halls are
    lit_at = {k: v[0] for k, v in pieces.items()}                            # where each corner was, for its baked light
    steps = []
    climbing = [o for o in shells if any(k in o.data.name.lower() for k in CITY.get("climbs", []))]      # (placed pieces are all "m": the mesh keeps the group's name)
    if CITY.get("climbs"): print("climbing pieces found:", len(climbing))
    for o in climbing:
        _, t_, n_ = pieces[o.name]
        steps.append(t_[n_[:, 2] > 0.7 * np.linalg.norm(n_, axis=1)].mean(1))
    steps = np.concatenate(steps) if steps else np.zeros((0, 3))
    if CITY.get("cave"):
        # (points all over the floor, not a face's middle: a big face beside small ones had no say)
        fine = []
        for _, t_, n_ in pieces.values():
            for q in t_[n_[:, 2] > 0.7 * np.linalg.norm(n_, axis=1)]:
                k = int(np.clip(np.ceil(np.linalg.norm(q - np.roll(q, 1, axis=0), axis=1).max() / 3.0), 1, 40)); ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], float) / k
                fine.append(q[0] + ij[:, :1] * (q[1] - q[0]) + ij[:, 1:] * (q[2] - q[0]))
        steps = np.concatenate(fine); steps = steps[np.unique(np.round(steps / 1.5).astype(int), axis=0, return_index=True)[1]]
        for o in list(keep):
            if o.get("city") == 1:
                m_ = np.array(o.matrix_world @ (sum((Vector(b) for b in o.bound_box), Vector()) / 8)); d_ = np.abs(steps - m_)
                if not ((np.hypot(d_[:, 0], d_[:, 1]) < 5) & (d_[:, 2] < 14)).any(): keep.remove(o); bpy.data.objects.remove(o, do_unlink=True)
        steps = steps[:0]                        # (nothing is let down to one floor here)
    if len(steps):
        ground_ = KDTree(len(steps))
        for k, q in enumerate(steps): ground_.insert((q[0], q[1], 0), k)
        ground_.balance()
        def let_down(P):
            out_ = np.empty(len(P))
            for k, q in enumerate(P):
                near_ = [(steps[i_][2], 1 / (d_ + 2.0)) for _, i_, d_ in ground_.find_n((q[0], q[1], 0), 10)]
                out_[k] = max(sum(a * w for a, w in near_) / sum(w for _, w in near_) - level, 0.0)
            return out_
        for o in climbing:
            P_, t_, n_ = pieces[o.name]; P2 = P_.copy(); P2[:, 2] -= let_down(P_)
            vi = np.empty(len(o.data.loop_triangles) * 3, np.int64); o.data.loop_triangles.foreach_get("vertices", vi)
            t2 = P2[vi.reshape(-1, 3)]; pieces[o.name] = (P2, t2, np.cross(t2[:, 1] - t2[:, 0], t2[:, 2] - t2[:, 0]))
        def beside(q):
            """How far a thing standing in the way goes down with it: 0 for anything not in it."""
            _, i_, d_ = ground_.find((q[0], q[1], 0))
            return float(let_down(np.array([q]))[0]) if d_ < 14 and abs(q[2] - steps[i_][2]) < 25 else 0.0
        climbs_ = {o.name for o in climbing}
        print("let down to the main floor:", len(climbing), "pieces, from up to", round(float(steps[:, 2].max() - level), 1), "yards over it")
    else:
        def beside(q): return 0.0
        climbs_ = set()
    # opened, it is put back where it was (CITY["back"]): it climbs in the picture as it does in the game, up to its mouth
    back_ = bool(CITY.get("back")) and bool(climbs_)
    def lifted(P):
        """How far up it goes back: from nothing where it leaves the city (there it would lie over the halls) to all of it 150 yards on ("whole": all of it everywhere)."""
        if CITY["back"] == "whole": return let_down(P)
        on_ = np.clip((steps[:, 0].max() - P[:, 0]) / 150.0, 0, 1); return let_down(P) * on_ * on_ * (3 - 2 * on_)

    # the baked light, by place: each corner takes its own (corners shared by faces lit apart, their mean); eased so the
    # dim halls read and the brightest spots keep their colour
    bake = np.load(f"{folder}/baked.npz") if os.path.exists(f"{folder}/baked.npz") else None
    M_city = np.array(CITY_AT[0]) if CITY_AT else np.eye(4)
    def eased(c):
        top_ = np.maximum(c.max(-1, keepdims=True), 1e-4)
        g_ = float(CITY.get("bake_gain", 5.0))
        return c / top_ * (1 - np.exp(-g_ * top_))
    if bake is not None:
        B_ = bake["at"].astype(np.float64) @ M_city[:3, :3].T + M_city[:3, 3]; BC = eased(bake["colour"].astype(np.float64))
        key = lambda P: (np.round(P * 20).astype(np.int64) * np.array([73856093, 19349663, 83492791])).sum(1)
        ks = key(B_); order = np.argsort(ks); ks = ks[order]
        uq, st_, ct_ = np.unique(ks, return_index=True, return_counts=True)
        mean_ = np.add.reduceat(BC[order], st_, axis=0) / ct_[:, None]
        tree = KDTree(len(B_[::4]))
        for k, p in enumerate(B_[::4]): tree.insert(p, k)
        tree.balance()
        def light_at(P):
            k = key(P); at_ = np.clip(np.searchsorted(uq, k), 0, len(uq) - 1); hit = uq[at_] == k
            out_ = mean_[at_].copy()
            for q in np.nonzero(~hit)[0]: out_[q] = BC[::4][tree.find(P[q])[1]]
            return out_, hit
    gain = float(CITY.get("bake", 1.35))
    def lit(m, prop):
        """The material gives out its texture's colour times the light baked there (a prop: the light at its spot)."""
        if not m or not m.use_nodes or m.get("lit") or bake is None: return
        m["lit"] = 1
        t = m.node_tree; b = t.nodes.get("Principled BSDF")
        if not b or any(l.to_socket == b.inputs["Emission Color"] for l in t.links): return      # lava, lit already
        src = next((l.from_socket for l in t.links if l.to_socket == b.inputs["Base Color"]), None)
        if src is None: return
        if prop: li = t.nodes.new("ShaderNodeObjectInfo").outputs["Color"]
        else:
            an = t.nodes.new("ShaderNodeAttribute"); an.attribute_name = "baked"; li = an.outputs["Color"]
        mu = t.nodes.new("ShaderNodeVectorMath"); mu.operation = "MULTIPLY"
        t.links.new(src, mu.inputs[0]); t.links.new(li, mu.inputs[1])
        # less in the corners, under shelves and along the foot of a wall, where little light comes: the baked light alone
        # lies evenly on everything, and the city looked flat
        ao_ = t.nodes.new("ShaderNodeAmbientOcclusion"); ao_.inputs["Distance"].default_value = float(CITY.get("ao_reach", 10.0)); ao_.samples = 8
        pw = t.nodes.new("ShaderNodeMath"); pw.operation = "POWER"; pw.inputs[1].default_value = float(CITY.get("ao", 1.6))
        t.links.new(ao_.outputs["AO"], pw.inputs[0])
        sc = t.nodes.new("ShaderNodeVectorMath"); sc.operation = "SCALE"
        t.links.new(mu.outputs["Vector"], sc.inputs[0]); t.links.new(pw.outputs[0], sc.inputs["Scale"]); mu = sc
        t.links.new(mu.outputs["Vector"], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = gain

    # A roof is more than its downward faces: the sides of its ribs and stalactites face the camera too (the crystals
    # over Ironforge's throne room hid it). Each group's pieces come a material each, so a room's material that faces
    # down far more than up is its roof, and goes whole.
    id_roof = {}; fam = {}
    for o in shells:
        _, t_, n_ = pieces[o.name]; mi = np.empty(len(o.data.loop_triangles), np.int32); o.data.loop_triangles.foreach_get("material_index", mi)
        ar_ = np.linalg.norm(n_, axis=1); nz = n_[:, 2] / np.maximum(ar_, 1e-9)
        for k in np.unique(mi):
            m = o.data.materials[k] if len(o.data.materials) else None
            s_ = mi == k; key_ = (re.sub(r"\d*(\.\d+)?$", "", o.name), m.name if m else "")
            f = fam.setdefault(key_, [0.0, 0.0, 0.0, []])
            f[0] += ar_[s_ & (nz > 0.3)].sum(); f[1] += ar_[s_ & (nz < -0.3)].sum(); f[2] += ar_[s_].sum(); f[3].append((o.name, int(k)))
    for key_, (u_, d_, all_, who) in fam.items():
        if d_ > 5 * u_ and d_ > 0.35 * all_ and not (CITY.get("solid") and re.search(CITY["solid"], key_[1].lower())):        # (but what is known to be more than a roof)
            for w_ in who: id_roof[w_] = 1
    slimy, stays = {}, set()
    roofless = {}                                             # each piece's triangles that are no roof
    for o in shells:
        mi = np.empty(len(o.data.loop_triangles), np.int32); o.data.loop_triangles.foreach_get("material_index", mi)
        # what stands in the rooms and is taller than the cut (CITY["whole"], by its material: Blackrock's statues and their chains) stays whole
        tall_m = [k for k, m in enumerate(o.data.materials) if m and CITY.get("whole") and re.search(CITY["whole"], m.name.lower())]
        slimy[o.name] = np.isin(mi, [k for k, m in enumerate(o.data.materials) if m and "slime" in m.name.lower() and "floor" not in m.name.lower()])
        roofless[o.name] = ~np.isin(mi, [k for (n, k) in id_roof if n == o.name] + tall_m)
        for k in tall_m: id_roof.pop((o.name, k), None); stays.add((o.name, k))
    print("roof materials:", sum(1 for f in fam.values() if f[1] > 5 * f[0] and f[1] > 0.35 * f[2]), "of", len(fam))
    hits = tot = gone_n = 0
    ext = []
    # A cave (CITY["cave"]) has no main floor: each of its rooms is cut that high over its own floor, wherever that is, as one
    # room may lie over another. For the cut its walls are let down by the floor under them, and lifted again after
    room_of, floor_of, lowered = {}, {}, {}
    if CITY.get("cave"):
        names_g = sorted({g_["groupName"].lower() for g_ in meta_["groups"] if g_.get("groupName")}, key=len, reverse=True)
        for o in shells: room_of[o.name] = next((k for k in names_g if re.match(r"(.*_)?" + re.escape(k) + r"\d*(\.\d+)?$", o.data.name.lower())), o.data.name.lower())
        for g_ in set(room_of.values()):
            pts = []
            for o in shells:
                if room_of[o.name] != g_: continue
                _, t_, n_ = pieces[o.name]
                for q in t_[n_[:, 2] > 0.7 * np.linalg.norm(n_, axis=1)]:
                    k = int(np.clip(np.ceil(np.linalg.norm(q - np.roll(q, 1, axis=0), axis=1).max() / 3.0), 1, 40)); ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], float) / k
                    pts.append(q[0] + ij[:, :1] * (q[1] - q[0]) + ij[:, 1:] * (q[2] - q[0]))
            if not pts: continue
            pts = np.concatenate(pts); pts = pts[np.unique(np.round(pts / 1.5).astype(int), axis=0, return_index=True)[1]]; kd_ = KDTree(len(pts))
            for k, q in enumerate(pts): kd_.insert((q[0], q[1], 0), k)
            kd_.balance(); floor_of[g_] = (kd_, pts)
        tall_c = float(CITY["cave"])
    def floor_under(P, g_):
        """How high the floor of a room lies under each place, evened over the nearest of it."""
        kd_, pts = floor_of[g_]; out_ = np.empty(len(P))
        for k, q in enumerate(P):
            near_ = [(pts[i_][2], 1 / (d_ + 1.5)) for _, i_, d_ in kd_.find_n((q[0], q[1], 0), 8)]; out_[k] = sum(a * w for a, w in near_) / sum(w for _, w in near_)
        return out_
    for o in shells:
        P_, t_, n_ = pieces[o.name]; me_ = o.data
        for m in me_.materials:
            img = next((n for n in m.node_tree.nodes if n.type == "TEX_IMAGE"), None) if m and m.use_nodes else None
            if img and m.name.split(".")[0] in CUTOUT:
                m.node_tree.links.new(img.outputs["Alpha"], m.node_tree.nodes["Principled BSDF"].inputs["Alpha"])
            lit(m, False)
        if bake is not None:
            c_, h_ = light_at(lit_at[o.name]); hits += int(h_.sum()); tot += len(h_)
            at_ = me_.color_attributes.new("baked", "FLOAT_COLOR", "POINT")
            at_.data.foreach_set("color", np.c_[c_, np.ones(len(c_))].astype(np.float32).reshape(-1))
        for a_ in [a for a in me_.attributes if a.name == "custom_normal"]: me_.attributes.remove(a_)
        # into the world, so the cut is one level plane; then the faces turned away, and the depth drawn up
        me_.vertices.foreach_set("co", P_.reshape(-1)); o.matrix_world = Matrix.Identity(4); me_.update()
        bm = bmesh.new(); bm.from_mesh(me_)
        bm.normal_update()
        away = [f for f in bm.faces if (id_roof.get((o.name, f.material_index)) or 0) or (f.normal.dot(Vector(to_cam)) < 0.01 and f.calc_area() > 1e-6)]
        gone_n += len(away); bmesh.ops.delete(bm, geom=away, context="FACES")
        in_room = room_of.get(o.name) in floor_of
        if in_room and bm.verts:
            for v, z in zip(bm.verts, floor_under([v.co for v in bm.verts], room_of[o.name])): v.co.z -= z
            t2 = t_.copy().reshape(-1, 3); t2[:, 2] -= floor_under(t2, room_of[o.name]); t2 = t2.reshape(-1, 3, 3); lowered.setdefault(room_of[o.name], {})[o.name] = (t2, np.cross(t2[:, 1] - t2[:, 0], t2[:, 2] - t2[:, 0]))
        whole_ = [f for f in bm.faces if (o.name, f.material_index) in stays]
        if whole_: bmesh.ops.split(bm, geom=whole_); whole_ = [f for f in bm.faces if (o.name, f.material_index) in stays]
        spare_ = {e for f in whole_ for e in (f, *f.edges, *f.verts)}
        bmesh.ops.bisect_plane(bm, geom=[e for e in (*bm.verts, *bm.edges, *bm.faces) if e not in spare_], plane_co=(0, 0, tall_c if in_room else plane), plane_no=(0, 0, 1), clear_outer=True)
        if in_room and bm.verts:
            for v, z in zip(bm.verts, floor_under([v.co for v in bm.verts], room_of[o.name])): v.co.z += z
        bm.to_mesh(me_); bm.free()
        co = np.empty(len(me_.vertices) * 3); me_.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
        if not len(co): continue
        up_b = lifted(co) if back_ and o.name in climbs_ else 0.0
        co[:, 2] = drawn(co[:, 2]); co[:, 1] += slid(co[:, 2]); co[:, 2] += up_b; me_.vertices.foreach_set("co", co.reshape(-1)); me_.update(); ext.append(co)
    # The walls given their thickness (the model's are sheets): along each wall's cut a pale strip of stone, CITY["wall"]
    # yards wide, away from its room. The far walls are cut at the plane; the near ones, turned away and gone, come back
    # as a low kerb with its outer face, so a room is closed all round and still open to the eye.
    wide, kerb = float(CITY.get("wall", 1.6)), level + float(CITY.get("kerb", 3.0))
    if not CITY.get("cave"): wall_strips({k: (v[1], v[2]) for k, v in pieces.items() if not (back_ and k in climbs_)}, roofless, plane, kerb, to_cam, wide, CITY.get("cap", (0.42, 0.36, 0.30)), 0.12 if CITY.get("cap") else 0.22)
    pit_ob = None
    if CITY.get("pit") and lowered:
        # the rock it lies in, with a kerb round its rooms (cavepit.py)
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import cavepit
        rooms_ = []
        for g_, tris_g in lowered.items():
            for k_, (t2, n2) in tris_g.items():
                ok_ = roofless[k_] & (n2[:, 2] > -.5 * np.linalg.norm(n2, axis=1)); rooms_.append((pieces[k_][1][ok_], t2[ok_][:, :, 2]))
        def land_(x, y):
            i_, j_ = np.clip(x / c, 0, N - 1.001), np.clip(-y / c, 0, N - 1.001); a_, b_ = j_.astype(int), i_.astype(int); fv_, fu_ = j_ - a_, i_ - b_; Zq = np.nan_to_num(Z)
            a2, b2 = np.minimum(a_ + 1, N - 1), np.minimum(b_ + 1, N - 1); return (Zq[a_, b_] * (1 - fu_) + Zq[a_, b2] * fu_) * (1 - fv_) + (Zq[a2, b_] * (1 - fu_) + Zq[a2, b2] * fu_) * fv_
        F_ = cavepit.field(rooms_, land_, tall_c, int(CITY.get("uid") or 1), tilt_, CITY["pit"]); pit_ob, co = cavepit.build(bpy, scene, F_, CITY["pit"]["picture"], CITY["pit"]["hue"], CITY["pit"]); ext.append(co)
        mark("pit built"); print("pit:", F_["rock"].shape, "cells of", round(F_["cs"], 2), "yards;", len(co), "corners"); lowered = {}
    for g_, tris_g in lowered.items():
        was_ = set(scene.objects); wall_strips(tris_g, roofless, tall_c, float(CITY.get("kerb", 3.0)), to_cam, wide, CITY.get("cap", (0.42, 0.36, 0.30)), 0.12, inside=lambda q, kd_=floor_of[g_][0]: kd_.find((q[0], q[1], 0))[2] < 1.6)
        for o in [o for o in scene.objects if o not in was_]:
            co = np.empty(len(o.data.vertices) * 3); o.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3); co[:, 2] += floor_under(co, g_); o.data.vertices.foreach_set("co", co.reshape(-1)); o.data.update()
    if back_:
        was_ = set(scene.objects); wall_strips({k: (v[1], v[2]) for k, v in pieces.items() if k in climbs_}, roofless, plane, kerb, to_cam, wide)
        for o in [o for o in scene.objects if o not in was_]:
            co = np.empty(len(o.data.vertices) * 3); o.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3); co[:, 2] += lifted(co); o.data.vertices.foreach_set("co", co.reshape(-1)); o.data.update()
    if bake is not None: print("baked light matched on", hits, "of", tot, "corners")
    print("faces turned away removed:", gone_n)
    props_gone = 0
    for o in [o for o in keep if o.get("city") == 1]:
        mid = np.array(o.matrix_world @ (sum((Vector(b) for b in o.bound_box), Vector()) / 8))
        fall_ = beside(mid)
        if fall_: o.matrix_world = Matrix.Translation((0, 0, -fall_)) @ o.matrix_world; bpy.context.view_layer.update(); mid[2] -= fall_
        zs = [(o.matrix_world @ Vector(b)).z for b in o.bound_box]
        if CITY.get("pours") and re.search(CITY["pours"], (o.name + " " + o.data.name + " " + " ".join(m_.name for m_ in o.data.materials if m_)).lower()):
            # what pours from the walls (falls of lava): from the cut down, drawn up with the room it falls in; from high on a wall that is gone, not at all
            if max(zs) > plane + 20 or round_ and math.hypot(mid[0] - round_[0], mid[1] - round_[1]) > round_[2]: bpy.data.objects.remove(o, do_unlink=True); props_gone += 1; continue
            me_ = o.data.copy(); me_.transform(o.matrix_world); o.matrix_world = Matrix.Identity(4); bm = bmesh.new(); bm.from_mesh(me_)
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces), plane_co=(0, 0, plane), plane_no=(0, 0, 1), clear_outer=True)
            for v in bm.verts: v.co.z = float(drawn(v.co.z)); v.co.y += float(slid(v.co.z))
            bm.to_mesh(me_); bm.free(); o.data = me_; continue
        # what stands over the cut, roofs made as props (the crystals over Ironforge's throne room), and what hangs from
        # far above (the Undercity's falls of slime)
        if mid[2] > plane or o.get("roof") or max(zs) - min(zs) > 3 * clip:
            bpy.data.objects.remove(o, do_unlink=True); props_gone += 1; continue
        if bake is not None:
            o.color = (*BC[::4][tree.find((mid[0], mid[1], mid[2] + fall_))[1]], 1.0)
            for m in o.data.materials: lit(m, True)
        base = o.matrix_world.translation.z
        to = float(drawn(base))
        o.matrix_world = Matrix.Translation((0, float(slid(to)), to - base + (float(lifted(mid[None])[0]) if back_ and fall_ else 0))) @ o.matrix_world
    if round_:
        # rock under the road that runs round it, which has gaps (where a statue's foot stood on it, that the cut took): the lake showed through them
        ro_ = np.concatenate([t_[nn[:, 2] > .8 * np.linalg.norm(nn, axis=1)].reshape(-1, 3) for P_, t_, nn in pieces.values()]); rr_ = np.hypot(ro_[:, 0] - round_[0], ro_[:, 1] - round_[1]); in_r = round_[2] * .86
        ro_ = ro_[(rr_ > in_r) & (rr_ < round_[2] * 1.12) & (ro_[:, 2] > deep_ + 8) & (ro_[:, 2] < plane - 6)]; kd1_ = KDTree(len(ro_))
        for i_, q in enumerate(ro_): kd1_.insert((q[0], q[1], 0), i_)
        kd1_.balance(); vs_, fs_, na_, rs_ = [], [], 180, np.linspace(in_r * 1.02, round_[2] * .97, 5)      # (no wider than the road: it lies lower, and stood out under it to the south)
        for a_ in range(na_):
            for r_ in rs_:
                x_, y_ = round_[0] + r_ * math.cos(a_ / na_ * 2 * math.pi), round_[1] + r_ * math.sin(a_ / na_ * 2 * math.pi); near_ = kd1_.find_n((x_, y_, 0), 24)
                z_r = float(np.min([ro_[i_][2] for _, i_, _ in near_])) - 7.0; z_d = float(drawn(z_r)); vs_.append((x_, y_ + float(slid(z_d)), z_d))
        m_n = len(rs_)
        flat_ = np.array([v[2] for v in vs_]).reshape(na_, m_n).min(1); flat_ = np.min([np.roll(flat_, k_) for k_ in range(-9, 10)], 0)      # (under the lowest of the road near by, or it stood through it in spikes)
        vs_ = [(v[0], v[1], float(flat_[i_ // m_n])) for i_, v in enumerate(vs_)]
        for a_ in range(na_):
            for k_ in range(m_n - 1): p_, q_ = a_ * m_n + k_, ((a_ + 1) % na_) * m_n + k_; fs_.append((p_, p_ + 1, q_ + 1, q_))
        um_ = bpy.data.materials.new("underroad"); um_.use_nodes = True; ub_ = um_.node_tree.nodes["Principled BSDF"]; ub_.inputs["Base Color"].default_value = (0.055, 0.042, 0.033, 1); ub_.inputs["Roughness"].default_value = 1.0
        ub_.inputs["Emission Color"].default_value = (0.05, 0.032, 0.02, 1); ub_.inputs["Emission Strength"].default_value = 0.5
        me_ = bpy.data.meshes.new("underroad"); me_.from_pydata(vs_, [], fs_); me_.materials.append(um_); scene.collection.objects.link(bpy.data.objects.new("underroad", me_)); print("rock under the road:", len(fs_))
        if CITY.get("beds"):
            um_ = um_.copy(); um_.name = "bed"; ub_ = um_.node_tree.nodes["Principled BSDF"]; ub_.inputs["Base Color"].default_value = ub_.inputs["Emission Color"].default_value = (0.062, 0.05, 0.029, 1)
        for x_, y_, r_, z_ in CITY.get("beds", []):          # (and under rooms of another picture, where their walls and the rock round them do not meet: the model's x, y, how far and how high)
            m_ = (at0_ @ np.array([x_, y_, z_, 1]))[:3]; r_ *= float(np.linalg.norm(at0_[:3, 0])); z_d = float(drawn(m_[2]))
            be_ = bpy.data.meshes.new("bed"); be_.from_pydata([(m_[0] + r_ * math.cos(a), m_[1] + float(slid(z_d)) + r_ * math.sin(a), z_d) for a in np.linspace(0, 2 * math.pi, 49)[:-1]], [], [tuple(range(48))]); be_.materials.append(um_)
            scene.collection.objects.link(bpy.data.objects.new("bed", be_))
    print("props over the cut:", props_gone)

    # its liquids (wmowater.py's, in the block's water): in the city's footprint, over their own beds; deep lava is in
    # the model itself (the canals' molten floors). The pools are the map's own water, their depth measured on
    # their beds (the block's is measured on the mountain over them)
    wob = bpy.data.objects.get("water")
    if wob is not None:
        n_ = len(wob.data.polygons); ce = np.empty(n_ * 3); wob.data.polygons.foreach_get("center", ce)
        ce = ce.reshape(-1, 3) @ mw_(wob)[:3, :3].T + mw_(wob)[:3, 3]
        cs = 2.0; allp = np.concatenate(ext); ox_, oy_ = allp[:, 0].min() - 8, allp[:, 1].min() - 8
        shape = (int((allp[:, 1].max() - oy_) / cs) + 8, int((allp[:, 0].max() - ox_) / cs) + 8)
        bed = np.full(shape, np.inf)
        for P_, t_, nn in pieces.values():
            t_ = t_[nn[:, 2] > 0.5 * np.linalg.norm(nn, axis=1)]
            if not len(t_): continue
            side = np.clip(np.ceil(np.max(np.linalg.norm(t_ - np.roll(t_, 1, axis=1), axis=2), axis=1) / cs * 1.5), 1, 120).astype(int)
            for k in np.unique(side):
                G = t_[side == k]; ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], float) / k
                Q = (G[:, None, 0] + ij[None, :, :1] * (G[:, None, 1] - G[:, None, 0]) + ij[None, :, 1:] * (G[:, None, 2] - G[:, None, 0])).reshape(-1, 3)
                j = np.clip(((Q[:, 1] - oy_) / cs).astype(int), 0, shape[0] - 1); i = np.clip(((Q[:, 0] - ox_) / cs).astype(int), 0, shape[1] - 1)
                np.minimum.at(bed, (j, i), Q[:, 2])
        i = ((ce[:, 0] - ox_) / cs).astype(int); j = ((ce[:, 1] - oy_) / cs).astype(int)
        inb = (i >= 0) & (j >= 0) & (i < shape[1]) & (j < shape[0])
        i, j = np.clip(i, 0, shape[1] - 1), np.clip(j, 0, shape[0] - 1)
        fine_ = (inb if CITY.get("liquids", 1) else np.zeros(n_, bool)) & (bed[j, i] <= ce[:, 2] + 1) & (bed[j, i] >= ce[:, 2] - 25) & (ce[:, 2] < plane) & (ce[:, 2] > level - float(CITY.get("liquid_depth", 400.0)))
        if round_: fine_ &= np.hypot(ce[:, 0] - round_[0], ce[:, 1] - round_[1]) < round_[2]
        at_ = wob.data.color_attributes.get("depth")
        if at_ is not None:
            nl = len(wob.data.loops); vi = np.empty(nl, np.int64); wob.data.loops.foreach_get("vertex_index", vi)
            wv = np.empty(len(wob.data.vertices) * 3); wob.data.vertices.foreach_get("co", wv); wv = wv.reshape(-1, 3)[vi]
            own = np.empty(nl * 4, np.float32); at_.data.foreach_get("color", own); own = own.reshape(-1, 4)
            pi = np.empty(nl, np.int64)
            ls = np.empty(n_, np.int64); wob.data.polygons.foreach_get("loop_start", ls); lt_ = np.empty(n_, np.int64); wob.data.polygons.foreach_get("loop_total", lt_)
            pi = np.repeat(np.arange(n_), lt_)
            keep_l = fine_[pi] & (LQ[wj, wi][pi] == 0)
            # the bed round each corner, evened over a few yards so the game's squares do not show in the colour
            q = wv[keep_l]; dsum = np.zeros(len(q)); dcnt = np.zeros(len(q))
            for dy in range(-3, 4):
                for dx in range(-3, 4):
                    jj_ = np.clip(((q[:, 1] - oy_) / cs).astype(int) + dy, 0, shape[0] - 1); ii_ = np.clip(((q[:, 0] - ox_) / cs).astype(int) + dx, 0, shape[1] - 1)
                    b_ = bed[jj_, ii_]; ok_ = np.isfinite(b_)
                    dsum += np.where(ok_, np.clip(q[:, 2] - np.where(ok_, b_, 0), 0, 25), 0); dcnt += ok_
            td = np.clip(dsum / np.maximum(dcnt, 1) / float(CITY.get("pool_deep", 16.0)), 0, 1)[:, None] ** 0.6
            sh_ = np.array(S.get("shallow_real", (0.035, 0.13, 0.14))); dp_ = np.array(S.get("deep_real", (0.004, 0.028, 0.045)))
            lo_a, hi_a = S.get("water_alpha_range", (0.35, 0.95))
            own[keep_l] = np.concatenate([sh_ * (1 - td) + dp_ * td, lo_a + (hi_a - lo_a) * td], 1)
            at_.data.foreach_set("color", own.reshape(-1))
            # no sun down here: the water gives back a little of its own colour, as the halls' light would light it
            wmat = wob.data.materials[0].node_tree; wp = wmat.nodes["Principled BSDF"]
            vc = next(n for n in wmat.nodes if n.type == "VERTEX_COLOR")
            wmat.links.new(vc.outputs["Color"], wp.inputs["Emission Color"]); wp.inputs["Emission Strength"].default_value = float(CITY.get("pool_light", 0.8))
        bm = bmesh.new(); bm.from_mesh(wob.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[k] for k in np.nonzero(~fine_)[0]], context="FACES")
        # (the game's liquid is squares four yards wide: its outline eased into a curve)
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.05)      # its squares share no corners as they come
        rim_ = {v: [e.other_vert(v) for e in v.link_edges if e.is_boundary] for v in bm.verts if v.is_boundary}
        for _ in range(12):
            to_ = {v: sum((q.co for q in qs), v.co * 1.0) / (len(qs) + 1) for v, qs in rim_.items() if qs}
            for v, c_ in to_.items(): v.co = c_
        for v in bm.verts:
            v.co.z = float(drawn(v.co.z)); v.co.y += float(slid(v.co.z))
        bm.to_mesh(wob.data); bm.free()
        # and its lava the molten stone of the model's own canals, laid on from above
        molten = next((i_ for i_ in bpy.data.images if "molten" in i_.filepath.lower()), None)
        if molten is None and CITY.get("molten"): molten = bpy.data.images.load(CITY["molten"])
        if molten and len(wob.data.materials) > 1:
            lv = bpy.data.materials.new("molten"); lv.use_nodes = True; lt = lv.node_tree; lb_ = lt.nodes["Principled BSDF"]
            ge = lt.nodes.new("ShaderNodeNewGeometry"); mp_ = lt.nodes.new("ShaderNodeMapping")
            mp_.inputs["Scale"].default_value = (1 / 22.0,) * 3; lt.links.new(ge.outputs["Position"], mp_.inputs["Vector"])
            ti = lt.nodes.new("ShaderNodeTexImage"); ti.image = molten; lt.links.new(mp_.outputs["Vector"], ti.inputs["Vector"])
            if round_ or CITY.get("molten"):    # (a lake of it: the same stone larger and turned, one or the other by slow patches, or its squares show)
                mp_.inputs["Scale"].default_value = (1 / 34.0,) * 3
                m2_ = lt.nodes.new("ShaderNodeMapping"); m2_.inputs["Scale"].default_value = (1 / 53.0,) * 3; m2_.inputs["Rotation"].default_value = (0, 0, 0.9); lt.links.new(ge.outputs["Position"], m2_.inputs["Vector"])
                t2_ = lt.nodes.new("ShaderNodeTexImage"); t2_.image = molten; lt.links.new(m2_.outputs["Vector"], t2_.inputs["Vector"])
                no_ = lt.nodes.new("ShaderNodeTexNoise"); no_.inputs["Scale"].default_value = 1 / 38.0; lt.links.new(ge.outputs["Position"], no_.inputs["Vector"])
                ra_ = lt.nodes.new("ShaderNodeMapRange"); ra_.inputs["From Min"].default_value, ra_.inputs["From Max"].default_value = 0.42, 0.58; lt.links.new(no_.outputs[0], ra_.inputs[0])
                mx_ = lt.nodes.new("ShaderNodeMixRGB"); lt.links.new(ra_.outputs[0], mx_.inputs["Fac"]); lt.links.new(ti.outputs["Color"], mx_.inputs["Color1"]); lt.links.new(t2_.outputs["Color"], mx_.inputs["Color2"]); ti = mx_
            tn = lt.nodes.new("ShaderNodeMixRGB"); tn.blend_type = "MULTIPLY"; tn.inputs["Fac"].default_value = 1.0
            tn.inputs["Color2"].default_value = (1.0, 0.45, 0.22, 1); lt.links.new(ti.outputs["Color"], tn.inputs["Color1"])
            lt.links.new(tn.outputs["Color"], lb_.inputs["Emission Color"]); lb_.inputs["Emission Strength"].default_value = S.get("lava_glow", 1.0)
            lb_.inputs["Base Color"].default_value = (0, 0, 0, 1)
            wob.data.materials[1] = lv
            if CITY.get("molten"):              # (and the model's own sheet of it, wider than the lake: it lay round it as a bright hem)
                for o in shells:
                    for k_, m in enumerate(o.data.materials):
                        if m and "burningsteppslava" in m.name.lower(): o.data.materials[k_] = lv
            if round_:
                z_l = float(np.median([v.co.z for v in wob.data.vertices])) if len(wob.data.vertices) else None
                if z_l is not None:
                    ang_ = np.linspace(0, 2 * math.pi, 97)[:-1]; ys_ = float(np.median([v.co.y for v in wob.data.vertices])) * 0
                    dm_ = bpy.data.meshes.new("lake"); sl_ = float(slid(z_l))
                    dm_.from_pydata([(round_[0] + round_[2] * math.cos(a), round_[1] + sl_ + round_[2] * math.sin(a), z_l - 0.3) for a in ang_], [], [tuple(range(len(ang_)))]); dm_.materials.append(lv)
                    scene.collection.objects.link(bpy.data.objects.new("lake", dm_))
        print("city liquids kept:", int(fine_.sum()), "cells")

    for n_ in scene.world.node_tree.nodes:
        if n_.type == "BACKGROUND":
            # (the sky the water mirrors kept, dimmer: seen in reflections alone, it is what makes it water)
            n_.inputs["Strength"].default_value = float(CITY.get("ambient", 0.22)) if n_.name == "Background" else float(CITY.get("mirror", 0.7))
            if n_.name == "Background": n_.inputs["Color"].default_value = (*CITY.get("ambient_colour", (0.95, 0.86, 0.78)), 1)
    # a soft key from the north-west, for form: it throws the walls' and the furniture's shadows on the floors
    key_ = bpy.data.objects.new("key", bpy.data.lights.new("key", "SUN")); key_.data.energy = float(CITY.get("key", 2.0))
    key_.data.angle = math.radians(9); key_.data.color = (1.0, 0.9, 0.78)
    kd = Vector((math.sin(math.radians(315)) * math.cos(math.radians(42)), math.cos(math.radians(315)) * math.cos(math.radians(42)), math.sin(math.radians(42))))
    key_.rotation_euler = kd.to_track_quat("Z", "Y").to_euler(); scene.collection.objects.link(key_)
    # Slime glows on what stands beside it: it lies under its walkways and shines up past them, so a string of soft green
    # lights hangs just over it (as over Dalaran's ring), one a CITY["slime_step"] yards
    if CITY.get("slime_lamp"):
        step_ = float(CITY.get("slime_step", 12.0)); spots = {}
        for o in shells:
            _, t_, n_ = pieces[o.name]
            names_ = [(m.name.lower() if m else "") for m in o.data.materials]
            if not any("slime" in q and "floor" not in q for q in names_): continue
            sl = slimy.get(o.name)
            if sl is None or not sl.any(): continue
            for tri in t_[sl & (n_[:, 2] > 0.8 * np.linalg.norm(n_, axis=1))]:
                k = int(np.clip(np.ceil(np.max(np.linalg.norm(tri - np.roll(tri, 1, axis=0), axis=1)) / 3), 1, 40))
                for i_ in range(k + 1):
                    for j_ in range(k + 1 - i_):
                        q = tri[0] + (tri[1] - tri[0]) * i_ / k + (tri[2] - tri[0]) * j_ / k
                        s_ = spots.setdefault((int(q[0] // step_), int(q[1] // step_), back_ and o.name in climbs_), [0, np.zeros(3)]); s_[0] += 1; s_[1] += q
        full = np.percentile([s[0] for s in spots.values()], 80) if spots else 1
        for (_, _, climbs_up), (n_s, tot_) in spots.items():
            if n_s < 0.12 * full: continue
            q = tot_ / n_s; z_ = float(drawn(q[2]))
            ld = bpy.data.lights.new("slime", "POINT"); ld.energy = float(CITY["slime_lamp"]) * min(1.0, n_s / full)
            ld.color = CITY.get("slime_colour", (0.30, 1.0, 0.06)); ld.shadow_soft_size = 4.0
            lo = bpy.data.objects.new("slime", ld); lo.location = (q[0], q[1] + float(slid(z_)), max(z_, level - 6) + 9.0 + (float(lifted(q[None])[0]) if climbs_up else 0.0)); lo.visible_camera = False; lo.visible_glossy = False
            scene.collection.objects.link(lo)
        print("slime lights:", len(spots))
    lit_n = 0
    for p_ in globals().get("city_lamps", []):
        fall_ = beside(p_); p_ = (p_[0], p_[1], p_[2] - fall_)
        if p_[2] > plane + 4: continue
        ld = bpy.data.lights.new("lamp", "POINT"); ld.energy = float(CITY.get("lamp", 250.0))
        ld.color = CITY.get("lamp_colour", (1.0, 0.62, 0.3)); ld.shadow_soft_size = 0.6
        lo = bpy.data.objects.new("lamp", ld); z_ = float(drawn(p_[2])); lo.location = (p_[0], p_[1] + float(slid(z_)), z_ + (float(lifted(np.array([p_]))[0]) if back_ and fall_ else 0)); scene.collection.objects.link(lo); lit_n += 1
    print("lamps:", lit_n)
    # the view drawn in to the city itself (its corners as the tilted camera sees them), so its pixels all go on it
    allp = np.concatenate(ext); edge_ = 4.0 if pit_ob else 24.0
    seen_n = allp[:, 1] + allp[:, 2] * math.tan(tilt_)
    vx, vy = (allp[:, 0].min() - edge_) / TILE, -(seen_n.max() + edge_) / TILE
    vw, vh = (allp[:, 0].max() + edge_) / TILE - vx, -(seen_n.min() - edge_) / TILE - vy
    json.dump([vx, vy, vw, vh], open(f"{folder}/city_view.json", "w"))
    print("view", [round(v, 3) for v in (vx, vy, vw, vh)])

# the camera: orthographic, looking down and tilted north; taller frame so the ground it covers matches w x h tiles
tilt = math.radians(S["tilt"])
cx, cy = (vx + vw / 2) * TILE, -(vy + vh / 2) * TILE
r0, r1, q0, q1 = int(vy * 128), int((vy + vh) * 128), int(vx * 128), int((vx + vw) * 128)
zc = float(S.get("aim_z", 0.0))   # sea level for every block (so a tile's edge falls in the same place whichever block renders it); aim_z only for close-up tests
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
cam.data.type = "ORTHO"
cam.data.sensor_fit = "HORIZONTAL"                    # the scale is the picture's width, in a tall picture too (left to itself, its longer side's)
cam.data.ortho_scale = vw * TILE
cam.data.clip_end = 100000
D = 20000
# S["yaw"] turns the view about the vertical (0: north up; 45: an isometric diamond, looking north-west... north-east)
yaw = math.radians(S.get("yaw", 0))
back = (-D * math.sin(tilt) * -math.sin(yaw), -D * math.sin(tilt) * math.cos(yaw))
cam.location = (cx + back[0], cy + back[1], zc + D * math.cos(tilt))
cam.rotation_euler = (tilt, 0, yaw)
scene.collection.objects.link(cam)
scene.camera = cam

r = scene.render
r.engine = "CYCLES"
r.resolution_x = int(vw * S["px"])
r.resolution_y = int(round(vh * S["px"] * math.cos(tilt)))
r.resolution_percentage = 100
r.film_transparent = bool(CITY.get("cut"))                  # a city cut away lies on the map: clear round it
if CITY.get("cut"): r.image_settings.color_mode = "RGBA"
r.filepath = f"{folder}/" + S.get("name", "render") + ".png"
scene.view_settings.view_transform = "Standard"
if S.get("shoulder"):
    # a shoulder for the brightest light: the middle as it was, light from 0.6 to twice white eased into the top, so
    # sunlit snow keeps its detail instead of clipping to flat white (a quarter of Dun Morogh did)
    vs = scene.view_settings
    vs.use_curve_mapping = True
    cm = vs.curve_mapping
    cm.use_clip = False
    cm.clip_max_x = 2.0
    c_ = cm.curves[3]                                       # the combined curve, for all three channels
    while len(c_.points) > 2:
        c_.points.remove(c_.points[1])
    c_.points[0].location = (0.0, 0.0); c_.points[1].location = (2.0, 1.0)
    c_.points.new(0.6, 0.6); c_.points.new(1.0, 0.84)
    cm.update()
cy_ = scene.cycles
cy_.samples = int(S["samples"])
cy_.use_denoising = True
prefs = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA"):
    try:
        prefs.compute_device_type = kind
        prefs.get_devices()
        for d in prefs.devices: d.use = d.type != "CPU"
        if any(d.use for d in prefs.devices):
            cy_.device = "GPU"
            print("device", kind, [d.name for d in prefs.devices if d.use])
            break
    except Exception as e:
        print("no", kind, e)
# The parchment version (S["parchment"], for the fog of war's look): the same scene as an old map drawn on paper. Every
# surface is the paper, lit by the same sun so the land stands in relief; contour lines in ink every 50 yards (every
# fifth heavier), as wide on the picture however steep, and thinned out where they would crowd; hatching on the slopes
# turned from the sun; the water a pale cool wash; outlines and the coast inked by Freestyle. No lamps, flames or glow.
if S.get("parchment"):
    PP = S["parchment"] if isinstance(S["parchment"], dict) else {}
    ink_rgb = PP.get("ink", (0.20, 0.12, 0.06))
    def paper_tree(m, ground=False, water=False):
        m.use_nodes = True; t = m.node_tree; t.nodes.clear(); N_ = t.nodes.new; L_ = t.links.new
        out = N_("ShaderNodeOutputMaterial"); bs = N_("ShaderNodeBsdfDiffuse"); bs.inputs["Roughness"].default_value = 1.0
        geo = N_("ShaderNodeNewGeometry"); sep = N_("ShaderNodeSeparateXYZ"); L_(geo.outputs["Position"], sep.inputs[0])
        def math_(op, a, b=None, v=None):
            n_ = N_("ShaderNodeMath"); n_.operation = op
            for i_, x_ in enumerate((a, b)):
                if x_ is None: continue
                if isinstance(x_, (int, float)): n_.inputs[i_].default_value = x_
                else: L_(x_, n_.inputs[i_])
            if v is not None: n_.inputs[2].default_value = v      # (how far the smooth minimum and maximum round off)
            return n_.outputs[0]
        def noise_(scale, detail=4.0):
            nz = N_("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = scale; nz.inputs["Detail"].default_value = detail
            L_(geo.outputs["Position"], nz.inputs["Vector"]); return nz.outputs["Fac"]
        # the paper: warm, mottled at three sizes (yards: some 400, 60 and 8), foxed in spots
        tone = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", noise_(1 / 400.), .5), .16), 1.0)
        tone = math_("ADD", tone, math_("MULTIPLY", math_("SUBTRACT", noise_(1 / 60.), .5), .10))
        tone = math_("ADD", tone, math_("MULTIPLY", math_("SUBTRACT", noise_(1 / 8., 2.), .5), .06))
        base = PP.get("paper", (0.80, 0.70, 0.50)) if not water else PP.get("sea", (0.62, 0.64, 0.56))
        rgb = N_("ShaderNodeRGB"); rgb.outputs[0].default_value = (*base, 1)
        col = N_("ShaderNodeMix"); col.data_type = "RGBA"; col.blend_type = "MULTIPLY"; col.inputs["Factor"].default_value = 1.0
        L_(rgb.outputs[0], col.inputs[6]); L_(tone, col.inputs[7]); colour = col.outputs[2]
        if ground:
            exag = float(S["exag"])
            nrm = N_("ShaderNodeSeparateXYZ"); L_(geo.outputs["Normal"], nrm.inputs[0])
            nzc = math_("MAXIMUM", nrm.outputs[2], .05)
            tan_ = math_("DIVIDE", math_("SQRT", math_("SUBTRACT", 1.0, math_("MULTIPLY", nzc, nzc))), nzc)      # slope of the drawn (raised) land
            h = math_("DIVIDE", sep.outputs[2], exag)                                                            # yards of height
            def contour(every, wide, strength):
                f = math_("FRACT", math_("DIVIDE", h, every))
                d = math_("MULTIPLY", math_("MINIMUM", f, math_("SUBTRACT", 1.0, f)), every * exag)              # raised height off the line
                ground_d = math_("DIVIDE", d, math_("MAXIMUM", tan_, .02))                                        # ground off the line, yards
                line = math_("SUBTRACT", 1.0, math_("SMOOTH_MIN", math_("DIVIDE", ground_d, wide), 1.0, .3))
                spacing = math_("DIVIDE", every * exag, math_("MAXIMUM", tan_, .02))
                keep = math_("SMOOTH_MAX", math_("SUBTRACT", math_("DIVIDE", spacing, wide * 4.0), 1.0), 0.0, .2)      # crowded: gone
                return math_("MULTIPLY", math_("MULTIPLY", math_("MAXIMUM", line, 0.0), math_("MINIMUM", keep, 1.0)), strength)
            ink_amt = math_("MAXIMUM", contour(PP.get("every", 50.0), PP.get("line", 1.1), PP.get("minor", .45)), contour(PP.get("every", 50.0) * 5, PP.get("line", 1.1) * 1.8, PP.get("major", .70)))
            # hatching: diagonal strokes on the slopes turned from the sun
            sx, sy, sz = to_sun
            facing = math_("ADD", math_("ADD", math_("MULTIPLY", nrm.outputs[0], sx), math_("MULTIPLY", nrm.outputs[1], sy)), math_("MULTIPLY", nrm.outputs[2], sz))
            dark = math_("MINIMUM", math_("MAXIMUM", math_("DIVIDE", math_("SUBTRACT", PP.get("hatch_below", .40), facing), .30), 0.0), 1.0)
            stroke = math_("FRACT", math_("DIVIDE", math_("ADD", sep.outputs[0], math_("MULTIPLY", sep.outputs[1], -1.0)), PP.get("hatch", 3.2)))
            hatch = math_("MULTIPLY", math_("LESS_THAN", math_("ABSOLUTE", math_("SUBTRACT", stroke, .5)), math_("MULTIPLY", dark, .28)), .55)
            ink_amt = math_("MINIMUM", math_("MAXIMUM", ink_amt, math_("MULTIPLY", hatch, PP.get("hatching", 0.0))), .9)
            ink = N_("ShaderNodeRGB"); ink.outputs[0].default_value = (*ink_rgb, 1)
            mx = N_("ShaderNodeMix"); mx.data_type = "RGBA"; L_(ink_amt, mx.inputs["Factor"]); L_(colour, mx.inputs[6]); L_(ink.outputs[0], mx.inputs[7]); colour = mx.outputs[2]
        if not water:
            ao_ = N_("ShaderNodeAmbientOcclusion"); ao_.inputs["Distance"].default_value = S.get("ao_reach", 30.0)
            am = N_("ShaderNodeMix"); am.data_type = "RGBA"; am.blend_type = "MULTIPLY"; am.inputs["Factor"].default_value = .55
            L_(colour, am.inputs[6]); L_(ao_.outputs["AO"], am.inputs[7]); colour = am.outputs[2]
        L_(colour, bs.inputs["Color"]); L_(bs.outputs[0], out.inputs["Surface"])
        return m
    paper_m = paper_tree(bpy.data.materials.new("paper"))
    ground_m = paper_tree(bpy.data.materials.new("paper_ground"), ground=True)
    water_m = paper_tree(bpy.data.materials.new("paper_water"), water=True)
    for ob in list(scene.objects):
        if ob.type == "LIGHT" and ob is not sun: ob.hide_render = True
        if ob.type != "MESH": continue
        nm = ob.name.lower()
        if nm.startswith(("flame", "halo", "glow", "smoke")): ob.hide_render = True; continue
        if not PP.get("water", 1) and nm.startswith(("water", "pool", "lake")): ob.hide_render = True; continue      # (no water: its beds drawn as land)
        if PP.get("bare", 1) and ob is not ground and not nm.startswith(("water", "far")): ob.hide_render = True; continue      # (no buildings: the map's own show what is there once found)
        m_ = ground_m if ob is ground else water_m if nm.startswith("water") else paper_m
        ob.data.materials.clear(); ob.data.materials.append(m_)
        if len(ob.data.polygons): ob.data.polygons.foreach_set("material_index", np.zeros(len(ob.data.polygons), np.int32))
    bg.inputs["Color"].default_value = (1.0, 0.97, 0.90, 1); bg.inputs["Strength"].default_value = PP.get("sky", 1.3)
    if scene.world.node_tree.nodes.get("World Output") and bg.outputs[0].links:
        scene.world.node_tree.links.new(bg.outputs[0], scene.world.node_tree.nodes["World Output"].inputs["Surface"])
    sun.data.energy = PP.get("sun", 2.6)
    if PP.get("freestyle", 1):
        r_ = scene.render; r_.use_freestyle = True; r_.line_thickness_mode = "ABSOLUTE"; r_.line_thickness = PP.get("outline", 1.2)
        fs = bpy.context.view_layer.freestyle_settings; fs.crease_angle = math.radians(PP.get("crease", 120))
        ls = fs.linesets[0] if fs.linesets else fs.linesets.new("ink")
        ls.select_by_visibility = True; ls.select_by_edge_types = True
        ls.select_silhouette = True; ls.select_border = True; ls.select_crease = False; ls.select_contour = False
        if ls.linestyle is None: ls.linestyle = bpy.data.linestyles.new("ink")
        ls.linestyle.color = ink_rgb; ls.linestyle.alpha = .85; ls.linestyle.thickness = PP.get("outline", 1.2)
    S["name"] = S.get("name", "render") + "_parchment"; scene.render.filepath = f"{folder}/" + S["name"] + ".png"
    print("parchment: materials swapped;", sorted({(o.name.split(".")[0], o.data.materials[0].name if o.type == "MESH" and o.data.materials else "") for o in scene.objects if o.type == "MESH" and not o.hide_render and o.name[:1] not in "bm"}))
mark("scene built, " + str(len(scene.objects)) + " objects")
bpy.ops.render.render(write_still=True)
print("wrote", r.filepath, r.resolution_x, r.resolution_y); mark("picture")
# (the cards the flames are drawn on stay out of the passes after this, which show every surface as solid)
for o in [o for o in scene.objects if o.name.startswith("flame")]: o.hide_render = True

def one_material(me, m, done={}):
    """A mesh all of one material: once, however many objects stand for it."""
    if done.get(me.name) == m.name: return
    done[me.name] = m.name
    me.materials.clear(); me.materials.append(m)
    me.polygons.foreach_set("material_index", np.zeros(len(me.polygons), np.int32)); me.update()

# The parts pass (a cave in its pit): red its rooms, green the rock, by how near the hole's edge it is (none at the rooms, 0.8 at the edge).
if CITY.get("cut") and CITY.get("pit") and pit_ob:
    def told(rgb=None):
        m_ = bpy.data.materials.new("told"); m_.use_nodes = True; tt = m_.node_tree; tt.nodes.clear(); e_ = tt.nodes.new("ShaderNodeEmission"); o_ = tt.nodes.new("ShaderNodeOutputMaterial"); tt.links.new(e_.outputs[0], o_.inputs["Surface"])
        if rgb: e_.inputs["Color"].default_value = (*rgb, 1); return m_
        a_ = tt.nodes.new("ShaderNodeAttribute"); a_.attribute_name = "pit"; s_ = tt.nodes.new("ShaderNodeSeparateColor"); tt.links.new(a_.outputs["Color"], s_.inputs[0]); c_ = tt.nodes.new("ShaderNodeCombineColor")
        k_ = tt.nodes.new("ShaderNodeMath"); k_.operation = "MULTIPLY"; k_.inputs[1].default_value = 1.6; tt.links.new(s_.outputs[1], k_.inputs[0]); tt.links.new(k_.outputs[0], c_.inputs[1]); c_.inputs[2].default_value = 1.0; tt.links.new(c_.outputs[0], e_.inputs["Color"]); return m_
    red_, rock_ = told((1, 0, 0)), told()
    for ob in scene.objects:
        if ob.type == "MESH": one_material(ob.data, rock_ if ob is pit_ob else red_)
        elif ob.type == "LIGHT": ob.hide_render = True
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0
    cy_.samples = 8; cy_.use_denoising = False; scene.view_settings.view_transform = "Raw"; scene.view_settings.look = "None"; scene.view_settings.use_curve_mapping = False; r.dither_intensity = 0
    r.filepath = f"{folder}/" + S.get("name", "render") + "_parts.png"; bpy.ops.render.render(write_still=True); print("wrote", r.filepath); mark("pass")

# The where pass (S["where"]): the same view again, each pixel's world spot as colour (red east, green north, blue
# height, across the block), for finish.py's mist and cloud shadows. One sample, every surface the
# same flat emission, nothing else changed.
if S.get("where") and not CITY.get("cut"):
    zlo, zhi = S.get("where_z", (-200.0, 600.0))
    em = bpy.data.materials.new("where"); em.use_nodes = True
    t = em.node_tree; t.nodes.clear()
    geo = t.nodes.new("ShaderNodeNewGeometry"); sep = t.nodes.new("ShaderNodeSeparateXYZ")
    t.links.new(geo.outputs["Position"], sep.inputs["Vector"])
    def scale_(socket, lo, hi):
        mr = t.nodes.new("ShaderNodeMapRange"); mr.inputs["From Min"].default_value = lo; mr.inputs["From Max"].default_value = hi
        t.links.new(socket, mr.inputs["Value"]); return mr.outputs["Result"]
    size = N * c
    comb = t.nodes.new("ShaderNodeCombineColor")
    t.links.new(scale_(sep.outputs["X"], 0, size), comb.inputs[0])
    t.links.new(scale_(sep.outputs["Y"], -size, 0), comb.inputs[1])
    t.links.new(scale_(sep.outputs["Z"], zlo * S["exag"], zhi * S["exag"]), comb.inputs[2])
    e = t.nodes.new("ShaderNodeEmission"); t.links.new(comb.outputs["Color"], e.inputs["Color"])
    out = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(e.outputs["Emission"], out.inputs["Surface"])
    for ob in scene.objects:
        if ob.type == "MESH":
            one_material(ob.data, em)
    for ob in [o for o in scene.objects if o.type == "LIGHT"]: ob.hide_render = True
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0
    cy_.samples = 1; cy_.use_denoising = False
    scene.view_settings.view_transform = "Raw"; scene.view_settings.look = "None"
    scene.view_settings.use_curve_mapping = False          # the shoulder would bend the positions
    r.dither_intensity = 0
    r.filepath = f"{folder}/" + S.get("name", "render") + "_where.png"
    bpy.ops.render.render(write_still=True)
    print("wrote", r.filepath); mark("pass")

# The water pass (S["water_mask"]): the same view, water white and everything else black (lava too), for finish.py's
# reflections of the shores in the water. One sample, flat emission, a black sky.
if S.get("water_mask") and "water" in bpy.data.objects:
    def flat(rgb):
        m_ = bpy.data.materials.new("flat"); m_.use_nodes = True; tt = m_.node_tree; tt.nodes.clear()
        e_ = tt.nodes.new("ShaderNodeEmission"); e_.inputs["Color"].default_value = (*rgb, 1)
        o_ = tt.nodes.new("ShaderNodeOutputMaterial"); tt.links.new(e_.outputs["Emission"], o_.inputs["Surface"])
        return m_
    black, white = flat((0, 0, 0)), flat((1, 1, 1))
    wob = bpy.data.objects["water"]
    for ob in scene.objects:
        if ob.type == "MESH" and ob is not wob:
            one_material(ob.data, black)
    wob.data.materials.clear(); wob.data.materials.append(white); wob.data.materials.append(black)
    wob.data.polygons.foreach_set("material_index", (~np.isin(LQ[wj, wi], (0, 4))).astype(np.int32))
    for ob in [o for o in scene.objects if o.type == "LIGHT"]: ob.hide_render = True
    dark = bpy.data.worlds.new("dark"); dark.use_nodes = True
    dark.node_tree.nodes["Background"].inputs["Strength"].default_value = 0
    scene.world = dark
    cy_.samples = 1; cy_.use_denoising = False
    scene.view_settings.view_transform = "Raw"; scene.view_settings.look = "None"
    scene.view_settings.use_curve_mapping = False
    r.dither_intensity = 0
    r.filepath = f"{folder}/" + S.get("name", "render") + "_water.png"
    bpy.ops.render.render(write_still=True)
    print("wrote", r.filepath); mark("pass")

# The gone pass (an opened city): white where what was taken off would be the nearest thing seen, black elsewhere.
if ghosts:
    def flat2(rgb):
        m_ = bpy.data.materials.new("flat2"); m_.use_nodes = True; tt = m_.node_tree; tt.nodes.clear()
        e_ = tt.nodes.new("ShaderNodeEmission"); e_.inputs["Color"].default_value = (*rgb, 1)
        o_ = tt.nodes.new("ShaderNodeOutputMaterial"); tt.links.new(e_.outputs["Emission"], o_.inputs["Surface"]); return m_
    b2, w2, tr2, gr2 = flat2((0, 0, 0)), flat2((1, 1, 1)), flat2((0, 0, 1)), flat2((0, 1, 0));       # (green: a cave's own mouth, which stays)
    own = {}; gset = set(ghosts)
    for o in ghosts:                                                    # (their meshes may be other things' too)
        k_ = o.data.name
        if k_ not in own: own[k_] = o.data.copy()
        o.data = own[k_]; o.visible_camera = True
    for ob in scene.objects:
        if ob.type == "MESH": one_material(ob.data, gr2 if ob in CAVE_FACE else (tr2 if ob.get("tree") else w2) if ob in gset else b2)   # (blue: a tree cleared for the view)
    for ob in [o for o in scene.objects if o.type == "LIGHT"]: ob.hide_render = True
    dark2 = bpy.data.worlds.new("dark2"); dark2.use_nodes = True
    dark2.node_tree.nodes["Background"].inputs["Strength"].default_value = 0
    scene.world = dark2; cy_.samples = 4; cy_.use_denoising = False
    scene.view_settings.view_transform = "Raw"; scene.view_settings.look = "None"; scene.view_settings.use_curve_mapping = False
    r.filepath = f"{folder}/" + S.get("name", "render") + "_gone.png"
    bpy.ops.render.render(write_still=True)
    print("wrote", r.filepath); mark("pass")
