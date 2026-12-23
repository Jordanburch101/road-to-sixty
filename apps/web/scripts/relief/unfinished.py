"""Places the game left unfinished inside a building's own model, given solid ground: the pieces listed in UNFINISHED
(by model and group name; the shell behind Stormwind Keep, placeholder since classic) float over low ground, with
dark gaps under and between them. Their gentle, upward faces below their high tops are traced at full detail, and the
ground is raised to just under them, with sloped skirts down to the land round, so the shell stands on solid rock;
that ground is paved (the block's colour_hi.png, with paving.png laid over the footprint). blend_render.py gives the
pieces themselves stone and paving ("restyle_groups"), and caps the open towers listed in TOWER_TOPS with a finished
tower's top (towers.json, its "tower_tops"). Run after hires.py.
Usage: python unfinished.py folder x y n export_folder paving.png   (the block blend_prep.py made for x y n)"""
import sys
ARGS = sys.argv[1:]
import csv, math, os
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

TILE = 533.33333
MAX = 51200 / 3
import cont
DX, DY = cont.DX, cont.DY
# model file name -> the start of its unfinished groups' names
UNFINISHED = {"21138_set0.obj": ("mountains",)}
# model file name -> the centres (model x, z) of its towers left open-topped: shafts with loose merlons round a dark
# well (found by eye on a plan of the keep's heights; their measures come from the model)
TOWER_TOPS = {"21138_set0.obj": ((-309.4, -522.6), (-316.0, -414.2), (-203.1, -414.2), (-152.6, -407.3), (-121.0, -474.2))}


def placements(export, x0, y0, tiles):
    """The listed models placed in the block (once each, by unique id): (obj path, position, rotation, scale)."""
    seen, out = set(), []
    c0, r0 = x0 - DX, y0 - DY
    for j in range(-1, tiles + 1):
        for i in range(-1, tiles + 1):
            f = Path(export) / "maps" / cont.MAP / f"adt_{c0 + i}_{r0 + j}_ModelPlacementInformation.csv"
            if not f.exists():
                continue
            for row in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
                name = os.path.basename(row["ModelFile"].replace("\\", "/"))
                if row["Type"] != "wmo" or name not in UNFINISHED or row["ModelId"] in seen:
                    continue
                seen.add(row["ModelId"])
                out.append((os.path.normpath(os.path.join(f.parent, row["ModelFile"])),
                            tuple(float(row[k]) for k in ("PositionX", "PositionY", "PositionZ")),
                            tuple(float(row[k]) for k in ("RotationX", "RotationY", "RotationZ")),
                            float(row["ScaleFactor"] or 1), UNFINISHED[name]))
    return out


TOP_DEPTH = 0.38         # a finished tower top's floor below its rim, for each yard of its radius (the guard tower's)
FILL_BELOW = 300.0       # yards: the ground rises to floors and tower rims below this, not to the tall tower's top


def triangles(obj, prefixes):
    """The triangles of an OBJ's groups whose names start with one of prefixes, as model-space corners."""
    v, tris, keep = [], [], False
    with open(obj) as f:
        for line in f:
            if line.startswith("v "):
                v.append(tuple(map(float, line.split()[1:4])))
            elif line.startswith("g "):
                keep = line.split()[1].lower().startswith(prefixes)
            elif keep and line.startswith("f "):
                idx = [int(t.split("/")[0]) - 1 for t in line.split()[1:]]
                for k in range(1, len(idx) - 1):
                    tris.append((idx[0], idx[k], idx[k + 1]))
    return np.array(v), np.array(tris, int)


