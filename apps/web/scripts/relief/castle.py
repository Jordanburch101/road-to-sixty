"""Stormwind Keep finished. Forever's keep has its rooms and no outside: the game shows a rough shell over them, a placeholder since
classic, as nobody can go there. Mists' keep is finished, but its rooms lie elsewhere (its throne room a hundred yards further back and
higher, its garden and library each by another way), so it can't just be put in its place. Here it is taken apart, and its towers, houses,
roofs and walls are stood over Forever's own rooms, which stay as they are: PIECES says which piece, from where, to where. The rough shell
gave the plan: its twin round towers, the great one by the throne.

Mists built only what is seen from its streets. Pieces are cut along planes, never by whole faces (which leaves splinters); one with a
good half is that half twice; and behind arches, under roofs and between the pieces stand plain walls of our own in Mists' stone (BODIES,
RAMPART), so that nothing is open from any side. To look at it from all round, with what is open in red, turn the model about in Blender
with backfaces shown.

It is written into the city's own model, in the shell's place, as groups named castle_...: so whatever draws Stormwind draws it, and
opened.py lifts it off the rooms ("lifts"). The model as the game has it is kept beside it (.own.obj, .own.mtl) and read each time.

Usage: blender -b -P castle.py -- <the city's OBJ> <Mists' sw_keep OBJ>     (both from wow.export; Mists' in an export folder of its own,
as the two games' files share names). Everything is in the models' own yards: x and y on the plan, z up."""
import math, os, re, shutil, sys
import bmesh, bpy
import numpy as np
from mathutils import Matrix, Vector

SHELL = r"^mountains"
# Forever's garden has walls and a roof of its own over the arches, unfinished from outside: gone above this height, over the opened rooms' cut
GARDEN, GARDEN_TOP = r"^cloisterinner", 34.0
G = -34.0                                      # from Mists' floors to Forever's
FOOT = 6.0                                     # how far down walls go: well under the ground, which lies at 18
ROOF, BLOCKS, WALK = "mat_mm_strmwnd_roof_02", "mat_mm_strmwnd_wall_05", "mat_mm_strmwnd_int_floor_02"
GRAIN = {BLOCKS: (.0603, .0792), WALK: (.08, .08)}      # how often each stone repeats, along a wall and up it, as on Mists' own


def box(x0, x1, y0, y1):
    return [(-1, 0, -x0), (1, 0, x1), (0, -1, -y0), (0, 1, y1)]


def round_(x, y, r, n=16):
    """Planes round a tower: what stands on its wall goes."""
    return [(math.cos(a), math.sin(a), math.cos(a) * x + math.sin(a) * y + r) for a in np.arange(n) * 2 * math.pi / n]


