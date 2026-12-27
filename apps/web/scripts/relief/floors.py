"""The floors under the ground: where the game's buildings and caves have somewhere to stand that the land lies over (Blackrock
Mountain's walkways, Ironforge, the Undercity, mines). A saved journey has no heights, so the map tells by these whether a
road went over a mountain or through it (packages/map/src/under.ts).

    python floors.py HEIGHTS_PNG RELIEF_JSON OUT/floors.bin       (RELIEF_EXPORT as for the renders; run by webworld.py)

The file: how many places (uint32), then for each its cell in the table (uint32: row * width + column, CELLS a game tile,
the grid seen from straight above) and its height (int16, half yards), by cell and then height; a cell has one for each
floor over another. Zipped. Beside it floors.json has the table's width and CELLS."""
import csv, glob, gzip, json, math, os, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
from lights import HALF, TILE, heights, rows, turned

HOMES = ("20736_set0.obj",)      # cities whose people live under ground that can be walked on: the Undercity
CELLS = 128                     # four yards
UNDER = 7.0                     # yards under the land from which a floor is inside


def triangles(path):
    """A model's triangles that can be stood on (yards, z up; not steeper than the game lets one walk, 50 degrees)."""
    own = path[:-4] + ".own.obj"             # (Stormwind as the game has it: nobody walks on the roofs stormwind.py gave its keep)
    lines = open(own if os.path.exists(own) else path).read().split("\n"); v = [l[2:] for l in lines if l[:2] == "v "]; f = [l for l in lines if l[:2] == "f "]
    if not f:
        return np.zeros((0, 3, 3), np.float32)
    v = np.array(" ".join(v).split(), np.float32).reshape(len(v), -1)[:, [0, 2, 1]] * (1, -1, 1)
    f = [[int(w.split("/")[0]) - 1 for w in l.split()[1:4]] for l in f]              # (wow.export writes triangles only)
    T = v[np.array(f)]; n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); long = np.linalg.norm(n, axis=1)
    return T[(long > 1e-6) & (n[:, 2] > .64 * long)]


def building(job):
    """The cells and heights of a model's floors that lie under the land, everywhere it stands."""
    path, places, table_path, lean = job
    global LAND
    LAND = LAND if LAND is not None else heights(table_path, lean); T = triangles(path)
    out = [floors_at(T, *p, LAND, lean) for p in places] if len(T) else []
    out = [o for o in out if len(o) > 60]                # (less is a cellar step, not somewhere to go)
    return path, np.concatenate(out) if out else np.zeros((0, 3))


LAND = None


def floors_at(T, M, at, dx, dy, up, lean):
    q = T @ M.T + at; y = TILE / CELLS
    c, r, z = (q[..., 0] / TILE + dx) * CELLS, (-q[..., 1] / TILE + dy) * CELLS, q[..., 2]
    land = lambda c_, r_: up[np.clip((r_ / CELLS * lean["steps"]).astype(int), 0, up.shape[0] - 1), np.clip((c_ / CELLS * lean["steps"]).astype(int), 0, up.shape[1] - 1)]
    low = z.min(1) < land(c.mean(1), r.mean(1)) + 30; c, r, z = c[low], r[low], z[low]; out = []
    if (z.min(1) > land(c.mean(1), r.mean(1)) - UNDER).all():
        return np.zeros((0, 3))
    # each triangle by points laid over it, as many as its size asks for
    side = np.maximum(np.ptp(c, 1), np.ptp(r, 1)); n = np.clip(np.ceil(side * 2.0).astype(int) + 1, 2, 400)
    for k in np.unique(n):
        m = n == k; a, b = np.meshgrid((np.arange(k) + .33) / k, (np.arange(k) + .33) / k); in_ = a + b < 1; a, b = a[in_][None], b[in_][None]
        for s in range(0, m.sum(), max(1, 4000000 // a.size)):
            i = np.flatnonzero(m)[s:s + max(1, 4000000 // a.size)]
            pc, pr, pz = (w[i, :1] * (1 - a - b) + w[i, 1:2] * a + w[i, 2:] * b for w in (c, r, z))
            q_ = np.stack([np.floor(pr).ravel(), np.floor(pc).ravel(), np.round(pz.ravel() * 2)], 1); keep = q_[:, 2] / 2 < land(pc, pr).ravel() - UNDER
            out.append(np.unique(q_[keep], axis=0))
    return np.unique(np.concatenate(out), axis=0) if out else np.zeros((0, 3))


def placed(export, continents):
    """Every building, by its model: {model: [(turn and size, place, continent's place on the grid), ...]}."""
    by, there = {}, {}
    for c, folder in {"0": "azeroth", "1": "kalimdor", "2991": "2991"}.items():
        seen = set()
        for path in glob.glob(f"{export}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
            for r in rows(path):
                if r["Type"] != "wmo" or r["ModelId"] in seen:
                    continue
                seen.add(r["ModelId"]); model = os.path.normpath(os.path.join(os.path.dirname(path), r["ModelFile"].replace("\\", "/")))
                if model not in there:
                    there[model] = os.path.exists(model)
                if there[model]:
                    M = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"]))) * float(r["ScaleFactor"] or 1)
                    by.setdefault(model, []).append((M, np.array([float(r["PositionX"]), -float(r["PositionZ"]), float(r["PositionY"])]), continents[c]["dx"], continents[c]["dy"]))
    return by


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); to = Path(sys.argv[3]); lean = w["lean"]; up = heights(sys.argv[1], lean); wide = up.shape[1] // lean["steps"] * CELLS
    jobs = sorted(((m, p, sys.argv[1], lean) for m, p in placed(Path(os.environ["RELIEF_EXPORT"]).as_posix(), w["continents"]).items()), key=lambda j: -os.path.getsize(j[0])); found, by, homes = [], {}, []
    with ProcessPoolExecutor(6) as pool:
        for path, q in pool.map(building, jobs, chunksize=1):
            if len(q):
                found.append(q); n = os.path.basename(path)
                if n in HOMES:                           # its place on the grid
                    homes.append([round(float(v), 3) for v in (q[:, 1].min() / CELLS, q[:, 0].min() / CELLS, q[:, 1].max() / CELLS, q[:, 0].max() / CELLS)])
                by[n] = by.get(n, 0) + len(q)
    q = np.unique(np.concatenate(found), axis=0); q = q[(q[:, 1] >= 0) & (q[:, 1] < wide) & (q[:, 0] >= 0)]
    # floors within three yards in one cell are one: steps, a carpet, a slope
    cell = (q[:, 0] * wide + q[:, 1]).astype(np.int64); keep = np.ones(len(q), bool); last_c, last_z = -1, 0
    for i, (c, z) in enumerate(zip(cell.tolist(), q[:, 2].tolist())):
        if c == last_c and z - last_z < 6:
            keep[i] = False
        else:
            last_c, last_z = c, z
    cell, z = cell[keep].astype(np.uint32), q[keep][:, 2].astype(np.int16)
    to.write_bytes(gzip.compress(np.uint32(len(cell)).tobytes() + cell.tobytes() + z.tobytes(), 9, mtime=0)); to.with_suffix(".json").write_text(json.dumps(dict(width=wide, cells=CELLS, homes=homes)))
    print("floors under the ground:", len(cell), "places in", len(jobs), "models,", round(to.stat().st_size / 1e3), "kB;", sorted(by.items(), key=lambda b: -b[1])[:14])
