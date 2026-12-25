"""The hole a cave lies in: rock built round its rooms in the same scene (blend_render.py's cut, with CITY["pit"]), so that both are lit alike,
throw their shadows on one another and are cut by one edge.

A cave may lie a hundred yards under its hill, and seen leaning the whole of such a hole would be wall. So the hole is not the hill's own depth: behind
its rooms the rock stands some fifteen yards over their walls, before them it starts at the floor, or it would hide them, and rises a little. Where the
rock ends is the hole's edge: broken, not faded, and past it lies the map as it is. Nothing is dug where the land itself is no higher than the floor."""
import math
import numpy as np


def fbm(rng, shape, cs, sizes):
    """Uneven noise, 0 to 1, of several sizes in yards."""
    out, all_ = np.zeros(shape, np.float32), 0.0
    for yards, much in sizes:
        k = yards / cs; q = rng.random((int(shape[0] / k) + 4, int(shape[1] / k) + 4)).astype(np.float32); v, u = np.arange(shape[0]) / k, np.arange(shape[1]) / k
        a, b = v.astype(int), u.astype(int); fv, fu = (v - a)[:, None], (u - b)[None]; fv, fu = fv * fv * (3 - 2 * fv), fu * fu * (3 - 2 * fu)
        out += much * ((q[a][:, b] * (1 - fu) + q[a][:, b + 1] * fu) * (1 - fv) + (q[a + 1][:, b] * (1 - fu) + q[a + 1][:, b + 1] * fu) * fv); all_ += much
    return out / all_


def chunks(rng, shape, cs, yards):
    """Blocks of stone: a value each, and how near the crack between two one is (0 on it)."""
    k = yards / cs; h, w = int(shape[0] / k) + 3, int(shape[1] / k) + 3; px, py, val = rng.random((h, w)), rng.random((h, w)), rng.random((h, w))
    v, u = np.mgrid[0:shape[0], 0:shape[1]].astype(np.float32) / k; a, b = v.astype(int), u.astype(int); one = np.full(shape, 9e9, np.float32); two = one.copy(); own = np.zeros(shape, np.float32)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            r, c = np.clip(a + i, 0, h - 1), np.clip(b + j, 0, w - 1); d = np.hypot(r + py[r, c] - v, c + px[r, c] - u)
            near = d < one; two = np.where(near, one, np.minimum(two, d)); own = np.where(near, val[r, c], own); one = np.where(near, d, one)
    return own, np.clip((two - one) * k * cs, 0, None)


def nearest(mask):
    """For every cell the row and column of the nearest one of the mask (jump flooding)."""
    h, w = mask.shape; v, u = np.mgrid[0:h, 0:w].astype(np.int32); r = np.where(mask, v, -9999).astype(np.int32); c = np.where(mask, u, -9999).astype(np.int32)
    best = np.where(mask, 0, 1 << 30).astype(np.int64); step = 1 << max(0, int(math.ceil(math.log2(max(h, w)))) - 1)
    while step >= 1:
        for i in (-step, 0, step):
            for j in (-step, 0, step):
                if not i and not j: continue
                a0, a1, b0, b1 = max(0, -i), min(h, h - i), max(0, -j), min(w, w - j)
                if a0 >= a1 or b0 >= b1: continue
                r2, c2 = r[a0 + i:a1 + i, b0 + j:b1 + j], c[a0 + i:a1 + i, b0 + j:b1 + j]
                d = (r2.astype(np.int64) - v[a0:a1, b0:b1]) ** 2 + (c2.astype(np.int64) - u[a0:a1, b0:b1]) ** 2; s = (r2 >= 0) & (d < best[a0:a1, b0:b1])
                r[a0:a1, b0:b1] = np.where(s, r2, r[a0:a1, b0:b1]); c[a0:a1, b0:b1] = np.where(s, c2, c[a0:a1, b0:b1]); best[a0:a1, b0:b1] = np.where(s, d, best[a0:a1, b0:b1])
        step //= 2
    return r, c


def blur(a, cells):
    """Evened over some cells (a box, three times)."""
    n = max(1, int(round(cells))); k = np.ones(2 * n + 1) / (2 * n + 1)
    for _ in range(3):
        for ax in (0, 1):
            p = np.pad(a, [(n, n) if q == ax else (0, 0) for q in (0, 1)], mode="edge"); s = np.cumsum(p, axis=ax, dtype=np.float64); z = np.zeros_like(np.take(s, [0], ax)); s = np.concatenate([z, s], ax)
            m = 2 * n + 1; a = ((np.take(s, range(m, s.shape[ax]), ax) - np.take(s, range(0, s.shape[ax] - m), ax)) / m).astype(np.float32)
    return a


step = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def spread(tris, over, cs):
    """Points all over some triangles, one a cell or so: their place, and how high they are over their floor."""
    out = []; side = np.linalg.norm(tris - np.roll(tris, 1, axis=1), axis=2).max(1); many = np.clip(np.ceil(side / cs * 1.3), 1, 160).astype(int)
    for k in np.unique(many):
        s = many == k; ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], np.float32) / k; G, H = tris[s], over[s]
        for p in range(0, len(G), max(1, 400000 // len(ij))):
            g, h = G[p:p + max(1, 400000 // len(ij))], H[p:p + max(1, 400000 // len(ij))]
            out.append(np.concatenate([(g[:, None, 0] + ij[None, :, :1] * (g[:, None, 1] - g[:, None, 0]) + ij[None, :, 1:] * (g[:, None, 2] - g[:, None, 0])),
                                       (h[:, None, 0] + ij[None, :, 0] * (h[:, None, 1] - h[:, None, 0]) + ij[None, :, 1] * (h[:, None, 2] - h[:, None, 0]))[..., None]], 2).reshape(-1, 4))
    return np.concatenate(out)


def field(rooms, land, tall, seed, tilt, opts):
    """rooms: [(triangles in the world, their corners' heights over the floor)]; land(x, y): the land's height. The rock as a grid."""
    P = np.concatenate([spread(t, h, .7) for t, h in rooms if len(t)]); P = P[(P[:, 3] < tall - .4) & (P[:, 3] > -60)]
    big = max(np.ptp(P[:, 0]), np.ptp(P[:, 1])); size = float(np.clip(big / 70, .62, 1.0)); grown = size * (1 + .55 * float(np.clip((big - 130) / 300, 0, 1))); back, side, front = (v * grown for v in opts.get("wide", (10.0, 11.0, 9.0))); up_b, up_s, up_f = (v * grown for v in opts.get("up", (17.0, 11.0, 6.0)))
    margin = max(back, side, front) * 1.6 + 6; cs = float(np.clip((big + 2 * margin) / 900, .3, .8)); ox, oy = P[:, 0].min() - margin, P[:, 1].min() - margin
    shape = (int((np.ptp(P[:, 1]) + 2 * margin) / cs) + 1, int((np.ptp(P[:, 0]) + 2 * margin) / cs) + 1); rng = np.random.default_rng(seed)
    j, i = ((P[:, 1] - oy) / cs).astype(int), ((P[:, 0] - ox) / cs).astype(int); over = np.full(shape, np.inf, np.float32); np.minimum.at(over, (j, i), P[:, 3].astype(np.float32))
    roof = np.full(shape, np.inf, np.float32); np.minimum.at(roof, (j, i), P[:, 2].astype(np.float32)); foot = np.full(shape, np.inf, np.float32); np.minimum.at(foot, (j, i), (P[:, 2] - P[:, 3]).astype(np.float32))
    def whole(m, yards):                     # its small gaps closed, its outline eased
        r, c = nearest(m); v, u = np.mgrid[0:shape[0], 0:shape[1]]; wide = np.hypot(r - v, c - u) * cs < yards; r, c = nearest(~wide); return blur((np.hypot(r - v, c - u) * cs > yards - cs * .5).astype(np.float32), .9 / cs) > .5
    low, high = whole(over < 1.6, 1.4), whole(np.isfinite(over), 1.4); high |= low; v, u = np.mgrid[0:shape[0], 0:shape[1]]
    def away(m):
        r, c = nearest(m); return np.hypot(r - v, c - u) * cs, (v - r) * cs, r, c
    dl, nl, _, _ = away(low); dh, nh, r, c = away(high); fr, fc = nearest(np.isfinite(foot)); lie = foot[fr, fc]
    for _ in range(2): lie = blur(lie, 2.2 / cs)              # (from one room's floor to the next's, no step)
    s = blur(np.where(dh > 0, nh / np.maximum(dh, 1e-3), np.where(dl > 0, nl / np.maximum(dl, 1e-3), 0)).astype(np.float32), 1.2 / cs)      # 1: behind the rooms, to the north; -1: before them
    behind = step(s, -.75, -.05); d = dh * behind + dl * (1 - behind)
    wide = np.where(s > 0, side + (back - side) * step(s, .2, .9), side + (front - side) * step(-s, .2, .9)); tall_ = np.where(s > 0, up_s + (up_b - up_s) * step(s, .1, .9), up_s + (up_f - up_s) * step(-s, .1, .9))
    own, crack = chunks(rng, shape, cs, 8.5 * max(size, .7)); own2, crack2 = chunks(rng, shape, cs, 3.6 * max(size, .7)); soft = fbm(rng, shape, cs, ((34, .5), (13, .3), (5, .2)))
    t = d / (wide * (.5 + .55 * soft + .4 * blur(own, .5 / cs) + .1 * blur(own2, .4 / cs)))                     # 0 at the rooms, 1 at the hole's edge
    # the land itself may be lower than all that, as it is by the way in: there is less to dig, and at the floor nothing
    ground = land(ox + (u + .5) * cs, oy + (v + .5) * cs).astype(np.float32)
    # (but not behind the rooms: seen leaning, what shows there is the hill's near side, whatever the land does beyond it. The rock closes round them)
    ground = np.maximum(ground, lie + 45 * step(s, .15, .6)); deep = ground - lie; gentle = blur(np.clip(deep, 0, 40), 5.0 * max(size, .75) / cs); tall_ = tall_ * step(gentle, 3, 30) ** .8       # (and its walls come down with it, all the way there: they stood up like horns)
    t = np.maximum(t, np.where(high, 0, 1.6 * (1 - step(deep, 1.5, 7.0)))); t = blur(t.astype(np.float32), .45 / cs)
    # a scrap of land left standing between rooms: rock too, unless it is wide enough to be a hill of its own
    out_, seen = t >= 1, np.zeros(shape, bool); r0, c0 = nearest(~out_); far = np.hypot(r0 - v, c0 - u) * cs * out_; peak = far > 17; seen[0] = seen[-1] = seen[:, 0] = seen[:, -1] = True; peak |= seen
    reach = peak & out_
    while True:                              # (all that hangs together with a wide part of it)
        g_ = reach.copy(); g_[1:] |= reach[:-1]; g_[:-1] |= reach[1:]; g_[:, 1:] |= reach[:, :-1]; g_[:, :-1] |= reach[:, 1:]; g_ &= out_
        if (g_ == reach).all(): break
        reach = g_
    t = np.where(out_ & ~reach, .72, t)
    # no horns: where the hole runs out to a point, as by the way in where the land comes down, it ends rounder
    r0, c0 = nearest(t >= 1); core = np.hypot(r0 - v, c0 - u) * cs > 2.2 * max(size, .75); core |= inside_ if (inside_ := (dl == 0) | (dh == 0)).any() else core; r0, c0 = nearest(core); t = np.where((t < 1) & (np.hypot(r0 - v, c0 - u) * cs > 2.4 * max(size, .75)), 1.2, t); t = blur(t.astype(np.float32), .4 / cs)
    first = 1.0 + (tall - 1.8) * behind; q = np.clip(t, 0, 1.15) + .16 * (own - .5) * step(t, .05, .3) * (1 - step(t, .9, 1.05)); ledge = q * 3; ledge = (np.floor(ledge) + step(ledge - np.floor(ledge), .45, 1)) / 3
    even = 1 - .62 * step(t, .72, .95)              # (cracks and blocks end before the edge, or it is all thorns)
    rock = lie + first + tall_ * (.4 * q + .6 * ledge) + (.9 * (own2 - .5) * even + 1.6 * (soft - .5)) * step(d, .8, 3) - (1.3 * (1 - step(crack, 0, 1.0)) + .25 * (1 - step(crack2, 0, .5))) * even * step(d, 1.2, 3)
    rock = np.minimum(rock, np.maximum(ground, lie + 1.0))
    # it may stand before no room: seen leaning, what is higher hides what lies behind it
    least = roof.copy()                      # (the lowest of the floor round about: it is not even)
    for _ in range(max(1, int(1.6 / cs))):
        p = np.pad(least, 1, constant_values=np.inf); least = np.minimum.reduce([p[1:-1, 1:-1], p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]])
    cap = np.where(low, lie - .5, np.where(np.isfinite(roof), np.maximum(roof - .5, lie - .5), np.inf)).astype(np.float32); rise = cs / math.tan(tilt)
    line = np.where(low, lie + .9, np.inf).astype(np.float32)
    for k in range(shape[0] - 2, -1, -1): line[k] = np.minimum(line[k], line[k + 1] + rise * .92)
    rock = np.minimum(rock, line); inside = (dl == 0) | (dh == 0); rock = np.where(inside, np.minimum(rock, cap), rock); r1, c1 = nearest(np.isfinite(roof)); rock = np.where(inside, np.minimum(rock, roof[r1, c1] - .4), rock); rock = np.where(low, np.minimum(lie - .6, least - .45), rock)
    return dict(rock=rock.astype(np.float32), t=t.astype(np.float32), d=d.astype(np.float32), inside=inside, cs=cs, ox=ox, oy=oy, size=size, behind=behind, first=(lie + first).astype(np.float32))


def build(bpy, scene, F, picture, hue, opts):
    """The rock as a mesh, with its stone, its kerb round the rooms and its own sun."""
    rock, t, d, cs = F["rock"], F["t"], F["d"], F["cs"]; h, w = rock.shape
    # the kerb: one line of stone round every room, on the rock's inner edge
    kerb = float(opts.get("kerb", .95)) * max(F["size"], .75); on = (d > 0) & (d < kerb) & ~F["inside"]; z = np.where(on, np.minimum(rock, F["first"]) + .35, rock)
    v, u = np.mgrid[0:h, 0:w]; co = np.stack([F["ox"] + (u + .5) * cs, F["oy"] + (v + .5) * cs, z], -1).reshape(-1, 3); idx = np.arange(h * w).reshape(h, w)
    face = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], -1).reshape(-1, 4); tq = t.reshape(-1); face = face[tq[face].min(1) < 1.12]
    used, face = np.unique(face, return_inverse=True); face = face.reshape(-1, 4); me = bpy.data.meshes.new("pit"); me.from_pydata(co[used].tolist(), [], face.tolist()); me.update()
    me.polygons.foreach_set("use_smooth", np.ones(len(face), bool))
    # (told to the shader as numbers, so its lines are smooth between the grid's corners)
    at = me.color_attributes.new("pit", "FLOAT_COLOR", "POINT"); dd = np.where(F["inside"], -1.0, d); at.data.foreach_set("color", np.stack([dd / 20 + .5, np.clip(t, 0, 2) / 2, F["behind"], np.ones_like(t)], -1).reshape(-1, 4)[used].astype(np.float32).reshape(-1))
    m = bpy.data.materials.new("pitrock"); m.use_nodes = True; T = m.node_tree; N, L = T.nodes.new, T.links.new; b = T.nodes["Principled BSDF"]; b.inputs["Roughness"].default_value = .95; b.inputs["Specular IOR Level"].default_value = .12
    def number(op, a, c, clamp=False):
        n = N("ShaderNodeMath"); n.operation = op; n.use_clamp = clamp
        for k, q in enumerate((a, c)):
            if isinstance(q, (int, float)): n.inputs[k].default_value = q
            else: L(q, n.inputs[k])
        return n.outputs[0]
    def ramp(x, a, c, lo=0.0, hi=1.0):
        n = N("ShaderNodeMapRange"); n.interpolation_type = "SMOOTHSTEP"; L(x, n.inputs["Value"])
        for k, q in (("From Min", a), ("From Max", c), ("To Min", lo), ("To Max", hi)): n.inputs[k].default_value = q
        return n.outputs["Result"]
    geo = N("ShaderNodeNewGeometry")
    def boxed(size, turn=(0, 0, 0), at_=(0, 0, 0)):
        mp = N("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (1 / size,) * 3; mp.inputs["Rotation"].default_value = turn; mp.inputs["Location"].default_value = at_; L(geo.outputs["Position"], mp.inputs["Vector"])
        im = N("ShaderNodeTexImage"); im.image = bpy.data.images.load(picture, check_existing=True); im.projection = "BOX"; im.projection_blend = .3; L(mp.outputs["Vector"], im.inputs["Vector"]); return im.outputs["Color"]
    size = float(opts.get("rock_size", 44.0)) * (.55 + .45 * F["size"]); a, c = boxed(size), boxed(size * 1.63, (.5, .9, 2.1), (.37, .61, .13)); no = N("ShaderNodeTexNoise"); no.inputs["Scale"].default_value = 1 / (size * .8); no.inputs["Detail"].default_value = 3; L(geo.outputs["Position"], no.inputs["Vector"])
    two = N("ShaderNodeMix"); two.data_type = "RGBA"; L(ramp(no.outputs["Fac"], .44, .56), two.inputs["Factor"]); L(a, two.inputs[6]); L(c, two.inputs[7]); grey = N("ShaderNodeRGBToBW"); L(two.outputs[2], grey.inputs[0]); lum = grey.outputs[0]
    # the crags of one painted stone, in the colour of the zone's own rock
    mean = float(opts.get("mean", .16)); tone = N("ShaderNodeMix"); tone.data_type = "RGBA"; tone.blend_type = "MULTIPLY"; tone.inputs["Factor"].default_value = 1; tone.inputs[7].default_value = (*hue, 1)
    lev = number("POWER", number("DIVIDE", lum, mean), float(opts.get("contrast", 1.25))); gy = N("ShaderNodeCombineColor"); [L(lev, gy.inputs[k]) for k in range(3)]; L(gy.outputs[0], tone.inputs[6]); out = tone.outputs[2]
    pa = N("ShaderNodeAttribute"); pa.attribute_name = "pit"; sep = N("ShaderNodeSeparateColor"); L(pa.outputs["Color"], sep.inputs[0]); dist = number("MULTIPLY", number("SUBTRACT", sep.outputs[0], .5), 20.0); edge = number("MULTIPLY", sep.outputs[1], 2.0)
    fine = N("ShaderNodeTexNoise"); fine.inputs["Scale"].default_value = .35; fine.inputs["Detail"].default_value = 4; L(geo.outputs["Position"], fine.inputs["Vector"]); wob = number("MULTIPLY", number("SUBTRACT", fine.outputs["Fac"], .5), .22)
    # darkest at the foot of the wall behind a room, where least of the sky is seen
    foot_ = N("ShaderNodeMix"); foot_.data_type = "RGBA"; foot_.blend_type = "MULTIPLY"; L(number("MULTIPLY", ramp(edge, 0.05, .75, 1.0, 0.0), sep.outputs[2]), foot_.inputs["Factor"]); L(out, foot_.inputs[6]); foot_.inputs[7].default_value = (.5, .5, .54, 1); out = foot_.outputs[2]
    # earth at the top, under the turf
    soil = N("ShaderNodeMix"); soil.data_type = "RGBA"; L(ramp(number("ADD", edge, wob), .8, .93), soil.inputs["Factor"]); L(out, soil.inputs[6]); so = N("ShaderNodeMix"); so.data_type = "RGBA"; so.blend_type = "MULTIPLY"; so.inputs["Factor"].default_value = 1; L(out, so.inputs[6]); so.inputs[7].default_value = (.62, .5, .4, 1); L(so.outputs[2], soil.inputs[7]); out = soil.outputs[2]
    pale = opts.get("cap", (.31, .27, .225)); cap = N("ShaderNodeMix"); cap.data_type = "RGBA"; stone = N("ShaderNodeMix"); stone.data_type = "RGBA"; stone.blend_type = "MULTIPLY"; stone.inputs["Factor"].default_value = .45; stone.inputs[6].default_value = (*pale, 1); L(gy.outputs[0], stone.inputs[7])
    L(number("MULTIPLY", ramp(dist, .02, .16), ramp(dist, kerb * .82, kerb, 1.0, 0.0)), cap.inputs["Factor"]); L(out, cap.inputs[6]); L(stone.outputs[2], cap.inputs[7]); L(cap.outputs[2], b.inputs["Base Color"])
    bump = N("ShaderNodeBump"); bump.inputs["Strength"].default_value = float(opts.get("bump", .55)); bump.inputs["Distance"].default_value = 1.1 * F["size"]; L(lum, bump.inputs["Height"]); L(bump.outputs["Normal"], b.inputs["Normal"])
    me.materials.append(m); ob = bpy.data.objects.new("pit", me); scene.collection.objects.link(ob)
    # its sun: the map's, from the north-west. The rooms have their own light, and get none of it
    ld = bpy.data.lights.new("pitsun", "SUN"); ld.energy = float(opts.get("sun", 4.0)); ld.angle = math.radians(1.5); ld.color = (1.0, .95, .86); lo = bpy.data.objects.new("pitsun", ld); az, al = math.radians(315), math.radians(40)
    from mathutils import Vector
    lo.rotation_euler = Vector((math.sin(az) * math.cos(al), math.cos(az) * math.cos(al), math.sin(al))).to_track_quat("Z", "Y").to_euler(); scene.collection.objects.link(lo)
    only = bpy.data.collections.new("pitonly"); only.objects.link(ob); lo.light_linking.receiver_collection = only
    b.inputs["Emission Color"].default_value = (0, 0, 0, 1); L(cap.outputs[2], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = float(opts.get("fill", .27))      # (the sky's light in its shadows)
    return ob, co[used]
