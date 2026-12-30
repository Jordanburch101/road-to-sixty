"""The zones' shapes, for the glow over the one under the pointer: SmoothMap/Glow/<map>.blp, a mask of each as it lies on the
leaning picture, SmoothMap/GlowShapes.lua, its box, and the few soft pictures the light is drawn with.

  RELIEF_CACHE=<download cache> python scripts/glow.py <Smooth Map Assets' Data.lua> <folder with AreaTable.csv, UiMap.csv, UiMapAssignment.csv>     (a minute)

Which zone the ground belongs to is in the game's terrain files, for each 33 yards, but not as anyone looking at the map takes it:
the land's outer rims are "The Great Sea", of whichever zone (the snow west of Dun Morogh is the Wetlands' by that), others are
nobody's, and borders run straight through a hillside. So those rims are shared out anew, and each border may move by BAND yards:
they come to lie along ridges and where the land's colours change (`settled`). GlowShapes.lua has whose each spot is too, for what
the pointer is on. The tables are the client's, from
https://wago.tools/db2/<table>/csv?build=<build>. Again when the game's land or the assets' heights change (as decks.py)."""
import csv
import heapq
import math
import os
import re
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
GRID = 2048                                     # the whole of a continent, for whose each spot is: 17 yards
BAND, STRIP = 100, 260                          # yards
FAR = 0.02                                      # a spot further counts as so much of a ridge
SEA = re.compile(r"\b(Great|Veiled|Forbidding) Sea\b")
NOBODYS = {17065, 16757, 16756, 17066, 408}     # Gilneas and Gillijim's Isle: land, but in none of the zones
# What still looked wrong when every zone was looked at: of a zone's land, what lies in a box of the picture (left, top, right, bottom,
# None: no end; and how bright it is at least) is another's.
GIVEN = [
    (0, 1427, (None, None, 40000, None, 0), 1426),          # the forest under Dun Morogh's snow, not the Searing Gorge's
    (0, 1427, (None, None, 41120, 14790, 0), 1426),        # and the snow over the gorge
    (0, 1416, (40600, None, 41000, 9400, 0), 1422),         # Chillwind Camp is the Plaguelands'
    (0, 1428, (None, None, 39520, None, 0), 1429),          # the hills north of Stormwind, not the Burning Steppes'
    (0, 1436, (None, None, None, 17320, 0), 1429),          # the cliffs from Westfall up to it
    (0, 2548, (None, None, 44250, 15320, 0), 1418),         # the Badlands' east
    (1, 1450, (19650, None, None, None, 0), 1452),          # Winterspring's north coast, not Moonglade's
    (1, 1440, (None, 11140, 15250, None, 0), 1442),         # Stonetalon's west
]
FLAT = {1456}                                   # Thunder Bluff: its mesas are Mulgore's, seen from here
ISLE = (26900, 7000, 30600, 11200)              # the picture round Zephras Isle, and how warm its rock is at least (red less blue)
WARM = -14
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


