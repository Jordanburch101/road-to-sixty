"""Buildings sliced for a city's opened picture: cut level over a room and solid where they are cut, so that the room lies in its house
and not in a gap where the house was. The model gets three kinds of pieces (stormwind.py writes them into the city's OBJ):
  over_<room>     what stands over a room's cut, in its house and its neighbours': gone when the city is opened
  section_<room>  the cut itself: a level face from the room's walls to the house's, and an upright one where the rest of the house, or the
                  house next door, stands on. In a file of their own, <model>.sections.obj, only drawn when the city is opened
and <model>.cuts.json says which rooms, and how high each is cut. blend_render.py's zone key "sections" reads it.
Everything in the model's own yards. Needs Blender's Python."""
import math, re
import bmesh, bpy
import numpy as np

CELL = .25
UP = 5.0                    # a room is cut this far over its floor
EASE = .4                   # the shaft before a room is this much wider than it
ROUND = 2.6                 # and this far out from its walls
OUT = 14                    # how far past that a roof may reach that goes whole with its house
WHOLE, WIDE = .4, 45.0      # it goes whole if this much of what is over the cut lies within, and it is no wider than a house
LEVEL = {"pvp": (-43, 175.25, 28, 38.75, 0), "bigjailroom01": (-304, -136, 38.5, 38.5, 45), "cathnave": (-463.5, 8, 72.5, 43, 0), "cathporch": (-397, 8, 4, 28, 0), "cathwings": (-500, 8, 26, 65, 0), "mageinterior04": (-143, -308.5, 29, 26, 0)}          # a tower that stands before a room is cut level with it, whole: a box round both (its middle, half its sides, how it is turned). The fort over
                                                                       # the Stockade is all guard room
SMOOTH = 12                 # cells: gaps in a cut narrower than twice this are closed
PLANE = {"cathnave": 12.0, "cathporch": 12.0, "cathwings": 12.0, "mageinterior04": 52.0}          # cut at this height; and where two boxes of one building meet, no wall is drawn between them
SPARED = {"banklobby": (-43.5, -37.4, 24, 12)}         # a tower that reaches over a room's corner and is left standing: its middle, how wide, from how high
TOWER_OFF = {"commonroom06": (-294, 315.5, 31), "wineshop01": (-107.9, -86.9, 13), "shopb32": (-479, 334, 27)}         # a round tower before a room, cut level with it: its middle, how wide (with what of Mists' stands on it, over TOPS)
TOPS = 19.0
WHOLLY = {"cathnave": r"^roofs_cathedral(\.|$)"}          # an outside that goes whole over the cut, however far past the slice it reaches: the Cathedral's front and its spires
HUNG = r"^(roofs_cathedral(\.|$)|holy01)"
OVERHUNG = ("mageinterior04",)          # whose roof reaches far out over its walls: only what lies in the walls, where they are cut, is solid
CHAPELS = {"cathnave": [[(-448.5, 33), (-427, 33), (-427, 45), (-448.5, 45)], [(-448.5, -29), (-427, -29), (-427, -17), (-448.5, -17)], [(-463, 20), (-437, 20), (-437, 32), (-463, 32)], [(-463, -20), (-437, -20), (-437, -8), (-463, -8)]]}          # low roofs beside it that the cut would only just take the top off: under its stone too
FILLED = {"commonroom06": [(-335, 293), (-292, 293), (-292, 346), (-316, 346), (-316, 338), (-335, 338)]}          # a gap between a room's house and its neighbours, solid as they are
PACKED = ("netavern01", "shopd26", "shopd27", "shopc50", "shopb32")          # in a row under one long roof: that is cut at the slice, or the row had a gap
UNCUT = {}                  # rooms behind a city's wall, for which nothing wider than this is to be cut
STONE = "section_stone"
# from (0, 0) at a grid's corner; True: something there


def triangles(me):
    me.calc_loop_triangles(); co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co)
    vi = np.empty(len(me.loop_triangles) * 3, np.int64); me.loop_triangles.foreach_get("vertices", vi); return co.reshape(-1, 3)[vi.reshape(-1, 3)]