# A piece: name, groups, the planes it is cut by (x, y, how far: what lies past one goes), the point it is held by, where that goes, and
#   turn (degrees), scale, mirror (east for west), double (its half, and that mirrored: it is held on the line between), only / but (words in
#   its materials' names), top (its highest point's height), over (cut off below)
TOWER = [(1, 0, -322)] + round_(-322, 486, 29)                               # Mists' great round tower, 52 yards across, as Forever's west and east room are
HOUSE = box(-197.6, -165, 540, 612)                                            # and its timbered house, 41 yards deep as the other rooms
SMALL = [(1, 0, -233)] + round_(-233, 331.5, 15)                                           # a tower of its gate
PIECES = [
    # the garden's roof, twice, as Mists' own lacks the corner where its throne stands; and the arcade round it: two sides, turned for the other two
    ("garden", ["cloisterinner"], box(-366.5, -291.5, 532, 621), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(only=["roof"])),
    ("garden", ["cloisterinner"], box(-366.5, -291.5, 532, 621), (-322.5, 576.5, 0), (-368, 385, G + .95), dict(only=["roof"], turn=180)),
    ("arcade", ["westwall"], box(-377, -322.5, 527, 620.5), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(over=8)),
    ("arcade", ["westwall"], box(-377, -322.5, 527, 620.5), (-322.5, 576.5, 0), (-368, 385, G + 1), dict(turn=180, over=8)),
    # the library: a tower with a cone beside it, two small ones at its back
    ("library", ["fronttower"], None, (-162, 327, 78), (-400, 462, 10), {}),
    ("library", ["frontwalls"], SMALL, (-233, 331.5, 0), (-389, 493, 0), dict(top=60, scale=.85, double=True)),
    ("library", ["frontwalls"], SMALL, (-233, 331.5, 0), (-347, 493, 0), dict(top=60, scale=.85, double=True)),
    # the great tower, over the throne: its half without the turret that hung over Mists' roofs
    ("great", ["bigtower"], [(-1, 0, 253)], (-253, 580, 0), (-257, 472, G), dict(double=True)),
    # the hall's walls, with their walk, east and west; and its front, the lion between two turrets
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-254, 487, 0), (-255, 333, G), dict(but=["roof"])),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-254, 487, 0), (-255, 387, G), dict(but=["roof"])),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-262, 487, 0), (-263, 333, G), dict(but=["roof"], mirror=True)),
    ("hall", ["castle", "backofkeep"], box(-236, -221, 489, 543), (-262, 487, 0), (-263, 387, G), dict(but=["roof"], mirror=True)),
    ("front", ["castle"], box(-291, -254.8, 458, 489), (-254.8, 487, 0), (-255.8, 332, G), dict(over=44, double=True, but=["roof_02"])),
    ("front", ["castle"], round_(-278.5, 470.5, 11), (-254.8, 487, 0), (-255.8, 332, G), dict(double=True, only=["roof_02"])),      # (the turrets' cones, without the edge of Mists' hall roof)
    # two round towers, over the west and the east room
    ("west", ["castle"], TOWER, (-322, 486, 0), (-313, 422, G - 3), dict(but=["roof"], double=True)),
    ("east", ["castle"], TOWER, (-322, 486, 0), (-201, 422, G - 3), dict(but=["roof"], double=True)),
    # the square keep, over the petitioners
    ("square", ["sidekeep", "fronttower"], None, (-162, 325, 0), (-190, 368, -20), {}),
    # timbered houses, over the war room and the gallery
    ("war", ["castle", "backofkeep"], HOUSE, (-197.6, 575.5, 0), (-255, 536, G + 2), dict(double=True)),
    ("gallery", ["castle", "backofkeep"], HOUSE, (-197.6, 575.5, 0), (-455, 385, G + 3), dict(double=True, turn=90)),
]
# The city wall's towers, open rings or bare stumps in the game, as they are seen from one side only: a finished one round each (near where, and
# how high over the ring's own top, and its size)
RINGS = [(-479, 334, 5, .84), (-404, 334, 5, .84), (-541, 330, 5, .84), (-216, 315, 3, .9), (-302, 315, 3, .9)]
RING_WIDE = 26.0
# Roofs of our own in Mists' tiles, on walls of our own in its stone: name, from, to, how far the roof reaches either way, how high its eaves and its
# ridge lie, how far the walls stand back under it, how high its edge is, how often its tiles repeat along it, and how many there are up it
BODIES = [
    ("hall", (-264, 336.5), (-264, 452), 28.9, 59.4, 72.4, 2.5, 2.6, .0453, 2.0),
    ("library", (-368, 446), (-368, 496), 24.0, 45.0, 58.5, 2.5, 2.0, .0570, 1.7),
    ("way", (-368, 418), (-368, 450), 12.0, 37.0, 43.8, 2.0, 1.2, .0787, 1.04),       # garden to library
    ("way", (-334, 385), (-288, 385), 11.0, 36.5, 43.2, 2.0, 1.2, .0787, 1.04),       # garden to hall
    ("way", (-436, 385), (-398, 385), 11.0, 37.0, 43.6, 2.0, 1.2, .0787, 1.04),       # gallery to garden
    ("way", (-240, 369), (-205, 369), 10.0, 31.5, 37.5, 2.0, 1.2, .0787, 1.04),       # hall to petitioners
]
# Plain walls behind the pieces' arches, and under what Mists stood on its rock: a plan (its corners), from how low to how high, the stone
RECT = lambda x, y, w, d: [(x - w, y - d), (x + w, y - d), (x + w, y + d), (x - w, y + d)]
DRUM = lambda x, y, r, n=24: [(x + r * math.cos(a), y + r * math.sin(a)) for a in (np.arange(n) + .5) * 2 * math.pi / n]
CORES = [
    ("garden", RECT(-368, 385, 40.5, 40.5), FOOT, 36.0, BLOCKS), ("war", RECT(-255, 536, 20.7, 27.4), FOOT, 33.0, BLOCKS), ("gallery", RECT(-455, 385, 27.4, 20.7), FOOT, 34.0, BLOCKS),
    ("great", DRUM(-257, 472, 34.8), FOOT, 36.0, BLOCKS), ("great", DRUM(-257, 472, 36.8), FOOT, 24.0, BLOCKS), ("great", DRUM(-257, 472, 33.4), 34.0, 72.0, BLOCKS),
    ("hall", RECT(-284, 443, 12, 13), FOOT, 43.0, BLOCKS), ("hall", RECT(-229, 443, 12, 13), FOOT, 43.0, BLOCKS),       # the passages by the throne
    ("west", RECT(-302, 422, 27.5, 27.5), FOOT, 41.0, BLOCKS), ("east", RECT(-208.5, 422, 27.5, 27.5), FOOT, 41.0, BLOCKS),       # the round towers' square feet
    ("front", RECT(-255.5, 332.5, 38, 3), FOOT, 67.0, BLOCKS),
]
INNER = RECT(-368, 385, 20.4, 20.4)            # the wall over the garden's arches, seen from within
# The city's back wall, where the lawn behind it (unfinished.py's) ends: along these, thick, from how low to how high
RAMPART, THICK, DEEP, HIGH = [[(-386, 336), (-318, 321)], [(-198, 321), (-150, 326), (-98, 338), (-74, 352)]], 5.0, -48.0, 23.0


