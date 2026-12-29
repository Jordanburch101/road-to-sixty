"""The zones' shapes, for the glow over the one under the pointer: SmoothMap/Glow/<map>.blp, a mask of each as it lies on the
leaning picture, SmoothMap/GlowShapes.lua, its box, and the few soft pictures the light is drawn with.

  RELIEF_CACHE=<download cache> python scripts/glow.py <Smooth Map Assets' Data.lua> <folder with AreaTable.csv, UiMap.csv, UiMapAssignment.csv>     (a minute)

Which zone the ground belongs to is in the game's terrain files, for each 33 yards. The tables are the client's, from
https://wago.tools/db2/<table>/csv?build=<build>. Again when the game's land or the assets' heights change (as decks.py)."""
import csv
import math
import os
import struct
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageFilter

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parents[1] / "smooth-map-assets" / "scripts"), str(HERE.parents[1] / "web" / "scripts" / "relief")]
import blp                                      # noqa: E402
from decks import CELLS, FOLDERS, TILE, lands   # noqa: E402

GLOW = HERE.parent / "SmoothMap" / "Glow"
OUT = HERE.parent / "SmoothMap" / "GlowShapes.lua"
COS, SIN = math.cos(math.radians(35)), math.sin(math.radians(35))
OFF = {0: (28, -14), 1: (-17, -5), 2991: (10, -10)}         # a continent's tiles to the picture's (Relief.lua's maps)
FINE = 8                                        # picture units a pixel the shapes are worked out at
EVEN = 5                                        # and how many of those their edges are evened over: they go by squares
SIDE = 256                                      # a mask's pixels
SHORE, DRY, INLET = 30, 1.5, 6                  # yards of water beside the land, how far from the sea's height land is, and how wide an inlet is filled (16 yards each)


def areas(m):
    """Each 33 yards' area on a map, 1024 x 1024, from its terrain files."""
    os.environ["RELIEF_CONTINENT"] = "0"
    import adt
    if m == 2991: adt.tiles.isle()
    ids = {k: v[0] for k, v in adt.wdt_ids(FOLDERS[m]).items()}
    out = np.zeros((1024, 1024), np.int32)

    def one(job):
        (c, r), file = job
        d = adt.tiles.casc(file)
        for tag, at, _ in adt.chunks(d):
            if tag == "MCNK":
                x, y = struct.unpack_from("<2I", d, at + 4)
                out[r * 16 + y, c * 16 + x] = struct.unpack_from("<I", d, at + 0x34)[0]
    with ThreadPoolExecutor(6) as pool: list(pool.map(one, ids.items()))
    return out


def ashore(up, sea):
    """Where there is land, and SHORE yards round it: the game counts squares of open sea to a zone too."""
    k = 4
    # (not "over the sea": Un'Goro's floor and the Shimmering Flats lie far under it)
    high = (np.abs(up - sea) > DRY).reshape(up.shape[0] // k, k, -1, k).any((1, 3))
    im = Image.fromarray(high.astype(np.uint8) * 255)
    n = round(SHORE / (TILE / CELLS * k))
    im = im.filter(ImageFilter.MaxFilter(2 * (n + INLET) + 1)).filter(ImageFilter.MinFilter(2 * INLET + 1))       # (harbours and rivers as low as the sea are the zone's)
    return np.kron(np.asarray(im) > 0, np.ones((k, k), bool))


def blur(a, r):
    return np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), np.float32) / 255