def spread(T, step=CELL * .7):
    """Points all over triangles, no further apart than step."""
    if not len(T): return np.zeros((0, 3))
    n = np.clip(np.ceil(np.linalg.norm(T - np.roll(T, 1, axis=1), axis=2).max(1) / step), 1, 400).astype(int); out = []
    for k in np.unique(n):
        ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], np.float32) / k
        for G in np.array_split(T[n == k], max(1, (n == k).sum() * len(ij) // 2000000)):
            out.append((G[:, None, 0] + ij[None, :, :1] * (G[:, None, 1] - G[:, None, 0]) + ij[None, :, 1:] * (G[:, None, 2] - G[:, None, 0])).reshape(-1, 3))
    return np.concatenate(out)


class Grid:
    """A plan laid along a direction: its corner, its two sides."""
    def __init__(s, corner, along, size):
        s.o, s.u = np.array(corner, float), np.array(along, float); s.v = np.array([-s.u[1], s.u[0]]); s.n = (int(math.ceil(size[1] / CELL)), int(math.ceil(size[0] / CELL)))
    def to(s, P): q = P[:, :2] - s.o; return np.stack([q @ s.u, q @ s.v], 1)
    def at(s, a, b): return s.o + s.u * a + s.v * b
    def top(s, T):
        """The highest thing in each cell."""
        P = spread(T); h = np.full(s.n, -1e3); q = np.floor(s.to(P) / CELL).astype(int); ok = (q >= 0).all(1) & (q[:, 0] < s.n[1]) & (q[:, 1] < s.n[0]); np.maximum.at(h, (q[ok, 1], q[ok, 0]), P[ok, 2]); return h


def crossed(grid, T, z):
    """Where a mesh's faces pass through a height."""
    M = np.zeros(grid.n, bool)
    for t in T[(T[:, :, 2].min(1) < z) & (T[:, :, 2].max(1) > z)]:
        p = [a + (b - a) * ((z - a[2]) / (b[2] - a[2])) for a, b in zip(t, np.roll(t, -1, 0)) if (a[2] < z) != (b[2] < z)]
        q = np.floor(grid.to(p[0] + (p[1] - p[0]) * np.linspace(0, 1, int(np.linalg.norm(p[1] - p[0]) / CELL * 2) + 2)[:, None]) / CELL).astype(int); q = q[(q >= 0).all(1) & (q[:, 0] < grid.n[1]) & (q[:, 1] < grid.n[0])]; M[q[:, 1], q[:, 0]] = True
    return M


def wider(a, k, edge=False):
    for _ in range(k): q = np.pad(a, 1, constant_values=edge); a = a | q[1:-1, :-2] | q[1:-1, 2:] | q[:-2, 1:-1] | q[2:, 1:-1]
    return a


def narrower(a, k): return ~wider(~a, k)


def enclosed(a):
    """What lies inside a drawn line, with the line."""
    q = np.pad(~a, 1, constant_values=True); seen = np.zeros_like(q); seen[0] = seen[-1] = True; seen[:, 0] = seen[:, -1] = True
    while True:                                          # (swept both ways along rows and columns: a few rounds do)
        before = seen.sum()
        for ax in (0, 1):
            for back in (False, True):
                s_, q_ = (np.flip(m, ax) if back else m for m in (seen, q)); s_, q_ = (m if ax == 0 else m.T for m in (s_, q_)); run = s_[0].copy()
                for i in range(1, len(s_)): run = (run | s_[i]) & q_[i]; s_[i] |= run
        if seen.sum() == before: return ~seen[1:-1, 1:-1]


def inside_of(P, outline):
    """Which points lie in an outline."""
    x, y = P[..., 0], P[..., 1]; In = np.zeros(x.shape, bool)
    for (ax, ay), (bx, by) in zip(outline, outline[1:] + outline[:1]):
        if ay != by: In ^= ((ay > y) != (by > y)) & (x < (bx - ax) * (y - ay) / (by - ay) + ax)
    return In


def level(grid, M, z, down, drop_sides=None, top=True):
    """A face over the cells of a plan, and its sides down; faces with their places in the picture."""
    faces = []; left = M.copy() if top else np.zeros_like(M); u = .055
    for j in range(M.shape[0]):
        i = 0
        while i < M.shape[1]:
            if not left[j, i]: i += 1; continue
            e = i
            while e < M.shape[1] and left[j, e]: e += 1
            k = j + 1
            while k < M.shape[0] and left[k, i:e].all(): k += 1
            left[j:k, i:e] = False; q = [grid.at(a * CELL, b * CELL) for a, b in ((i, j), (e, j), (e, k), (i, k))]
            faces.append(([(*p, z) for p in q], [(p[0] * u, p[1] * u) for p in q])); i = e
    if down:
        side = M if drop_sides is None else M & True; P = np.pad(side, 1)
        for dj, di, a, b in ((-1, 0, (0, 0), (1, 0)), (1, 0, (1, 1), (0, 1)), (0, -1, (0, 1), (0, 0)), (0, 1, (1, 0), (1, 1))):
            open_ = side & ~P[1 + dj:P.shape[0] - 1 + dj, 1 + di:P.shape[1] - 1 + di]
            if drop_sides is not None: Q = np.pad(drop_sides, 1); open_ &= ~Q[1 + dj:Q.shape[0] - 1 + dj, 1 + di:Q.shape[1] - 1 + di]
            for j, i in zip(*np.nonzero(open_)):
                p, q = grid.at((i + a[0]) * CELL, (j + a[1]) * CELL), grid.at((i + b[0]) * CELL, (j + b[1]) * CELL); s = (p[0] + p[1]) * u
                faces.append(([(*p, z - down), (*q, z - down), (*q, z), (*p, z)], [(s, (z - down) * u), (s + CELL * u, (z - down) * u), (s + CELL * u, z * u), (s, z * u)]))
    return faces


def made(name, faces):
    me = bpy.data.meshes.new(name); me.from_pydata([p for f, _ in faces for p in f], [], np.arange(len(faces) * 4).reshape(-1, 4).tolist())
    me.uv_layers.new().data.foreach_set("uv", np.array([t for _, uv in faces for t in uv], np.float32).reshape(-1)); me.materials.append(stone()); return me


def stone():
    return bpy.data.materials.get(STONE) or bpy.data.materials.new(STONE)


def picture(path, source, times=3, tone=.74):
    """The cut's stone: one of the game's own (Jordan's note), so many times over the eighteen yards a picture is laid across, and a little darker than
    a room's floor, so that the rooms stand out."""
    im = bpy.data.images.load(source); im.scale(512, 512); a = np.empty(512 * 512 * 4, np.float32); im.pixels.foreach_get(a); a = np.tile(a.reshape(512, 512, 4), (times, times, 1)); a[..., :3] *= tone; a[..., 3] = 1
    out = bpy.data.images.new("section", 512 * times, 512 * times); out.pixels.foreach_set(a.reshape(-1)); out.filepath_raw = path; out.file_format = "PNG"; out.save()


def pieces_of(me):
    """Which of a mesh's joined pieces each of its faces belongs to."""
    n = len(me.polygons); loops = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", loops); co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co)
    _, at = np.unique(np.round(co.reshape(-1, 3), 1), axis=0, return_inverse=True); at = at.reshape(-1)[loops]; tot = np.empty(n, np.int64); me.polygons.foreach_get("loop_total", tot); face = np.repeat(np.arange(n), tot); own = np.arange(at.max() + 1)
    while True:
        low = np.full(n, len(own)); np.minimum.at(low, face, own[at]); new = own.copy(); np.minimum.at(new, at, low[face])
        if (new == own).all(): return low
        own = new


def split(me, grid_faces, planes, z, whole=()):
    """A mesh cut along upright planes and a level one, near them only: (what stays, what is inside them and over the level). whole: faces that
    go wherever they are, if over the level."""
    bm = bmesh.new(); bm.from_mesh(me); mark = bm.faces.layers.int.new("near"); bm.faces.ensure_lookup_table()
    for i in grid_faces: bm.faces[i][mark] = 1
    for i in whole: bm.faces[i][mark] = 2
    for co, no in planes + [((0, 0, z), (0, 0, 1))]:
        fs = [f for f in bm.faces if f[mark] == 1 or f[mark] and no[2]]
        bmesh.ops.bisect_plane(bm, geom=fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts}), plane_co=co, plane_no=no)
    def within(f):
        c = f.calc_center_median(); return c.z > z and (f[mark] == 2 or all((c.x - co[0]) * no[0] + (c.y - co[1]) * no[1] + (c.z - co[2]) * no[2] < 0 for co, no in planes))
    bm.faces.index_update(); ids = {f.index for f in bm.faces if f[mark] and within(f)}; out = []
    if not ids: bm.free(); return me, None
    for keep in (True, False):
        b2 = bm.copy(); b2.faces.ensure_lookup_table(); gone = [f for i, f in enumerate(b2.faces) if (i in ids) == keep]; bmesh.ops.delete(b2, geom=gone, context="FACES"); b2.faces.layers.int.remove(b2.faces.layers.int["near"])
        m = bpy.data.meshes.new(me.name.split(".")[0]); b2.to_mesh(m); b2.free(); [m.materials.append(q) for q in me.materials]; out.append(m)
    bm.free(); return out[0], out[1] if len(out[1].polygons) else None