def load(path):
    """An OBJ's pieces, a mesh to each group and material, in the models' own yards."""
    had = set(bpy.data.objects)
    # (with forward slashes Blender loses a texture's path that climbs out of the folder)
    bpy.ops.wm.obj_import(filepath=path.replace("/", os.sep), forward_axis="NEGATIVE_Z", up_axis="Y", use_split_groups=True, use_split_objects=False)
    new = [o for o in bpy.data.objects if o not in had]
    for o in new:
        o.data.transform(o.matrix_world); o.matrix_world = Matrix()
    return new


def piece(kit, name, groups, planes, held, to, turn=0, scale=1.0, mirror=False, double=False, only=(), but=(), top=None, over=None):
    """A piece cut out and moved to where it goes: a mesh for each of its materials."""
    made = []
    for flip in ((False, True) if double else (mirror,)):
        M = (Matrix.Translation(Vector(to)) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Diagonal((-scale if flip else scale, scale, scale, 1))
             @ Matrix.Translation(-Vector(held)))
        for o in kit:
            if not any(re.match(re.escape(g) + r"\d*(\.\d+)?$", o.name.lower()) for g in groups):
                continue
            mat = o.active_material.name.lower()
            if only and not any(w in mat for w in only) or any(w in mat for w in but):
                continue
            bm = bmesh.new(); bm.from_mesh(o.data)
            for a, b, c in planes or []:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(a * c, b * c, 0), plane_no=(a, b, 0), clear_outer=True)
            if over is not None:
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, over), plane_no=(0, 0, 1), clear_inner=True)
            if not bm.faces:
                bm.free(); continue
            bm.transform(M)
            if flip:
                bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
            me = bpy.data.meshes.new("castle_" + name); bm.to_mesh(me); bm.free()
            me.materials.append(o.active_material); made.append(me)
    if top is not None and made:
        up = top - max(v.co.z for me in made for v in me.vertices)
        for me in made: me.transform(Matrix.Translation((0, 0, up)))
    return made