def main():
    folder, x, y, n, export = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3]), ARGS[4]
    tiles = n + 2
    x0, y0 = x - 1, y - 1
    c0, r0 = x0 - DX, y0 - DY
    fine = np.load(folder / "heights_fine.npy").astype(np.float64)
    N = fine.shape[0]
    cell = TILE * tiles / (N - 1)
    traced = np.full(fine.shape, -np.inf)
    tops = []
    for obj, (px, py, pz), (rx, ry, rz), sc, prefixes in placements(export, x0, y0, tiles):
        v, tris = triangles(obj, prefixes)
        if not len(tris):
            continue
        # as blend_render places it (wow.export's add-on, in our frame): the model's y-up corners turned and moved
        b = np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1) * sc
        a = math.radians(90 + ry)
        R = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
        w = b @ R.T + np.array([MAX - px, -(MAX - pz), py])
        e = (MAX - w[:, 0]) - c0 * TILE
        nn = -((MAX + w[:, 1]) - r0 * TILE)
        gi, gj, z = e / cell, -nn / cell, w[:, 2]
        # its towers' open tops (TOWER_TOPS): the shaft's top and outer radius, measured from the pieces round each
        # centre, for blend_render.py's "tower_tops" to cap with a finished tower's top
        for mx, mz in TOWER_TOPS.get(os.path.basename(obj), ()):
            c = np.array([mx, -mz, 0.0]) * sc @ R.T + np.array([MAX - px, -(MAX - pz), py])
            ce, cn = (MAX - c[0]) - c0 * TILE, -((MAX + c[1]) - r0 * TILE)
            near = np.unique(tris[np.hypot(e[tris].mean(1) - ce, nn[tris].mean(1) - cn) < 26])
            if not len(near):
                continue
            top = z[near].max()
            rim = near[z[near] > top - 5]
            tops.append(dict(east=float(ce), north=float(cn), z=float(top),
                              radius=float(np.percentile(np.hypot(e[rim] - ce, nn[rim] - cn), 95))))
        for t in tris:
            xs, ys, zs = gi[t], gj[t], z[t]
            p0 = np.array([e[t[0]], nn[t[0]], z[t[0]]]); p1 = np.array([e[t[1]], nn[t[1]], z[t[1]]]); p2 = np.array([e[t[2]], nn[t[2]], z[t[2]]])
            nrm = np.cross(p1 - p0, p2 - p0); ln = np.linalg.norm(nrm)
            if ln < 1e-9 or abs(nrm[2]) / ln < 0.5 or zs.max() > FILL_BELOW:
                continue                                     # walls, and the tall tower's own top: no floor to rise to
            i0, i1 = max(0, int(np.floor(xs.min()))), min(N - 1, int(np.ceil(xs.max())))
            j0, j1 = max(0, int(np.floor(ys.min()))), min(N - 1, int(np.ceil(ys.max())))
            if i1 < i0 or j1 < j0:
                continue
            jj, ii = np.mgrid[j0:j1 + 1, i0:i1 + 1]
            d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
            if abs(d) < 1e-9:
                continue
            l0 = ((ys[1] - ys[2]) * (ii - xs[2]) + (xs[2] - xs[1]) * (jj - ys[2])) / d
            l1 = ((ys[2] - ys[0]) * (ii - xs[2]) + (xs[0] - xs[2]) * (jj - ys[2])) / d
            l2 = 1 - l0 - l1
            inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
            zz = l0 * zs[0] + l1 * zs[1] + l2 * zs[2]
            sub = traced[j0:j1 + 1, i0:i1 + 1]
            traced[j0:j1 + 1, i0:i1 + 1] = np.where(inside, np.maximum(sub, zz), sub)
    import json
    (folder / "towers.json").write_text(json.dumps(tops, indent=1))
    print("unfinished:", len(tops), "open tower tops")
    have = np.isfinite(traced)
    if not have.any():
        print("no unfinished pieces in this block")
        return
    from PIL import ImageFilter as F
    # the ground just under the floors, grown a little to close the gaps between pieces, then skirted down to the land
    # (a hollow tower's rim and battlements count as floor too: closing the gaps then fills the tower with a floor just
    # under its rim, as the city's own wall towers have, instead of a dark well down to the low ground)
    under = np.where(have, traced - 1.5, -1e9)
    for _ in range(6):                                   # close the gaps between pieces (about 12 yards)
        p = np.pad(under, 1, constant_values=-1e9)
        under = np.maximum(under, np.max(np.stack([p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]]), 0))
    # inside an open tower the ground stops just under the floor of the finished top that caps it (blend_render.py's
    # "tower_tops"), which lies TOP_DEPTH of the top's radius below its rim, not at the loose merlons' tops
    jj, ii = np.mgrid[0:N, 0:N]
    for t in tops:
        inside = np.hypot(ii * cell - t["east"], -jj * cell - t["north"]) < t["radius"] + 1
        under = np.where(inside & (under > -1e8), np.minimum(under, t["z"] - TOP_DEPTH * t["radius"] - 0.3), under)
    solid = under > -1e8
    # skirts: the raised ground falls away over about 16 yards to the land round
    dist = np.zeros(fine.shape); cur = solid.copy(); top = np.where(solid, under, 0.0)
    level = top.copy()
    for k in range(1, 9):
        p = np.pad(np.where(cur, level, -1e9), 1, constant_values=-1e9)
        nb = np.max(np.stack([p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]]), 0)
        grow = ~cur & (nb > -1e8)
        level = np.where(grow, nb - cell * 1.1, level)
        cur |= grow
    raised = np.where(cur, np.maximum(fine, level), fine)
    cur = cur & (raised - fine > 1.0)                    # only ground actually raised: the land round keeps its own look
    np.save(folder / "heights_fine.npy", raised.astype(np.float32))
    print("unfinished: ground raised under", int(solid.sum()), "cells, with skirts over", int((cur & ~solid).sum()))
    # pave that ground: paving.png laid over the footprint in colour_hi.png, its edge soft
    pav = Image.open(ARGS[5]).convert("RGB")
    col = Image.open(folder / "colour_hi.png").convert("RGB")
    px = col.size[0] // tiles
    ys, xs = np.nonzero(cur)
    k = px / 256 * (256 / ((N - 1) / tiles))             # colour pixels a fine cell
    y0p, y1p, x0p, x1p = int(ys.min() * k) - 8, int(ys.max() * k) + 8, int(xs.min() * k) - 8, int(xs.max() * k) + 8
    box = (max(0, x0p), max(0, y0p), min(col.size[0], x1p), min(col.size[1], y1p))
    region = col.crop(box)
    rep = max(8, int(px * 6 / TILE))                      # paving repeats every 6 yards
    tile_ = pav.resize((rep, rep), Image.LANCZOS)
    layer = Image.new("RGB", region.size)
    for yy in range(0, region.size[1], rep):
        for xx in range(0, region.size[0], rep):
            layer.paste(tile_, (xx, yy))
    m = Image.fromarray((cur * 255).astype(np.uint8)).resize((N, N)).crop((0, 0, N, N))
    m = m.resize((int(N * k), int(N * k)), Image.BILINEAR).crop(box).filter(F.GaussianBlur(3))
    col.paste(Image.composite(layer, region, m), box[:2])
    col.save(folder / "colour_hi.png")
    # where the raised ground is, for blend_render.py ("stone_mask"): its steep sides are stone walls, not paving
    Image.fromarray((cur * 255).astype(np.uint8)).resize((4096, 4096), Image.BILINEAR).save(folder / "stone_mask.png")
    print("paved", box)


if __name__ == "__main__":
    main()