def hanging(me, z, box=None):
    """Pieces of a mesh that start only just under a cut, spires on a front: they go from their foot. (what stays, what goes)"""
    if not len(me.polygons): return me, None
    part = pieces_of(me); co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3); vi = np.empty(len(me.loops), np.int64); me.loops.foreach_get("vertex_index", vi); tot = np.empty(len(me.polygons), np.int64); me.polygons.foreach_get("loop_total", tot)
    own = np.repeat(part, tot); P = co[vi]; n = part.max() + 1; lo, hi = np.full((n, 3), 1e9), np.full((n, 3), -1e9); np.minimum.at(lo, own, P); np.maximum.at(hi, own, P)
    off = (lo[:, 2] > z - 5) & (hi[:, 2] > z)
    if box is not None: off &= (lo[:, 0] > box[0]) & (hi[:, 0] < box[1]) & (lo[:, 1] > box[2]) & (hi[:, 1] < box[3])
    gone = off[part]
    if not gone.any(): return me, None
    out = []
    for keep in (True, False):
        bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.flatnonzero(gone == keep)], context="FACES"); m = bpy.data.meshes.new(me.name.split(".")[0]); bm.to_mesh(m); bm.free(); [m.materials.append(q) for q in me.materials]; out.append(m)
    return out[0], out[1]