def mesh(name, faces, mat):
    """Faces, each its corners and their places in the picture."""
    me = bpy.data.meshes.new("castle_" + name); v = [p for f, _ in faces for p in f]; k = 0; idx = []
    for f, _ in faces: idx.append(list(range(k, k + len(f)))); k += len(f)
    me.from_pydata(v, [], idx); me.uv_layers.new().data.foreach_set("uv", np.array([t for _, uv in faces for t in uv], np.float32).reshape(-1))
    me.materials.append(bpy.data.materials[mat])
    return me


def upright(a, b, low, high, mat, start=0.0):
    """A wall's face from a to b, looking to its right, in squares of a dozen yards; high may differ at the ends."""
    u, w = GRAIN[mat]; (h0, h1) = high if isinstance(high, tuple) else (high, high); long = math.dist(a, b); n = max(1, round(long / 12)); out = []
    for i in range(n):
        s, t = i / n, (i + 1) / n; p, q = ((a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k) for k in (s, t)); zp, zq = h0 + (h1 - h0) * s, h0 + (h1 - h0) * t
        out.append(([(*p, low), (*q, low), (*q, zq), (*p, zp)], [((start + long * s) * u, low * w), ((start + long * t) * u, low * w), ((start + long * t) * u, zq * w), ((start + long * s) * u, zp * w)]))
    return out


def core(name, plan, low, high, mat, inside=False, lid=True):
    """Plain walls round a plan, their faces out (or in), and a floor on top of those that are solid."""
    faces, along = [], 0.0; ring = plan[::-1] if inside else plan
    for a, b in zip(ring, ring[1:] + ring[:1]): faces += upright(a, b, low, high, mat, along); along += math.dist(a, b)
    if lid and not inside: u = GRAIN[mat][0]; faces.append(([(x, y, high) for x, y in plan], [(x * u, y * u) for x, y in plan]))
    return [mesh(name, faces, mat)]


def body(name, a, b, half, eave, ridge, back, edge, along, up):
    """A ridged roof from a to b, its tiles laid as Mists lays them, on walls with a gable at each end."""
    a, b = Vector(a), Vector(b); d = (b - a).normalized(); s = Vector((d.y, -d.x)); long = (b - a).length; n = max(1, round(long / 12))
    row = [(-half, eave - edge, -.145 * edge * along / .0453 / 1.3), (-half, eave, 0.0), (0, ridge, up), (half, eave, 0.0), (half, eave - edge, -.145 * edge * along / .0453 / 1.3)]
    tiles = []
    for i in range(n):
        l0, l1 = long * i / n, long * (i + 1) / n; p, q = a + d * l0, a + d * l1
        for (x0, z0, v0), (x1, z1, v1) in zip(row, row[1:]):
            tiles.append(([(*(p + s * x1), z1), (*(q + s * x1), z1), (*(q + s * x0), z0), (*(p + s * x0), z0)], [(l0 * along, v1), (l1 * along, v1), (l1 * along, v0), (l0 * along, v0)]))
    # (the walls stop a little under the tiles; the gables follow them)
    w = half - back; h = lambda x: eave + (ridge - eave) * (1 - abs(x) / half) - .4; p, q = a + d * min(1.2, long / 9), b - d * min(1.2, long / 9)
    at = lambda e, x: tuple(e + s * x); walls = upright(at(p, w), at(q, w), FOOT, h(w), BLOCKS) + upright(at(q, -w), at(p, -w), FOOT, h(w), BLOCKS)
    for e, k in ((p, 1), (q, -1)):
        for x0, x1 in ((-w * k, 0), (0, w * k)): walls += upright(at(e, x0), at(e, x1), FOOT, (h(x0), h(x1)), BLOCKS, x0)
    # a footing of big blocks, standing out a little
    f = w + 1.0; foot = [at(a, f), at(b, f), at(b, -f), at(a, -f)]
    return [mesh(name, tiles, ROOF), mesh(name, walls, BLOCKS)] + core(name, foot, FOOT, 23.5, BLOCKS)