def shape(job):
    """One zone: its box on the picture, and its mask."""
    ui, x, y = job
    x1, y1 = x.min() - 24 * FINE, y.min() - 24 * FINE
    w, h = int((x.max() - x1) / FINE) + 25, int((y.max() - y1) / FINE) + 25
    m = np.zeros((h, w), np.uint8)
    m[((y - y1) / FINE).astype(int), ((x - x1) / FINE).astype(int)] = 255
    # (a steep slope's cells lie apart on the picture, and what a hill hides is still the zone's)
    m = np.asarray(Image.fromarray(m).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9)), np.float32) / 255
    m = np.clip((blur(m, EVEN) - 0.5) * 5 + 0.5, 0, 1)
    soft = blur(m, 2)
    soft[[0, -1]] = 0
    soft[:, [0, -1]] = 0
    mask = np.asarray(Image.fromarray((soft * 255).astype(np.uint8)).resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
    mask[[0, -1]] = 0
    mask[:, [0, -1]] = 0
    rgba = np.dstack([np.full((SIDE, SIDE, 3), 255, np.float32), mask * 255])
    (GLOW / f"{ui}.blp").write_bytes(blp.encode_cover(rgba))
    return ui, (round(x1), round(y1), w * FINE, h * FINE)


def pictures():
    """The light's own: the disc and the ring it spreads by, and two of where torches burn."""
    def save(name, rgb, a):
        im = np.dstack([np.broadcast_to(np.float32(rgb), (*a.shape, 3)) if np.ndim(rgb) == 1 else rgb, np.clip(a, 0, 1) * 255])
        Image.fromarray(im.round().astype(np.uint8)).save(GLOW / f"{name}.tga")
    y, x = np.mgrid[:256, :256] - 127.5
    r = np.hypot(x, y) / 127.5
    ease = lambda v: (lambda q: q * q * (3 - 2 * q))(np.clip(v, 0, 1))
    save("disc", [255, 255, 255], ease((0.98 - r) / 0.16))
    save("ring", [255, 158, 48], np.exp(-((r - 0.88) / 0.05) ** 2) * (r < 0.99))
    for n in (1, 2):
        rng = np.random.default_rng(6 + n)
        v, u = np.mgrid[:128, :128] / 127
        lit = sum(np.exp(-((u - a) ** 2 + ((v - b) / 0.9) ** 2) / (2 * s * s)) for a, b, s in zip(rng.random(9), rng.random(9), rng.uniform(0.07, 0.13, 9)))
        save(f"fires{n}", [255, 255, 255], 0.36 + 0.64 * np.clip(lit / 1.15, 0, 1))


def main():
    data, tables = sys.argv[1], Path(sys.argv[2])
    rows = lambda name: list(csv.DictReader(open(tables / f"{name}.csv", encoding="utf-8")))
    parents = {int(r["ID"]): int(r["ParentAreaID"]) for r in rows("AreaTable")}
    zones = {int(r["ID"]) for r in rows("UiMap") if r["Type"] == "3"}
    own = {}
    for r in rows("UiMapAssignment"):
        if int(r["UiMapID"]) in zones and int(r["AreaID"]) and int(r["MapID"]) in FOLDERS: own[int(r["MapID"]), int(r["AreaID"])] = int(r["UiMapID"])

    def zone(m, a):
        # (the nearest it lies in that has a map: a city is a zone of its own within none)
        while a:
            if (m, a) in own: return own[m, a]
            a = parents.get(a, 0)
        return 0
    up = lands(data)
    GLOW.mkdir(exist_ok=True)
    jobs = []
    for m in FOLDERS:
        t = areas(m)
        kinds, at = np.unique(t, return_inverse=True)
        dry = ashore(up[m], up[m][0, 0])
        t = np.array([zone(m, int(a)) for a in kinds])[at].reshape(t.shape)
        for ui in np.unique(t[t > 0]):
            r, c = np.nonzero(np.kron(t == ui, np.ones((CELLS // 16, CELLS // 16), bool)) & dry)
            z, (dx, dy) = up[m][r, c], OFF[m]
            x, y = ((c + .5) / CELLS + dx + 17) * 512, ((r + .5) / CELLS + dy + 6) * 512 * COS - z * SIN * 512 / TILE
            # (a cliff's cells lie far apart on the picture, as Un'Goro's walls do: filled in from each to the next south of it)
            low = np.full(up[m].shape, np.nan, np.float32)
            low[r, c] = y
            below = low[np.minimum(r + 1, low.shape[0] - 1), c]
            far = np.nan_to_num(np.abs(below - y))
            xs, ys = [x], [y]
            for n in range(1, int(far.max() / FINE) + 1):
                at = far > n * FINE
                xs.append(x[at])
                ys.append(y[at] + np.sign(below[at] - y[at]) * n * FINE)
            jobs.append((int(ui), np.concatenate(xs), np.concatenate(ys)))
    with ProcessPoolExecutor(5) as pool: done = sorted(pool.map(shape, jobs))
    pictures()
    out = ["-- Generated by scripts/glow.py: do not edit. Each zone's box on the picture, by its map: { left, top, width, height },", "-- in picture units.", "local _, ns = ...", "ns.GlowShapes = {"]
    for ui, box in done: out.append(f"    [{ui}] = {{ {', '.join(map(str, box))} }},")
    OUT.write_text("\n".join(out + ["}"]) + "\n", encoding="utf-8", newline="\n")
    print(len(done), "zones,", round(sum(f.stat().st_size for f in GLOW.iterdir()) / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