def standing(name, T):
    """Which of a mesh's triangles are of a tower left standing (SPARED) over this room."""
    if name not in SPARED: return np.zeros(len(T), bool)
    x, y, r, z = SPARED[name]; return (np.hypot(T[:, :, 0] - x, T[:, :, 1] - y).max(1) < r) & (T[:, :, 2].min(1) > z)


def clear(rooms, planes_of, meshes, eye):
    """What stands before a room, between it and the map's eye, goes when the city is opened: the slanting shaft from the room's walls at its cut
    up towards the eye. Its sides run along the look, so they are never seen. meshes: a list of [mesh, known by, changed]. Returns the new pieces."""
    new = []; ex, ey, ez = eye
    for name, z in planes_of.items():
        T = rooms[name]; low = T[T[:, :, 2].min(1) < z]; P = low.reshape(-1, 3); best = None
        for t in np.radians(np.arange(0, 90, 1.5)):
            u = np.array([math.cos(t), math.sin(t)]); v = np.array([-u[1], u[0]]); a, b = P[:, :2] @ u, P[:, :2] @ v; w = np.ptp(a) * np.ptp(b)
            if best is None or w < best[0]: best = (w, u, v, a.min() - EASE, a.max() + EASE, b.min() - EASE, b.max() + EASE)
        _, u, v, a0, a1, b0, b1 = best; C = [u * a + v * b for a, b in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))]; planes = []
        # (down at the floor it is as wide as the walls, so it starts there: what is under the cut and before the room stays)
        for p, q in zip(C, C[1:] + C[:1]):
            d = np.array([*(q - p), 0.0]); n = np.cross(d, eye); planes.append(((*p, z), tuple(n / np.linalg.norm(n))))
        for s in meshes:
            T_ = triangles(s[0])
            if not len(T_): continue
            # each corner back along the look to the cut's height: is it over the room there
            k = (T_[:, :, 2] - z) / ez; x, y = T_[:, :, 0] - ex * k, T_[:, :, 1] - ey * k; a, b = x * u[0] + y * u[1], x * v[0] + y * v[1]
            q = (a.max(1) > a0) & (a.min(1) < a1) & (b.max(1) > b0) & (b.min(1) < b1) & (T_[:, :, 2].max(1) > z) & ~standing(name, T_)
            if not q.any(): continue
            tri = np.empty(len(s[0].loop_triangles), np.int64); s[0].loop_triangles.foreach_get("polygon_index", tri); stay, over = split(s[0], np.unique(tri[q]).tolist(), planes, z)
            if over is None: continue
            s[0] = stay; s[2] = True
            if not stay.name.startswith("section_"): over.name = f"over_{name}"; new.append(over)
    return new