def seen(m, up):
    """Where each spot of a continent lies on the picture."""
    n, (dx, dy) = up.shape[0] // GRID, OFF[m]
    r, c = np.mgrid[:GRID, :GRID]
    return ((c + .5) * 64 / GRID + dx + 17) * 512, ((r + .5) * 64 / GRID + dy + 6) * 512 * COS - up[n // 2::n, n // 2::n] * SIN * 512 / TILE


def painted(data, m, up):
    """The painted map's colours at each spot of a continent, from the assets' textures."""
    level, side = 5, 508
    k = 2.0 ** (level - 8)
    tiles = Path(data).parent / "Tiles" / str(level)
    x, y = seen(m, up)
    x, y = (x * k).astype(int), (y * k).astype(int)
    out = np.zeros((GRID, GRID, 3), np.float32)
    col, row = x // side, y // side
    for key in np.unique(col * 1000 + row)[:4000]:
        i, j = divmod(int(key), 1000)
        if (file := tiles / f"{i}_{j}.blp").exists():
            at = (col == i) & (row == j)
            out[at] = np.asarray(Image.open(file).convert("RGB"))[y[at] - j * side + 2, x[at] - i * side + 2]
    return out


def near(a, n, what):
    """The largest (or smallest) number within n spots."""
    return np.asarray(Image.fromarray(a).filter(what(2 * n + 1)))


def evened(a, n):
    """Heights evened over n spots each way."""
    for axis in (0, 1):
        for _ in range(2):
            t = np.cumsum(np.pad(a.astype(np.float64), [(n + 1, n) if i == axis else (0, 0) for i in range(2)], mode="edge"), axis)
            w = 2 * n + 1
            a = ((t[w:] - t[:-w]) if axis == 0 else (t[:, w:] - t[:, :-w])) / w
    return a


def settled(z, land, up, colours):
    """Whose each spot is, from whose it is to the game (z, 0: nobody's): what is nobody's goes to its neighbours, and their borders
    move, to where one flowing out from the middle of each would meet: over the ridges, and at a change of the land's colour."""
    n = up.shape[0] // GRID
    high = up[n // 2::n, n // 2::n]
    even = evened(high, 11)
    ridge = np.clip((high - even) / 45, 0, 1)
    c = np.stack([np.asarray(Image.fromarray(colours[..., i].astype(np.uint8)).filter(ImageFilter.GaussianBlur(3)), np.float32) for i in range(3)], -1)
    turn = np.zeros((GRID, GRID), np.float32)
    turn[3:-3, 3:-3] = np.sqrt(((c[6:, 3:-3] - c[:-6, 3:-3]) ** 2).sum(-1) + ((c[3:-3, 6:] - c[3:-3, :-6]) ** 2).sum(-1))
    wall = ridge + np.clip(turn / 70, 0, 1)
    band = round(BAND / (TILE * 64 / GRID))
    # (another zone's land within the band: only the middle of each is sure)
    most, least = near(z, band, ImageFilter.MaxFilter), near(np.where(z == 0, 255, z).astype(np.uint8), band, ImageFilter.MinFilter)
    sure = (z > 0) & (most == least)
    for k in np.unique(z[z > 0]):
        if not (sure & (z == k)).any(): sure |= z == k
    own = spread(np.where(sure, z, 0).astype(np.uint8), land, wall)
    # A second time without what is a zone's only by a strip along the shore or a neighbour's edge.
    return spread(np.where(tidy(own), own, 0).astype(np.uint8), land, wall)


def spread(own, land, wall):
    """Each zone's land grown over what is nobody's, by the lowest way first: walls are gone over last, and far is as good as high."""
    flat, high, free = own.ravel().copy(), wall.ravel(), (land & (own == 0)).ravel().copy()
    heap = []
    for d in (-1, 1, -GRID, GRID):
        at = np.flatnonzero(flat)
        at = at[np.roll(free, -d)[at]]
        heap += [(float(high[i + d]), int(i + d), int(flat[i])) for i in at.tolist()]
    heapq.heapify(heap)
    while heap:
        h, i, k = heapq.heappop(heap)
        if not free[i]: continue
        free[i], flat[i] = False, k
        for d in (-1, 1, -GRID, GRID):
            if free[i + d]: heapq.heappush(heap, (max(h, float(high[i + d])) + FAR, i + d, k))
    return flat.reshape(GRID, GRID)


def tidy(own):
    """Where a zone's land is truly its own: its main part, and islands; not strips under STRIP wide, nor what hangs on one."""
    k = 2
    a = own[::k, ::k]
    n = round(STRIP / 2 / (TILE * 64 / GRID * k))
    grown = lambda m, r: np.asarray(Image.fromarray(m.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(2 * r + 1))) > 0
    sure = np.zeros(a.shape, bool)
    for z in np.unique(a[a > 0]):
        m = a == z
        near_ = grown((a > 0) & ~m, 2 * n)
        wide = grown(~grown(~m, n), n) & m
        for i, p in enumerate(pieces(wide)):
            if i == 0 or not near_.flat[p].any(): sure.flat[p] = True
        near_ |= grown(wide, 2 * n)
        for p in pieces(m & ~grown(wide, 1)):                 # (an island too small to be wide)
            if not near_.flat[p].any(): sure.flat[p] = True
    return np.kron(sure, np.ones((k, k), bool))


def pieces(m):
    """The parts of a mask that hang together, the largest first: the numbers of their spots."""
    wide, f = m.shape[1], bytearray(m.astype(np.uint8).tobytes())
    out = []
    for s in np.flatnonzero(m).tolist():
        if not f[s]: continue
        f[s], todo, part = 0, [s], []
        while todo:
            p = todo.pop()
            part.append(p)
            for q in (p - wide - 1, p - wide, p - wide + 1, p - 1, p + 1, p + wide - 1, p + wide, p + wide + 1):
                if f[q]:
                    f[q] = 0
                    todo.append(q)
        out.append(part)
    return sorted(out, key=len, reverse=True)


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
    write(ui, blur(m, 2))
    return ui, (round(x1), round(y1), w * FINE, h * FINE)


def write(ui, soft):
    """A zone's mask, dark all along its rim."""
    soft[[0, -1]] = 0
    soft[:, [0, -1]] = 0
    mask = np.asarray(Image.fromarray((soft * 255).astype(np.uint8)).resize((SIDE, SIDE), Image.LANCZOS), np.float32) / 255
    mask[[0, -1]] = 0
    mask[:, [0, -1]] = 0
    rgba = np.dstack([np.full((SIDE, SIDE, 3), 255, np.float32), mask * 255])
    (GLOW / f"{ui}.blp").write_bytes(blp.encode_cover(rgba))


def isle(data):
    """Zephras Isle, from the picture itself: it hangs in the sky there, over mist, so what of its terrain is land says little (its
    light ran out over the mist and lay in patches on the sea). Its rock and grass are warm, the mist and the sea are blue. Gives how
    much of it is at each FINE of a box of the picture, and that box's corner."""
    (left, top, right, bottom), level, side = ISLE, 7, 508
    k = 2.0 ** (level - 8)
    y, x = np.mgrid[int(top * k):int(bottom * k), int(left * k):int(right * k)]
    im = np.zeros((*y.shape, 3), np.float32)
    for i in range(x.min() // side, x.max() // side + 1):
        for j in range(y.min() // side, y.max() // side + 1):
            at = (x // side == i) & (y // side == j)
            im[at] = np.asarray(Image.open(Path(data).parent / "Tiles" / str(level) / f"{i}_{j}.blp").convert("RGB"))[y[at] - j * side + 2, x[at] - i * side + 2]
    warm = evened(im[..., 0] - im[..., 2], 1)
    m = Image.fromarray((warm > WARM).astype(np.uint8) * 255)
    m = np.asarray(m.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MinFilter(11)).filter(ImageFilter.MaxFilter(11))) > 0    # (without the chains, which would hold sky between them)
    n = round(FINE * k)
    m = m[:m.shape[0] // n * n, :m.shape[1] // n * n].reshape(m.shape[0] // n, n, -1, n).mean((1, 3)) > 0.5
    out = np.zeros(m.shape, bool)
    for part in pieces(m):
        if len(part) > 60: out.flat[part] = True
    # (its lakes are blue as well: what the open sea doesn't reach is the isle's)
    sea = np.pad(~out, 1)
    land = np.ones(sea.shape, bool)
    land.flat[pieces(sea)[0]] = False
    return land[1:-1, 1:-1], (left, top)


def island(m, corner):
    """Its box and mask: with a soft edge, as its cliffs go down into the mist."""
    m, corner = np.pad(m, 8), (corner[0] - 8 * FINE, corner[1] - 8 * FINE)
    r, c = np.nonzero(m)
    r1, c1, h, w = int(r.min()) - 8, int(c.min()) - 8, int(np.ptp(r)) + 17, int(np.ptp(c)) + 17
    soft = blur(m[r1:r1 + h, c1:c1 + w].astype(np.float32), 1.6)
    write(2521, np.clip(soft * 1.9 - 0.9, 0, 1))
    return 2521, (corner[0] + c1 * FINE, corner[1] + r1 * FINE, w * FINE, h * FINE)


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
        if int(r["UiMapID"]) in zones - FLAT and int(r["AreaID"]) and int(r["MapID"]) in FOLDERS: own[int(r["MapID"]), int(r["AreaID"])] = int(r["UiMapID"])

    def zone(m, a):
        # (the nearest it lies in that has a map: a city is a zone of its own within none)
        while a:
            if (m, a) in own: return own[m, a]
            a = parents.get(a, 0)
        return 0
    up = lands(data)
    GLOW.mkdir(exist_ok=True)
    jobs, grids, done = [], {}, []
    names = {int(r["ID"]): r["AreaName_lang"] for r in rows("AreaTable")}
    for m in FOLDERS:
        t = areas(m)
        kinds, at = np.unique(t, return_inverse=True)
        dry = ashore(up[m], up[m][0, 0])
        own_ = np.array([0 if SEA.search(names.get(int(a), "")) else zone(m, int(a)) for a in kinds])[at].reshape(t.shape)
        ids = np.unique(own_[own_ > 0])
        few = np.searchsorted(ids, own_).astype(np.uint8) + 1
        few[own_ == 0] = 0
        k, n = GRID // 1024, up[m].shape[0] // GRID
        shore = dry.reshape(GRID, n, GRID, n).any((1, 3)) & ~np.kron(np.isin(t, list(NOBODYS)), np.ones((k, k), bool))
        few = np.kron(few, np.ones((k, k), np.uint8)) * shore
        nobody = np.kron(np.isin(t, list(NOBODYS)), np.ones((k, k), bool)) & dry.reshape(GRID, n, GRID, n).any((1, 3))
        if nobody.any():
            beside = np.asarray(Image.fromarray(nobody.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(9))) > 0
            for part in pieces(few[::2, ::2] > 0):
                if len(part) < 4000 and beside[::2, ::2].flat[part].any():
                    own_ = np.zeros((GRID // 2, GRID // 2), bool)
                    own_.flat[part] = True
                    part = np.kron(own_, np.ones((2, 2), bool))
                    few[part], shore = 0, shore & ~part
        colours = painted(data, m, up[m])
        first, few = few, settled(few, shore, up[m], colours)
        few = np.where((few == 0) & shore, first, few)          # (islets that touched nothing)
        x, y = seen(m, up[m])
        light = colours.mean(-1)
        for on, whose, (left, top, right, bottom, bright), to in GIVEN:
            if on != m: continue
            at_ = few == np.searchsorted(ids, whose) + 1
            for edge, way in ((left, x), (top, y)): at_ &= edge is None or way >= edge
            for edge, way in ((right, x), (bottom, y)): at_ &= edge is None or way < edge
            few[at_ & (light >= bright)] = np.searchsorted(ids, to) + 1
        few = np.asarray(Image.fromarray(few.astype(np.uint8)).filter(ImageFilter.ModeFilter(9))) * shore
        if m == 2991:
            # (a spot is the isle's where that is seen: its box and mask are the picture's)
            whole, corner = isle(data)
            r, c = np.clip(((y - corner[1]) / FINE).astype(int), 0, whole.shape[0] - 1), np.clip(((x - corner[0]) / FINE).astype(int), 0, whole.shape[1] - 1)
            grids[m] = (ids, whole[r, c].astype(np.uint8))
            done.append(island(whole, corner))
            continue
        grids[m] = (ids, few)
        for i, ui in enumerate(ids, 1):
            r, c = np.nonzero(np.kron(few == i, np.ones((n, n), bool)) & dry)
            z, (dx, dy) = up[m][r, c], OFF[m]
            x, y = ((c + .5) / CELLS + dx + 17) * 512, ((r + .5) / CELLS + dy + 6) * 512 * COS - z * SIN * 512 / TILE
            # (a cliff's cells lie far apart on the picture, as Un'Goro's walls do: filled in from each to the next south of it)
            low = np.full(up[m].shape, np.nan, np.float32)
            low[r, c] = y
            below = low[np.minimum(r + 1, low.shape[0] - 1), c]
            far = np.nan_to_num(np.abs(below - y))
            xs, ys = [x], [y]
            for far_ in range(1, int(far.max() / FINE) + 1):
                at = far > far_ * FINE
                xs.append(x[at])
                ys.append(y[at] + np.sign(below[at] - y[at]) * far_ * FINE)
            jobs.append((int(ui), np.concatenate(xs), np.concatenate(ys)))
    with ProcessPoolExecutor(5) as pool: done = sorted(done + list(pool.map(shape, jobs)))
    pictures()
    out = ["-- Generated by scripts/glow.py: do not edit. Each zone's box on the picture, by its map: { left, top, width, height },", "-- in picture units.", "local _, ns = ...", "ns.GlowShapes = {"]
    for ui, box in done: out.append(f"    [{ui}] = {{ {', '.join(map(str, box))} }},")
    # (whose each spot is, by 33 yards: a row's runs, each a zone's number and how far it goes; rows alike are one)
    out += ["}", "ns.GlowLand = {"]
    for m, (ids, few) in grids.items():
        out.append(f"    [{m}] = {{ zones = {{ {', '.join(map(str, ids))} }}, rows = {{")
        for r, row in enumerate(few[::GRID // 1024, ::GRID // 1024]):
            if not row.any(): continue
            ends = np.flatnonzero(np.diff(row)) + 1
            runs = [f"{row[a]}:{b}" for a, b in zip(np.r_[0, ends], np.r_[ends, len(row)])]
            out.append(f'        [{r}] = "' + ";".join(runs) + '",')
        out.append("    } },")
    np.savez(os.environ.get("GLOW_GRIDS", os.devnull), **{str(m): ids[np.maximum(few, 1) - 1] * (few > 0) for m, (ids, few) in grids.items()}) if "GLOW_GRIDS" in os.environ else None
    OUT.write_text("\n".join(out + ["}"]) + "\n", encoding="utf-8", newline="\n")
    print(len(done), "zones,", round(sum(f.stat().st_size for f in GLOW.iterdir()) / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
