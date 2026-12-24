"""Where mist lies over the world, for the map's own (packages/map/src/mists.ts), and what it is made of.

    python mists.py HEIGHTS_PNG RELIEF_JSON FOLDER        (RELIEF_CACHE as for the renders; run by webworld.py)

mists.webp, on the leaning page: mist (red), ash (green), the plague's haze (blue), and by how much the land lies white
(alpha, 255 for not at all). How much a zone has is set by hand from what it is like in the game; within it the mist
lies in the low ground, by the land's own heights, and the ridges stand out of it.
drift.webp: the soft unevenness mist and clouds are made of, one picture that repeats."""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
from lights import heights

STEPS = 16                     # samples a game tile
#        mist  ash  plague
ZONES = {
    1411: (0, 0, 0), 1412: (.1, 0, 0), 1413: (0, 0, 0), 1416: (.15, 0, 0), 1417: (.15, 0, 0),
    1418: (0, 0, 0), 1419: (0, .4, 0), 1420: (.5, 0, 0), 1421: (.65, 0, 0), 1422: (.3, 0, .7),
    1423: (.25, 0, 1), 1424: (.1, 0, 0), 1425: (.2, 0, 0), 1426: (0, 0, 0), 1427: (0, .9, 0),
    1428: (0, 1, 0), 1429: (.1, 0, 0), 1430: (.55, 0, 0), 1431: (.9, 0, 0), 1432: (.1, 0, 0),
    1433: (.05, 0, 0), 1434: (.35, 0, 0), 1435: (.8, 0, 0), 1436: (0, 0, 0), 1437: (.7, 0, 0),
    1438: (.35, 0, 0), 1439: (.5, 0, 0), 1440: (.4, 0, 0), 1441: (0, 0, 0), 1442: (.05, 0, 0),
    1443: (0, 0, 0), 1444: (.3, 0, 0), 1445: (.62, 0, 0), 1446: (0, 0, 0), 1447: (.1, 0, 0),
    1448: (.5, 0, 0), 1449: (.5, 0, 0), 1450: (.4, 0, 0), 1451: (0, 0, 0), 1452: (.1, 0, 0),
    2482: (.3, 0, 0), 2548: (.25, 0, 0), 2652: (.2, 0, 0),
}
ELSE = (.12, 0, 0)                               # the sea, and land no zone has
WHITE = (1416, 1426, 1452)                               # under snow the whole year


OPEN = {1445: .4}                                # how much of its mist a zone keeps over its sea: round Theramore it hid the harbour


def soft(a, r):
    import look
    return look.blur(a.astype(np.float32), r)


def drift(size=256):
    """Broad soft shapes with finer ones on them, the isle's mist's own kind (islefog.js), worked out once."""
    rng = np.random.RandomState(7); y, x = np.mgrid[0:size, 0:size] / size; out = 0; n = 5
    for k in range(6):
        v = rng.rand(n, n); fx, fy = x * n, y * n; i, j = fx.astype(int), fy.astype(int); u, w = fx - i, fy - j; ease = lambda f: f ** 3 * (f * (f * 6 - 15) + 10); u, w = ease(u), ease(w); at = lambda a, c: v[(j + c) % n, (i + a) % n]
        out = out + ((at(0, 0) * (1 - u) + at(1, 0) * u) * (1 - w) + (at(0, 1) * (1 - u) + at(1, 1) * u) * w) * .5 ** k; n *= 2
    return np.clip((out - out.mean()) / out.std() * .17 + .5, 0, 1)


if __name__ == "__main__":
    import playable
    w = json.loads(Path(sys.argv[2]).read_text()); lean = w["lean"]; up = heights(sys.argv[1], lean); k = lean["steps"] // STEPS
    up = up[:up.shape[0] // k * k, :up.shape[1] // k * k].reshape(up.shape[0] // k, k, -1, k).mean((1, 3)); h, wide = up.shape
    total, sums = np.full((h, wide), .03, np.float32), np.stack([np.full((h, wide), .03 * v, np.float32) for v in (*ELSE, 0)])
    of = {z["id"]: z["c"] for z in w["zones"]}
    for zone, what in ZONES.items():
        f = soft(playable.field(of[zone], -17, -6, -17 + wide // STEPS, -6 + h // STEPS, STEPS, only=zone), .3 * STEPS); total += f; own = soft(np.where(up == 0, OPEN[zone], 1), .15 * STEPS) if zone in OPEN else 1        # (in the maps' own grid, whose corner the picture's is)
        for n, v in enumerate((*what, zone in WHITE)):
            sums[n] += f * v * (own if n == 0 else 1)
    c = sums / total
    # mist fills the low ground, to the ridges round it: by how far a spot lies under the land about it, near and wide
    under = np.maximum(soft(up, .5 * STEPS) - up, (soft(up, 1.5 * STEPS) - up) * .7); fill = np.clip(under / 60 + .42, 0, .86); c[0] = np.clip(c[0] * (.12 + 1.1 * fill * fill * (3 - 2 * fill)), 0, 1)
    tall = int(h * lean["cos"]) + 1; out = np.zeros((4, tall, wide), np.float32); cols = np.arange(wide); there = np.zeros((tall, wide), bool)
    for row in range((h - 1) * 6):                        # laid onto the leaning page from the north, as lights.py does the slopes
        j, f = divmod(row, 6); f /= 6; z = up[j] * (1 - f) + up[j + 1] * f
        v = np.clip((j + f - z * lean["rise"] * STEPS) * lean["cos"], 0, tall - 1.001).astype(int); q = c[:, j] * (1 - f) + c[:, j + 1] * f
        out[:, v, cols] = q; out[:, np.minimum(v + 1, tall - 1), cols] = q; there[v, cols] = there[np.minimum(v + 1, tall - 1), cols] = True
    for row in range(1, tall):                            # a cliff's face is of what stands on top of it
        out[:, row] = np.where(there[row], out[:, row], out[:, row - 1])
    out = np.clip(np.stack([soft(a, r) for a, r in zip(out, (3.2, 3, 3, 1.2))]), 0, 1); out[3] = 1 - out[3] * .5; folder = Path(sys.argv[3]); grey = lambda a: (a * 255 + .5).astype(np.uint8)
    Image.fromarray(grey(out.transpose(1, 2, 0))).save(folder / "mists.webp", quality=86, alpha_quality=80, exact=True, method=6)
    Image.fromarray(grey(drift())).save(folder / "drift.webp", quality=92, method=6)
    print("mists:", (wide, tall), "px,", round(sum((folder / f).stat().st_size for f in ("mists.webp", "drift.webp")) / 1e3), "kB")