def floor_of(T):
    """A room's floor: the lowest level with a good part of its own, not its ceiling (as blend_render.py's by_rooms has it)."""
    n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); a = np.linalg.norm(n, axis=1); up = np.abs(n[:, 2]) > .9 * np.maximum(a, 1e-9); h = T[up][:, :, 2].mean(1)
    hist, ed = np.histogram(h, bins=np.arange(np.floor(h.min()) - 1, h.max() + 2, 1.0), weights=a[up]); return float(ed[np.flatnonzero(hist > .7 * hist.max())[0]] + .5)


def houses(rooms, shells, walls=(), inside={}, floors={}):
    """Every room's house cut open. rooms: name to its triangles; shells: a list of [mesh, whatever it is known by], whose meshes are
    changed for what stays. floors: where one walks (stormwind.py's ways), which a building cut at PLANE keeps clear of: its steps and its porch. Returns the new pieces, and how high each room is cut."""
    new, cuts = [], []
    boxes = lambda me: (lambda c: (c.min(0), c.max(0)))(triangles(me).reshape(-1, 3))
    for name, T in rooms.items():
        z = PLANE.get(name) or floor_of(T) + UP; low = T[T[:, :, 2].min(1) < z]; P = low.reshape(-1, 3)[:, :2]; best = None
        for t in np.radians(np.arange(0, 90, 1.5)):
            u = np.array([math.cos(t), math.sin(t)]); v = np.array([-u[1], u[0]]); a, b = P @ u, P @ v; w = np.ptp(a), np.ptp(b)
            if best is None or w[0] * w[1] < best[0]: best = (w[0] * w[1], u, v, a.min(), b.min(), w)
        _, u, v, a0, b0, w = best; pad = ROUND; corner = u * (a0 - pad) + v * (b0 - pad); size = (w[0] + 2 * pad, w[1] + 2 * pad); far = u * (a0 + w[0] + pad) + v * (b0 + w[1] + pad)
        if name in LEVEL:
            cx, cy, w0, w1, turn = LEVEL[name]; t = math.radians(turn); u = np.array([math.cos(t), math.sin(t)]); v = np.array([-u[1], u[0]]); corner, far = np.array([cx, cy]) - u * w0 - v * w1, np.array([cx, cy]) + u * w0 + v * w1; size = (2.0 * w0, 2.0 * w1)
        planes = [((*corner, 0), (*-u, 0)), ((*corner, 0), (*-v, 0)), ((*far, 0), (*u, 0)), ((*far, 0), (*v, 0))]; g = Grid(corner, u, size); wide = Grid(corner - (u + v) * .5, u, (size[0] + 1, size[1] + 1))
        big = Grid(corner - (u + v) * OUT, u, (size[0] + 2 * OUT, size[1] + 2 * OUT)); rest, whole_ = [], []; pad_ = int(OUT / CELL)
        C = np.array([g.at(a, b) for a, b in ((0, 0), (size[0], 0), size, (0, size[1]))]); lo, hi = C.min(0) - .5, C.max(0) + .5; roof = []; many = 0
        for s in [*shells, *(walls if name in LEVEL else ())]:
            if name in WHOLLY and re.match(HUNG, (s[1] or s[0].name).lower()):
                stay, off_ = hanging(s[0], z, None if re.match(WHOLLY[name], (s[1] or s[0].name).lower()) else (-540, -338, -36, 52))
                if off_ is not None: s[0] = stay; s[2] = True; roof.append(triangles(off_)); off_.name = f"over_{name}"; new.append(off_); many += 1
            T_ = triangles(s[0])
            if not len(T_): continue
            tower = standing(name, T_); q = ~tower & (T_[:, :, 0].max(1) > lo[0]) & (T_[:, :, 0].min(1) < hi[0]) & (T_[:, :, 1].max(1) > lo[1]) & (T_[:, :, 1].min(1) < hi[1]) & (T_[:, :, 2].max(1) > z)
            all_of = bool(re.match(WHOLLY.get(name, "$^"), (s[1] or s[0].name).lower()))
            if all_of: q = T_[:, :, 2].max(1) > z
            if not q.any(): continue
            tri = np.empty(len(s[0].loop_triangles), np.int64); s[0].loop_triangles.foreach_get("polygon_index", tri)
            # roofs, porches, chimneys that are mostly over the room go whole; the rest is cut
            part = pieces_of(s[0])[tri]; up = T_[:, :, 2].max(1) > z; area = np.linalg.norm(np.cross(T_[:, 1] - T_[:, 0], T_[:, 2] - T_[:, 0]), axis=1); mid = g.to(T_.mean(1)); in_ = (mid[:, 0] > 0) & (mid[:, 0] < size[0]) & (mid[:, 1] > 0) & (mid[:, 1] < size[1]); goes = np.zeros(len(T_), bool)
            for k in np.unique(part[q]):
                f = part == k; w_ = np.ptp(T_[f].reshape(-1, 3)[:, :2], axis=0).max()
                if w_ > UNCUT.get(name, 1e9): q &= ~f; continue
                if w_ < WIDE and area[f & up & in_].sum() > (.92 if name in PACKED else WHOLE) * area[f & up].sum(): goes |= f & ~tower
            if all_of: goes = up & q
            if not q.any(): continue
            roof.append(T_[q]); whole_.append(T_[goes & up]); rest.append(T_[q & ~goes])
            stay, over = split(s[0], np.unique(tri[q & ~goes]).tolist(), planes, z, np.unique(tri[goes & up]).tolist())
            if over is None: continue
            s[0] = stay; s[2] = True; over.name = f"over_{name}"; new.append(over); many += 1
        cuts.append(dict(room=name, plane=z, box=[*corner, *u, *size]))
        if name in inside: low = inside[name][inside[name][:, :, 2].min(1) < z]
        if not roof: print("no house over", name); continue
        # the house: all that had a roof over it within the slice, and past it what went whole; in from the eaves by a yard, but not along the slice
        within_ = np.zeros(big.n, bool); within_[pad_:pad_ + g.n[0], pad_:pad_ + g.n[1]] = True; H = big.top(np.concatenate(roof)); W_ = big.top(np.concatenate(whole_)) if whole_ else np.full(big.n, -1e3)
        house = (within_ & (H > z + .4)) | (W_ > z + .4); house = narrower(wider(house, 2), 2); other = within_ & (big.top(np.concatenate(rest)) > z + .4) if rest else within_ & False
        edge = wider(~within_, 1) & other; house = narrower(house | wider(edge, 8), 5) & (house | edge) | (house & wider(edge, 6)); In = enclosed(wider(big.top(low) > -500, 2))
        if name in PLANE:
            # the walls are the game's own up to the cut: only a lid on what is solid, right out to them, and none over a floor
            v_, u_ = np.nonzero(np.ones(big.n, bool)); P = big.o + (u_[:, None] + .5) * CELL * big.u + (v_[:, None] + .5) * CELL * big.v
            walk = np.array([any(z - 20 < h < z - .5 for h in floors.get((math.floor(x * 2), math.floor(y * 2)), ())) for x, y in P.tolist()]).reshape(big.n)
            house = narrower(wider(within_ & (H > z + .4), 6), 6) & within_ & ~wider(walk, 1)
            if name in OVERHUNG: house &= narrower(enclosed(wider(crossed(big, np.concatenate(roof), z - .3), 2)), 2)
        else: q = np.pad(house, SMOOTH); house = narrower(wider(q, SMOOTH), SMOOTH)[SMOOTH:-SMOOTH, SMOOTH:-SMOOTH]            # (its notches filled: where eaves and buttresses ran out and in)
        if name in FILLED: n_, m_ = np.mgrid[0:big.n[0], 0:big.n[1]]; more = inside_of(big.o + (m_[..., None] + .5) * CELL * big.u + (n_[..., None] + .5) * CELL * big.v, FILLED[name]) & ~house & ~In; house |= more
        faces = level(big, house & ~In, z - .12, 1.0 if name in PLANE else 7.0 if name not in FILLED else 16.0, In)
        for line in CHAPELS.get(name, []):
            n_, m_ = np.mgrid[0:big.n[0], 0:big.n[1]]; more = inside_of(big.o + (m_[..., None] + .5) * CELL * big.u + (n_[..., None] + .5) * CELL * big.v, line) & ~house & ~In; faces += level(big, more, z - .12, 6.0, house)
        # (a pier in the middle of a hall, and its pillars, hollow where they are cut: closed)
        if name in PLANE: faces += level(big, In & ~wider(big.top(low) > -500, 1) & within_, z - .14, 0)
        # the upright faces: along each side, from the cut up to the roof that goes on past it
        W = wide.top(np.concatenate(rest)) if rest else np.full(wide.n, -1e3); n, m = W.shape; k = int(.5 / CELL) - 1; u_ = .055
        for line, a, b in ((W[k, :], (0, 0), (size[0], 0)), (W[n - 1 - k, :], (0, size[1]), size), (W[:, k], (0, 0), (0, size[1])), (W[:, m - 1 - k], (size[0], 0), size)):
            p, q = g.at(*a), g.at(*b); long = math.dist(p, q); h = np.array([line[int(np.clip((s_ + .5) / CELL, 0, len(line) - 1))] for s_ in np.arange(0, long, CELL)])
            for i, t in enumerate(h):
                if t < z + .3 or name in PLANE and any(o != name and abs(m_[0] - LEVEL[o][0]) < LEVEL[o][2] + 1 and abs(m_[1] - LEVEL[o][1]) < LEVEL[o][3] + 1 for o in PLANE for m_ in [p + (q - p) * i * CELL / long]): continue
                a_, b_ = p + (q - p) * i * CELL / long, p + (q - p) * min(1, (i + 1) * CELL / long); s_ = i * CELL * u_
                faces.append(([(*a_, z - .12), (*b_, z - .12), (*b_, t - .1), (*a_, t - .1)], [(s_, z * u_), (s_ + CELL * u_, z * u_), (s_ + CELL * u_, t * u_), (s_, t * u_)]))
        if name in TOWER_OFF:
            x, y, r = TOWER_OFF[name]; planes = [((x + r * math.cos(t), y + r * math.sin(t), 0), (math.cos(t), math.sin(t), 0)) for t in np.arange(20) * math.pi / 10]; off = []
            for s in [*walls, *(q for q in shells if not q[1] or q[1].lower().startswith(("canals", "alwaysdrawcanal")))]:
                T_ = triangles(s[0])
                if not len(T_): continue
                q = (np.hypot(T_[:, :, 0] - x, T_[:, :, 1] - y).min(1) < r) & (T_[:, :, 2].max(1) > z)
                if not s[1] and s not in walls: q &= T_[:, :, 2].min(1) > TOPS
                if not q.any(): continue
                tri = np.empty(len(s[0].loop_triangles), np.int64); s[0].loop_triangles.foreach_get("polygon_index", tri); stay, over = split(s[0], np.unique(tri[q]).tolist(), planes, z)
                if over is None: continue
                s[0] = stay; s[2] = True; over.name = f"over_{name}"; new.append(over); off.append(T_[q])
            if off:
                g2 = Grid((x - r - 1, y - r - 1), (1, 0), (2 * r + 2, 2 * r + 2)); v_, u2 = np.mgrid[0:g2.n[0], 0:g2.n[1]]; disc = np.hypot((u2 + .5) * CELL - r - 1, (v_ + .5) * CELL - r - 1) < r
                body = enclosed(wider(g2.top(np.concatenate(off)) > z + .4, 3)) & disc; body = narrower(body, 2); in2 = enclosed(wider(g2.top(low) > -500, 2)); faces += level(g2, body & ~in2, z - .3, 7.0, in2)
        new.append(made(f"section_{name}", faces)); print(f"sliced: {name} at {z:.1f}, {many} pieces over it, {len(faces)} faces cut")
    return new, cuts