def rampart(line):
    """The city's back wall along a line: thick, a walk of stone on top, battlements on both sides."""
    P = [Vector(p) for p in line]; side = []
    for i, p in enumerate(P):
        d = ((P[i] - P[i - 1]).normalized() if i else Vector((0, 0))) + ((P[i + 1] - P[i]).normalized() if i + 1 < len(P) else Vector((0, 0))); d.normalize(); side.append(Vector((d.y, -d.x)))
    right, left = [tuple(p + s * THICK / 2) for p, s in zip(P, side)], [tuple(p - s * THICK / 2) for p, s in zip(P, side)]; faces, walk, teeth = [], [], []; u = GRAIN[WALK][0]
    for i in range(len(P) - 1):
        faces += upright(right[i], right[i + 1], DEEP, HIGH, BLOCKS) + upright(left[i + 1], left[i], DEEP, HIGH, BLOCKS)
        q = [right[i], right[i + 1], left[i + 1], left[i]]; walk.append(([(*c, HIGH) for c in q], [(c[0] * u, c[1] * u) for c in q]))
        d = P[i + 1] - P[i]; long = d.length; d.normalize(); s = Vector((d.y, -d.x)); n = int(long // 4.6)
        for e in (1, -1):
            for k in range(n):
                m = P[i] + d * ((k + .5) * long / n) + s * e * (THICK / 2 - .3); c = [tuple(m + d * x + s * y) for x, y in ((-1.45, -.75), (1.45, -.75), (1.45, .75), (-1.45, .75))]
                teeth += core("wall", c if (Vector(c[1]) - Vector(c[0])).cross(Vector(c[2]) - Vector(c[1])) > 0 else c[::-1], HIGH - .6, HIGH + 3.0, BLOCKS)
    return [mesh("wall", faces, BLOCKS), mesh("wall", walk, WALK)] + teeth


def ring(city, x, y):
    """One of the city wall's own towers: its middle, by the stones of its crown, and how high it stands."""
    at = [v.co for o in city if re.match(r"dwarf|warrior|canals", o.name.lower()) for v in o.data.vertices if math.hypot(v.co.x - x, v.co.y - y) < RING_WIDE and v.co.z > 18]
    top = max(p.z for p in at); c = np.array([(p.x, p.y) for p in at if p.z > top - 7])
    (a, b, _), *_ = np.linalg.lstsq(np.c_[2 * c, np.ones(len(c))], (c ** 2).sum(1), rcond=None)
    return float(a), float(b), top


def castle(city, kit):
    out, crowns = [], []
    for name, groups, planes, held, to, more in PIECES: out += piece(kit, name, groups, planes, held, to, **more)
    for x, y, up, size in RINGS:
        a, b, top = ring(city, x, y); crowns.append((a, b, top)); print("the wall's tower at", round(a), round(b), "stands", round(top), "high")
        out += piece(kit, "wall", ["castle"], TOWER, (-322, 486, 0), (a, b, 0), scale=size, but=["roof"], double=True, top=top + up)
    for r in BODIES: out += body(*r)
    for name, plan, low, high, mat in CORES: out += core(name, plan, low, high, mat, lid=name != "garden")
    out += core("garden", INNER, 29.6, 35.0, BLOCKS, inside=True)
    for line in RAMPART: out += rampart(line)
    return out, crowns


def write(obj, meshes, crowns, kit_path):
    """The city's OBJ from its own, the shell and the wall towers' broken crowns left out, and the castle's meshes put in."""
    own = obj[:-4] + ".own.obj"; mtl = obj[:-4] + ".mtl"
    seen = [0, 0, 0]; at = []; lines = []; skip = garden = wall = canal = False
    with open(own, encoding="utf-8") as f:
        for line in f:
            if line.startswith("v "): seen[0] += 1; x, y, z = line.split()[1:4]; at.append((float(x), -float(z), float(y)))
            elif line.startswith("vt "): seen[1] += 1
            elif line.startswith("vn "): seen[2] += 1
            elif line.startswith("g "): g = line.split()[1].lower(); skip, garden, wall = bool(re.match(SHELL, g)), bool(re.match(GARDEN, g)), bool(re.match("dwarf|warrior|canals", g)); canal = g.startswith("canals")
            elif skip and line[:2] in ("f ", "us", "s "): continue
            elif (garden or wall) and line.startswith("f "):
                p = [at[int(t.split("/")[0]) - 1] for t in line.split()[1:]]
                if garden and max(q[2] for q in p) > GARDEN_TOP: continue
                if wall and any(max(q[2] for q in p) > c[2] - 9 and all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE - 1.5 and q[2] > c[2] - 22 for q in p)
                                or all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE + 4 and q[1] > c[1] + 8 for q in p)
                                or canal and c[2] > 40 and all(math.hypot(q[0] - c[0], q[1] - c[1]) < RING_WIDE + 12 and abs(q[0] + 255.5) > abs(c[0] + 255.5) + 13 and q[1] > c[1] - 14 and q[2] > 0 for q in p) for c in crowns): continue      # (and its stubs behind and beside)
            lines.append(line)
    used = set()
    for i, me in enumerate(meshes):
        me.calc_loop_triangles(); mat = me.materials[0].name; used.add(mat); uv = me.uv_layers[0].data
        lines.append(f"g {me.name.split('.')[0]}_{i}\nusemtl castle_{mat}\ns 1\n")
        for v in me.vertices: lines.append(f"v {v.co.x:.5f} {v.co.z:.5f} {-v.co.y:.5f}\n")
        for l in uv: lines.append(f"vt {l.uv.x:.6f} {l.uv.y:.6f}\n")
        nn = me.corner_normals
        for n in nn: n = n.vector; lines.append(f"vn {n.x:.4f} {n.z:.4f} {-n.y:.4f}\n")
        for t in me.loop_triangles:              # (triangles, as wow.export writes: the scripts that read models count on it)
            lines.append("f " + " ".join(f"{seen[0] + me.loops[l].vertex_index + 1}/{seen[1] + l + 1}/{seen[2] + l + 1}" for l in t.loops) + "\n")
        seen[0] += len(me.vertices); seen[1] += len(uv); seen[2] += len(nn)
    # Mists' textures by their own names, from its own folder: where both games have a texture of one name, they needn't be the same
    here, there = os.path.dirname(obj), os.path.dirname(kit_path); add = []; keep = False
    for line in open(kit_path[:-4] + ".mtl", encoding="utf-8"):
        if line.startswith("newmtl "): keep = line.split()[1] in used; line = f"newmtl castle_{line.split()[1]}\n"
        elif line.startswith("map_Kd "): line = "map_Kd " + os.path.relpath(os.path.normpath(os.path.join(there, line[7:].strip())), here) + "\n"
        if keep: add.append(line if line.endswith("\n") else line + "\n")
    text = open(own[:-4] + ".mtl", encoding="utf-8").read().rstrip("\n") + "\n"
    with open(mtl, "w", encoding="utf-8", newline="\n") as f: f.write(text + "".join(add))
    with open(obj, "w", encoding="utf-8", newline="\n") as f: f.writelines(lines)


def main():
    obj, kit_path = (os.path.abspath(a) for a in sys.argv[sys.argv.index("--") + 1:][:2])
    own = obj[:-4] + ".own"
    if "\ng castle_" not in open(obj, encoding="utf-8").read():          # fresh from the export
        shutil.copy2(obj, own + ".obj"); shutil.copy2(obj[:-4] + ".mtl", own + ".mtl")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kit = load(kit_path); city = load(own + ".obj")          # (the kit first: a second material of one name is numbered)
    meshes, crowns = castle(city, kit)
    write(obj, meshes, crowns, kit_path)
    print("castle:", len(meshes), "pieces,", sum(len(m.polygons) for m in meshes), "faces, in", obj)


if __name__ == "__main__":
    main()
