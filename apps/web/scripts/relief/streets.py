"""The heights of the streets of cities that stand on floors of their own over the land (Stormwind, Orgrimmar): the land
under Stormwind lies some forty yards below its streets, and by it the map drew every road there twenty yards off.

    python streets.py RELIEF_JSON OUT/streets.json       (RELIEF_EXPORT as for the renders; run by webworld.py)

The file: for each city its corner in the heights' table (column, row), how many samples wide it is, and its samples row by
row in yards, null where the land's own height stays (packages/map/src/journey.ts lays them over the table). Cities the land
lies over are floors.py's, and not in here."""
import json, math, os, sys
from pathlib import Path
import numpy as np
from floors import placed, triangles
from lights import TILE

# a city's model; the height most of its streets lie at, and how far from that they go (yards): of several floors over one
# another the nearest to it is the street, not a roof or a cellar
CITIES = {"21138_set0.obj": ("Stormwind", 95, 40), "21142_set0.obj": ("Orgrimmar", 25, 60)}
FINE = 4                        # places looked at for each sample of the table, each way


def streets(T, place, lean, level, reach):
    M, at, dx, dy = place
    q, k = T @ M.T + at, lean["steps"] * FINE
    c, r, z = (q[..., 0] / TILE + dx) * k - .5, (-q[..., 1] / TILE + dy) * k - .5, q[..., 2]         # (a sample is the middle of its cell)
    keep = np.abs(z.mean(1) - level) < reach; c, r, z = c[keep], r[keep], z[keep]
    x0, y0 = (int(math.floor(v.min() / FINE)) * FINE for v in (c, r)); grid = np.full((int(r.max()) - y0 + 2, int(c.max()) - x0 + 2), np.nan)
    for (ax, bx, cx), (ay, by, cy), (az, bz, cz) in zip(c, r, z):
        d = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
        if abs(d) < 1e-9:
            continue
        x, y = np.meshgrid(np.arange(math.ceil(min(ax, bx, cx)), math.floor(max(ax, bx, cx)) + 1), np.arange(math.ceil(min(ay, by, cy)), math.floor(max(ay, by, cy)) + 1))
        if not x.size:
            continue
        s, t = ((x - ax) * (cy - ay) - (y - ay) * (cx - ax)) / d, ((y - ay) * (bx - ax) - (x - ax) * (by - ay)) / d
        h, old = az + s * (bz - az) + t * (cz - az), grid[y - y0, x - x0]
        better = (s >= -1e-6) & (t >= -1e-6) & (s + t <= 1 + 1e-6) & ~(np.abs(old - level) <= np.abs(h - level))
        grid[y - y0, x - x0] = np.where(better, h, old)
    # each sample the middle one of the places in its cell and just round it, then the walls between from those beside them
    high, wide = -(-grid.shape[0] // FINE) + 4, -(-grid.shape[1] // FINE) + 4; out = np.full((high, wide), np.nan)
    for j in range(high):
        for i in range(wide):
            near = grid[max((j - 2) * FINE - 1, 0):max((j - 1) * FINE + 1, 0), max((i - 2) * FINE - 1, 0):max((i - 1) * FINE + 1, 0)]
            near = near[np.isfinite(near)]
            if near.size > 2:
                out[j, i] = np.median(near)
    for _ in range(2):
        beside = np.stack([np.roll(out, by, (0, 1)) for by in ((1, 0), (-1, 0), (0, 1), (0, -1))]); some = np.isfinite(beside).sum(0)
        out = np.where(np.isnan(out) & (some > 0), np.nansum(beside, 0) / np.maximum(some, 1), out)
    return x0 // FINE - 2, y0 // FINE - 2, out


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[1]).read_text()); found = []
    for path, places in placed(Path(os.environ["RELIEF_EXPORT"]).as_posix(), w["continents"]).items():
        city = CITIES.get(os.path.basename(path))
        if city:
            name, level, reach = city; x, y, z = streets(triangles(path), places[0], w["lean"], level, reach)
            found.append(dict(name=name, x=x, y=y, width=z.shape[1], z=[None if math.isnan(v) else round(float(v), 1) for v in z.ravel()]))
            print("streets of", name, z.shape, round(float(np.nanmin(z))), "to", round(float(np.nanmax(z))), "yards")
    if len(found) != len(CITIES):
        raise ValueError("a city's model is missing from the export")
    Path(sys.argv[2]).write_text(json.dumps(found, separators=(",", ":")))