def keep(outside, rooms, high, low, front, name, holes=(), solid=()):
    """A great building stood over its rooms, cut level: what of it is under the cut, and the cut, solid from its walls to the rooms'. Its front
    (a box: x, y, x, y), whose rooms lie lower, is cut lower."""
    new = []; line = []; fx0, fy0, fx1, fy1 = front
    def cut_at(bm, z): bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, z), plane_no=(0, 0, 1), clear_outer=True)
    for me in outside:
        T = triangles(me)
        if not len(T) or T[:, :, 2].min() > high: continue
        for part in (0, 1):
            bm = bmesh.new(); bm.from_mesh(me)
            for co, no in (((fx0, 0, 0), (1, 0, 0)), ((fx1, 0, 0), (1, 0, 0)), ((0, fy0, 0), (0, 1, 0)), ((0, fy1, 0), (0, 1, 0))): bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=co, plane_no=no)
            c = [(f, f.calc_center_median()) for f in bm.faces]; bmesh.ops.delete(bm, geom=[f for f, p in c if (fx0 < p.x < fx1 and fy0 < p.y < fy1) != bool(part)], context="FACES"); z = low if part else high
            for t in ([v.co.copy() for v in f.verts] for f in bm.faces):           # (where its walls pass the cut)
                p = [a + (b - a) * ((z - .1 - a.z) / (b.z - a.z)) for a, b in zip(t, t[1:] + t[:1]) if (a.z < z - .1) != (b.z < z - .1)]
                if len(p) == 2: line.append([tuple(p[0]), tuple(p[1])])
            cut_at(bm, z); m = bpy.data.meshes.new(f"section_{name}"); bm.to_mesh(m); bm.free(); [m.materials.append(q) for q in me.materials]
            if len(m.polygons): new.append(m)
    L = np.array(line); lo, hi = L[:, :, :2].reshape(-1, 2).min(0) - 3, L[:, :, :2].reshape(-1, 2).max(0) + 3; g = Grid(lo, (1, 0), hi - lo); W = np.zeros(g.n, bool)
    n = np.ceil(np.linalg.norm(L[:, 1] - L[:, 0], axis=1) / (CELL * .5)).astype(int) + 1
    for (a, b), k in zip(L, n): q = np.floor(((a + (b - a) * np.linspace(0, 1, k)[:, None])[:, :2] - lo) / CELL).astype(int); W[q[:, 1], q[:, 0]] = True
    body = narrower(enclosed(wider(W, 3)), 3) | W; T = np.concatenate(list(rooms)); In = enclosed(wider(g.top(T[T[:, :, 2].min(1) < high]) > -500, 2))
    for x0, y0, x1, y1 in holes: In[int((y0 - lo[1]) / CELL):int((y1 - lo[1]) / CELL), int((x0 - lo[0]) / CELL):int((x1 - lo[0]) / CELL)] = True
    # what of the walls under the cut is not on its outside goes: some ran on across the rooms
    deep = narrower(body, int(1.6 / CELL)) | In
    for m in new:
        bm = bmesh.new(); bm.from_mesh(m); co = np.array([v.co for v in bm.verts]); a, b = co.min(0), co.max(0)
        for ax in (0, 1):
            for k in np.arange(math.floor(a[ax] / 3) * 3 + 3, b[ax], 3.0): bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(k, 0, 0) if ax == 0 else (0, k, 0), plane_no=(1, 0, 0) if ax == 0 else (0, 1, 0))
        c = np.array([f.calc_center_median() for f in bm.faces]); q = np.clip(np.floor((c[:, :2] - lo) / CELL).astype(int), 0, (deep.shape[1] - 1, deep.shape[0] - 1)); gone = deep[q[:, 1], q[:, 0]]; bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.flatnonzero(gone)], context="FACES"); bm.to_mesh(m); bm.free()
    new = [m for m in new if len(m.polygons)]
    # (gaps between its halls that are no court: solid too)
    more = np.zeros_like(body)
    for x0, y0, x1, y1 in solid: more[int((y0 - lo[1]) / CELL):int((y1 - lo[1]) / CELL), int((x0 - lo[0]) / CELL):int((x1 - lo[0]) / CELL)] = True
    more &= ~body & ~In; body |= more
    at_front = np.zeros_like(body); at_front[max(0, int((fy0 - lo[1]) / CELL)):max(0, int((fy1 - lo[1]) / CELL)), max(0, int((fx0 - lo[0]) / CELL)):max(0, int((fx1 - lo[0]) / CELL))] = True
    F, H = body & at_front, body & ~at_front
    faces = level(g, F & ~In, low + .04, 14.0, ~body) + level(g, H & ~In, high + .04, 14.0, ~body) + level(g, H & ~In, high + .04, high - low, ~F, False) + level(g, more, low + .04, 15.0, body, False)
    new.append(made(f"section_{name}", faces)); print(f"sliced: {name} at {high} and {low}, {len(new) - 1} pieces under the cut, {(body & ~In).sum() * CELL ** 2:.0f} square yards of cut in {len(faces)} faces"); return new
