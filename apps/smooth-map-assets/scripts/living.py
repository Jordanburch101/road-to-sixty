"""What makes the map live, for Smooth Map: water, mist and the night's lights, as textures beside the map's own.

  python scripts/living.py <live folder> [waves] [water] [surf] [lava] [molten] [cells] [covers] [mist] [slopes] [fleet] [whirl] [night]

<live folder> is the website's (apps/web/public/map/relief-live), whose data this is made from. An addon can't have shaders,
so each part is baked and then moved, blended and masked by the game:
  waves  Living/waves/<n>.blp: a square of the site's sea that repeats without a seam, in FRAMES pictures that go round
         (sea.py): its light and dark sides, its sparkles and the crests that break
  water  Living/water/<level>/<col>_<row>.blp: where the water is, as cover, on the levels' own grids: none at the shore, all of
         it out at sea, less in the lee of the land and on lakes
  surf   Living/surf/<level>/<col>_<row>.blp: small squares of the sea's shore with the foam that runs in, to add; each has
         eight moments of it side by side
  lava   Living/<lava, fel>/6/<col>_<row>.blp: where those lie, on level 6's grid
  molten Living/molten/<lava, fel><1, 2>.blp: what lies there, the game's own, two sheets of each to lay on each other
  cells  no pictures: in which parts of each square of the water's and the lava's there is any, for the table
  covers Living/cover/<city>.blp: the shape of each open city, over its box, so the water round it goes on moving
  mist   Living/mist/<thick, thin, ash, haze>.blp: how thick each lies, over the whole picture; <thick, thin>_<fine, far>,
         low and clouds: what they are made of, which repeats; and puff, for chimney smoke
  slopes Living/slopes/<east, west, north, south, steep>.blp: how much the ground faces each way, over the whole picture
  fleet  Living/fleet/<ship, elf, zeppelin, skyblue, skywhite, wake1, wake2>_<pixels>.blp: each in 32 headings, in several
         sizes, and <kind>_lit_<pixels>.blp, their lamps and windows by night; and wisp_<n>.blp, the
         mist the skyships float on.
         fleet.py (their courses) and fleet_render.py (their pictures) come first
  whirl  Living/whirl/<near, far>/<n>.blp: the site's own Maelstrom, filmed (film.mjs, run first): its funnel from near and
         all of it with its storm, FRAMES pictures each that go round; round, their soft edge; and flash, for the lightning
  night  Living/night/<level>/<col>_<row>.blp, and Living/night/open/<city>/...: the land as its lamps, fires and lava light it,
         black where none does, to add to the darkened map. Made from the map's own textures, so build.py comes first.
and writes Living.lua, the table of what there is. Lights, mist and water are all on the picture's own grid already."""
import json
import math
import os
import shutil
import sys
import time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from functools import lru_cache
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blp
import sea
from build import ADDON, BUILD, GUTTER, HEIGHT, INNER, SIZE, WIDTH, WORKERS, replace, save, slow_down, write

LIVING = ADDON / "Living"
FRAMES = sea.FRAMES
WATER_LEVELS = (2, 4, 6)            # 6 is as fine as the water's own map (128 px a game tile)
NIGHT_LEVELS = (4, 5, 6, 7, 8)
HALO = 4.5                          # how many times as wide as a flame the air round it glows
YARD = 512 * 3 / 1600               # picture units
SKY = np.float32([0.34, 0.43, 0.68])            # the darkest the map gets (Sky.lua): lit ground is never brighter than by day
KINDS = {       # colour, the flame's size in yards (packages/map's night.ts). The game's own colour for a light wins, where it is known
    "fire": ((1, 0.56, 0.22), 4.5), "torch": ((1, 0.6, 0.27), 2.6), "lamp": ((1, 0.74, 0.42), 2.4), "moon": ((0.66, 0.8, 1), 2.6),
    "blue": ((0.36, 0.62, 1), 2.8), "green": ((0.5, 1, 0.32), 2.8), "purple": ((0.72, 0.4, 1), 3.2), "wisp": ((0.66, 0.92, 1), 1.6),
    "glow": ((1, 0.74, 0.42), 2.4), "ring": ((0.42, 0.2, 1), -6),         # what the game sets down by a thing whose name says nothing; and the magic in the
    # ground round Dalaran, which has no flame but makes the air glow (so its size is below 0)
}


def smooth(a, b, v):
    """0 at a to 1 at b, easing out of the one and into the other; b may be the lower."""
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cover(alpha, rgb=(255, 255, 255)):
    out = np.empty(alpha.shape + (4,), np.uint8)
    out[..., :3] = rgb
    out[..., 3] = np.clip(np.rint(alpha * 255), 0, 255)
    return out


# Waves ----------------------------------------------------------------------------------------------------------------

def wave_one(n):
    return write(LIVING / "waves" / f"{n}.blp", blp.encode_cover(sea.frame(n)))


def waves():
    shutil.rmtree(LIVING / "waves", ignore_errors=True)
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        size = sum(pool.map(wave_one, range(FRAMES)))
    print(f"waves: {FRAMES} frames, {size / 1e6:.1f} MB")


# Water ----------------------------------------------------------------------------------------------------------------

def water_piece(folder, level, x0, y0, n):
    """How much of the waves each pixel of a level has: none on land, in lava and slime, and at the very shore, all of them
    a few yards out to sea, and on lakes and rivers, which are calmer, some."""
    wide, high = int(WIDTH * 2 ** (level - 8)), int(HEIGHT * 2 ** (level - 8))
    out = np.ones((n, n), np.float32)                   # (past the picture's edge, open sea)
    out[max(-y0, 0):max(high - y0, 0), max(-x0, 0):max(wide - x0, 0)] = 0
    for ty in range(y0 // 256, (y0 + n - 1) // 256 + 1):
        for tx in range(x0 // 256, (x0 + n - 1) // 256 + 1):
            path = Path(folder) / "water" / str(level) / f"{tx}_{ty}.webp"
            if tx < 0 or ty < 0 or not path.exists():
                continue                                # (inside it, no file: no water)
            im = np.asarray(Image.open(path).convert("RGB")).astype(np.int16)
            kind = im[..., 2] // 32
            # (the site's: smaller waves in the lee of the shore, and on lakes)
            calm = (0.4 + 0.6 * smooth(2, 70, im[..., 1] / 2)) ** 1.15
            ypp = 1600 / 3 / 512 * 2 ** (8 - level)
            much = np.where(kind == 2, calm, np.where((kind == 1) | (kind == 6), 0.45, 0)) * smooth(-0.2 - ypp * 0.3, 2.2 + ypp * 0.8, (im[..., 0] - 128) / 8)
            ax, ay = tx * 256 - x0, ty * 256 - y0
            l, t = max(ax, 0), max(ay, 0)
            r = min(ax + im.shape[1], n, wide - x0)     # (its files are whole squares: black past the edge)
            b = min(ay + im.shape[0], n, high - y0)
            if l >= r or t >= b:
                continue
            out[t:b, l:r] = much[t - ay:b - ay, l - ax:r - ax]
    return out * (1 - fog_piece(folder, level, x0, y0, n))


@lru_cache(1)
def isle(folder):
    """The fog round Zephras Isle, which the picture has painted on its sea: how thick, and where it lies."""
    box = json.loads((Path(folder) / "fog" / "isle.js").read_text().split("=", 1)[1].strip().rstrip(";"))
    return Image.open(Path(folder) / box["file"]).convert("RGB").getchannel("R"), box


def fog_piece(folder, level, x0, y0, n):
    """How much of the waves that hides, as the site reckons it."""
    im, box = isle(folder)
    k = 2.0 ** (8 - level)
    if x0 * k > box["x"] + box["w"] or (x0 + n) * k < box["x"] or y0 * k > box["y"] + box["h"] or (y0 + n) * k < box["y"]:
        return 0
    sx, sy = im.width / box["w"], im.height / box["h"]
    part = im.transform((n, n), Image.AFFINE, (k * sx, 0, (x0 * k - box["x"]) * sx, 0, k * sy, (y0 * k - box["y"]) * sy), Image.BILINEAR)
    thick = (np.asarray(part).astype(np.float32) / 255) ** 2 * 1.75
    return smooth(0.02, 0.4, thick)


def water_one(job):
    folder, level, col, row = job
    a = water_piece(folder, level, col * INNER - GUTTER, row * INNER - GUTTER, SIZE)
    if a.min() > 0.99:
        return level, col, row, "~", 0
    if a.max() < 0.01:
        return level, col, row, ".", 0
    return level, col, row, "#", write(LIVING / "water" / str(level) / f"{col}_{row}.blp", blp.encode_cover(cover(a)))


def water(folder):
    shutil.rmtree(LIVING / "water", ignore_errors=True)
    jobs = [(folder, level, col, row) for level in WATER_LEVELS
            for row in range(math.ceil(HEIGHT / 2 ** (8 - level) / INNER)) for col in range(math.ceil(WIDTH / 2 ** (8 - level) / INNER))]
    rows, total = {}, 0
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for level, col, row, what, size in pool.map(water_one, jobs, chunksize=4):
            rows.setdefault(level, {}).setdefault(row, {})[col] = what
            total += size
    save("water", {level: {row: "".join(c[k] for k in sorted(c)) for row, c in r.items()} for level, r in rows.items()})
    print(f"water: {total / 1e6:.1f} MB")


# Where in each square of a mask there is something: CELLS of them each way. The addon draws its waves and lava only there.
CELLS = 8


def cells_one(job):
    folder, what, level, col, row = job
    a = water_piece(folder, level, col * INNER - GUTTER, row * INNER - GUTTER, SIZE) if what == "water" else lava_piece(folder, {"lava": [3], "fel": [4, 5]}[what], col, row)
    at = [round(GUTTER + INNER * k / CELLS) for k in range(CELLS + 1)]
    return what, level, col, row, "".join("#" if a[max(0, t - 2):b + 2, max(0, l - 2):r + 2].max() > 0.012 else "." for t, b in zip(at, at[1:]) for l, r in zip(at, at[1:]))


def cells(folder):
    read = lambda name: json.loads((BUILD / f"{name}.json").read_text())
    jobs = [(folder, "water", int(level), col, int(row)) for level, rows in read("water").items() for row, text in rows.items() for col, one in enumerate(text) if one == "#"]
    jobs += [(folder, name, 6, col, int(row)) for name, rows in read("lava").items() for row, cols in rows.items() for col in cols]
    out = {}
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for what, level, col, row, text in pool.map(cells_one, jobs, chunksize=4):
            out.setdefault(what, {})[f"{level}_{col}_{row}"] = text
    save("cells", out)
    print("cells:", {k: round(sum(t.count("#") for t in v.values()) / 64 / len(v), 2) for k, v in out.items()})


# The surf's levels, how far apart its fronts are there in yards, and picture units a screen pixel covers at most.
SURF = {6: (36, 1.8), 5: (72, 4), 4: (144, 11)}


def surf_one(job):
    folder, level, col, row = job
    n, inner, k = sea.CELL, sea.CELL - 2 * sea.RIM, 2 ** (8 - level)
    x0, y0 = col * inner - sea.RIM, row * inner - sea.RIM
    im = np.zeros((n, n, 3), np.float32)
    for ty in range(y0 // 256, (y0 + n - 1) // 256 + 1):
        for tx in range(x0 // 256, (x0 + n - 1) // 256 + 1):
            tile = water_tile(folder, level, tx, ty)
            if tile is None:
                continue
            ax, ay = tx * 256 - x0, ty * 256 - y0
            l, t, r, b = max(ax, 0), max(ay, 0), min(ax + tile.shape[1], n), min(ay + tile.shape[0], n)
            if l < r and t < b:
                im[t:b, l:r] = tile[t - ay:b - ay, l - ax:r - ax]
    kind = im[..., 2] // 32
    sea_ = kind == 2
    if not sea_.any() or (im[..., 1][sea_] / 2).min() > 110:
        return level, col, row, 0
    yard = 1600 / 3 / 512 * k
    x, y = (np.arange(n) + x0) * yard, ((np.arange(n) + y0) * yard / math.cos(math.radians(35)))[:, None]
    lit = sea.foam(np.broadcast_to(x, (n, n)), np.broadcast_to(y, (n, n)), im[..., 1] / 2, im[..., 2] % 32 / 31, 0, SURF[level][0])
    lit *= sea_ * smooth(-0.2 - yard * 0.3, 2.2 + yard * 0.8, (im[..., 0] - 128) / 8)
    if lit.max() < 0.12:
        return level, col, row, 0
    # what it adds to the sea's own colour, which it hides about half of
    rgb = np.clip(lit[..., None] * (np.float32([0.72, 0.76, 0.776]) - np.float32([18, 60, 78]) / 255 * 0.54), 0, 1) * 255
    sheet = np.vstack([np.hstack(list(rgb[:4])), np.hstack(list(rgb[4:]))])
    return level, col, row, write(LIVING / "surf" / str(level) / f"{col}_{row}.blp", blp.encode(np.rint(sheet).astype(np.uint8), False))


@lru_cache(64)
def water_tile(folder, level, x, y):
    path = Path(folder) / "water" / str(level) / f"{x}_{y}.webp"
    return np.asarray(Image.open(path).convert("RGB")).astype(np.float32) if x >= 0 and y >= 0 and path.exists() else None


def surf(folder):
    shutil.rmtree(LIVING / "surf", ignore_errors=True)
    inner = sea.CELL - 2 * sea.RIM
    jobs = [(folder, level, col, row) for level in SURF
            for row in range(math.ceil(HEIGHT / 2 ** (8 - level) / inner)) for col in range(math.ceil(WIDTH / 2 ** (8 - level) / inner))]
    out, total, files = {}, 0, 0
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for level, col, row, size in pool.map(surf_one, jobs, chunksize=32):
            total += size
            if size:
                files += 1
                out.setdefault(level, {}).setdefault(row, []).append(col)
    save("surf", out)
    print(f"surf: {files} files, {total / 1e6:.1f} MB")


def lava_piece(folder, kinds, col, row):
    x0, y0, a = col * INNER - GUTTER, row * INNER - GUTTER, np.zeros((SIZE, SIZE), np.float32)
    for ty in range(y0 // 256, (y0 + SIZE - 1) // 256 + 1):
        for tx in range(x0 // 256, (x0 + SIZE - 1) // 256 + 1):
            path = Path(folder) / "water" / "6" / f"{tx}_{ty}.webp"
            if tx < 0 or ty < 0 or not path.exists():
                continue
            im = np.asarray(Image.open(path).convert("RGB")).astype(np.int16)
            much = np.isin(im[..., 2] // 32, kinds) * smooth(-1.5, 2.5, (im[..., 0] - 128) / 8)
            ax, ay = tx * 256 - x0, ty * 256 - y0
            l, t, r, b = max(ax, 0), max(ay, 0), min(ax + 256, SIZE), min(ay + 256, SIZE)
            a[t:b, l:r] = much[t - ay:b - ay, l - ax:r - ax]
    return a


def lava_one(job):
    folder, name, kinds, col, row = job
    a = lava_piece(folder, kinds, col, row)
    if a.max() < 0.2:
        return name, col, row, 0
    a = np.asarray(Image.fromarray((a * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1))).astype(np.float32) / 255
    return name, col, row, write(LIVING / name / "6" / f"{col}_{row}.blp", blp.encode_cover(cover(a)))


def lava(folder):
    jobs = [(folder, name, kinds, col, row) for name, kinds in (("lava", [3]), ("fel", [4, 5]))
            for row in range(math.ceil(HEIGHT / 4 / INNER)) for col in range(math.ceil(WIDTH / 4 / INNER))]
    out, total = {"lava": {}, "fel": {}}, 0
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for name, col, row, size in pool.map(lava_one, jobs, chunksize=4):
            total += size
            if size:
                out[name].setdefault(row, []).append(col)
    save("lava", out)
    print(f"lava: {total / 1e6:.1f} MB")


def molten(folder):
    """What lies in those: the game's own lava and fel as the site has them, four squares of it across so that the eye doesn't
    find one, here as it is and there turned, with the one passing into the other in patches."""
    art = [np.asarray(Image.open(Path(folder) / "water" / "liquid" / f"{i}.jpg").convert("RGB").resize((256, 256), Image.LANCZOS)).astype(np.float32) / 255 for i in range(4)]
    patches = np.asarray(Image.fromarray((np.tile(sea.lace()[1], (3, 3)) * 255).astype(np.uint8)).resize((3072, 3072), Image.BICUBIC).crop((1024, 1024, 2048, 2048))).astype(np.float32) / 255
    pick = smooth(0.35, 0.65, patches)[..., None]

    def spread(one):
        turned = np.roll(np.rot90(one), (97, 61), (0, 1))
        return np.tile(one, (4, 4, 1)) * (1 - pick) + np.tile(turned, (4, 4, 1)) * pick
    size = 0
    # (lava: its bright threads, and to add to them its slow body; fel: its deep, and its scum)
    for name, image in (("lava1", spread(art[2])), ("lava2", spread(art[3]) * 0.42), ("fel1", spread(art[0]) * np.float32([0.78, 0.74, 0.8])), ("fel2", spread(art[1]) * 0.35)):
        size += write(LIVING / "molten" / f"{name}.blp", blp.encode(np.rint(np.clip(image, 0, 1) * 255).astype(np.uint8), True))
    print(f"molten: {size / 1e6:.1f} MB")


def covers():
    folder = Path(sys.argv[1]).parent / "relief_world"
    for c in json.loads((folder / "cities.js").read_text().split("=", 1)[1].strip().rstrip(";")):
        if not c["cut"]:
            a = Image.open(folder / c["file"]).convert("RGBA").getchannel("A").resize((1024, 1024), Image.LANCZOS)
            write(LIVING / "cover" / f"{c['name']}.blp", blp.encode_cover(cover(np.asarray(a).astype(np.float32) / 255)))


def slopes(folder):
    """How the ground leans, as the site's light sees it: a picture for each way a slope can face, and one for how steep it
    is. The addon lets a low light brighten the ones that face it and darken the others."""
    lean = np.asarray(Image.open(Path(folder) / "slopes.webp").convert("RGB").resize((2048, 1024), Image.LANCZOS)).astype(np.float32)
    east, north = (lean[..., 0] - 128) / 96, (lean[..., 1] - 128) / 96
    east, north = np.where(np.abs(east) < 0.02, 0, east), np.where(np.abs(north) < 0.02, 0, north)
    long = np.sqrt(1 + east ** 2 + north ** 2)
    size = 0
    # (ground that rises to the east faces west)
    for name, v in (("west", east / long), ("east", -east / long), ("south", north / long), ("north", -north / long), ("steep", 1 - 1 / long)):
        size += write(LIVING / "slopes" / f"{name}.blp", blp.encode_cover(cover(np.clip(v, 0, 1), (0, 0, 0))))
    print(f"slopes: {size / 1e6:.1f} MB")


AIR = 80 / 3                       # game tiles


# Mist -----------------------------------------------------------------------------------------------------------------

def mist_lies(folder):
    """How thick each kind of mist lies, over the whole picture: 2048 pixels by 1024."""
    lies = np.asarray(Image.open(Path(folder) / "mists.webp").convert("RGB").resize((2048, 1024), Image.BICUBIC)).astype(np.float32) / 255
    k = np.minimum(lies[..., 0], 0.82)
    thick = np.clip((k - 0.3) / 0.5, 0, 1)
    there = (0.25 + 0.75 * k) * smooth(0.05, 0.22, lies[..., 0])
    return {name: np.where(image < 0.01, 0, image) for name, image in (("thick", there * thick), ("thin", there * (1 - thick)), ("ash", lies[..., 1]), ("haze", lies[..., 2]))}


def mist_squares(folder):
    """The game tiles each kind lies on, so that the addon draws none of it where there is none to see: {kind: {row: {col}}}."""
    out = {}
    for name, image in mist_lies(folder).items():
        h, w = image.shape
        out[name] = {row: cols for row in range(math.ceil(HEIGHT / 512)) if (cols := {col for col in range(math.ceil(WIDTH / 512))
                     if image[max(0, int(row * 512 / HEIGHT * h) - 2):int((row + 1) * 512 / HEIGHT * h) + 3, max(0, int(col * 512 / WIDTH * w) - 2):int((col + 1) * 512 / WIDTH * w) + 3].max(initial=0) > (0.045 if name in ("ash", "haze") else 0.02)})}
    return out


def mist(folder):
    """The website's (packages/map's mists.ts), whose cover goes by its billows and by how thick it lies. A mask can only
    multiply, so there are two sheets, as it is where it lies thick and where thin, and a mask for each that passes from the
    one to the other; and both again without the wisps, for far off. Its billows here repeat every AIR tiles."""
    shutil.rmtree(LIVING / "mist", ignore_errors=True)
    size = 0
    for name, image in mist_lies(folder).items():
        size += write(LIVING / "mist" / f"{name}.blp", blp.encode_cover(cover(image)))
    drift = np.asarray(Image.open(Path(folder) / "drift.webp").convert("RGB")).astype(np.float32)[..., 0] / 255
    n = 1024
    y, x = np.mgrid[0:n, 0:n] / n

    def at(u, v):
        u, v = (u % 1) * 256, (v % 1) * 256
        i, j = u.astype(int) % 256, v.astype(int) % 256
        fu, fv = u - np.floor(u), v - np.floor(v)
        return (drift[j, i] * (1 - fu) + drift[j, (i + 1) % 256] * fu) * (1 - fv) + (drift[(j + 1) % 256, i] * (1 - fu) + drift[(j + 1) % 256, (i + 1) % 256] * fu) * fv
    bend = at(x + 0.1, y) - 0.5, at(x + 0.6, y + 0.4) - 0.5
    banks = at(2 * x + y + bend[0] * 0.22, 2 * y - x + bend[1] * 0.22)          # (turned, and still whole turns of it)
    wisps = at(6 * x + bend[0] * 0.5 + 0.37, 8 * y + bend[1] * 0.5 + 0.37)

    def sheet(v, low, high, shade, by):
        step = max(1, round(by * n / AIR))
        lit = np.clip((v - np.roll(v, (step, step), (0, 1))) * 2.2, -1, 1) * shade
        a = smooth(low, high, v)
        return np.dstack([np.clip(np.float32([0.81, 0.85, 0.88]) + (0.06 * a + lit)[..., None], 0, 1), a]) * 255
    fine = 0.6 * banks + 0.4 * wisps
    for name, v in (("fine", fine), ("far", banks)):
        size += write(LIVING / "mist" / f"thick_{name}.blp", blp.encode_cover(np.rint(sheet(v, 0.196, 0.744, 0.07, 0.06)).astype(np.uint8)))
        size += write(LIVING / "mist" / f"thin_{name}.blp", blp.encode_cover(np.rint(sheet(v, 0.386, 0.854, 0.07, 0.06)).astype(np.uint8)))
    size += write(LIVING / "mist" / "low.blp", blp.encode_cover(cover(smooth(0.32, 0.85, fine))))
    # the clouds: the same, larger (the addon lays it so), and only here and there
    where = at(x + 0.7, y + 0.7)
    veils = banks + (fine - banks) * 0.4
    clouds = sheet(veils + (where - 0.5) * 0.9, 0.44, 0.92, 0.06, 0.07)
    clouds[..., :3] += np.float32([0.09, 0.08, 0.08]) * 255
    size += write(LIVING / "mist" / "clouds.blp", blp.encode_cover(np.clip(np.rint(clouds), 0, 255).astype(np.uint8)))
    y, x = (np.mgrid[0:64, 0:64] + 0.5) / 32 - 1            # one puff of smoke
    d = np.clip(1 - np.hypot(x, y), 0, 1)
    ragged = 0.7 + 0.3 * np.sin(x * 5 + 1) * np.sin(y * 4 + 2)
    size += write(LIVING / "mist" / "puff.blp", blp.encode_cover(cover(smooth(0, 0.75, d) * ragged, (222, 222, 224))))
    print(f"mist: {size / 1e6:.1f} MB")


# The Maelstrom --------------------------------------------------------------------------------------------------------

# The two films of it (film.mjs has the same): pixels, and picture units a pixel. The last FILM - FRAMES of its pictures are
# what follows the end, to pass into the beginning so that it goes round.
FILM = 76
SHOTS = {"near": (2048, 1680, 5070 / 2048, 2048), "far": (1024, 896, 10400 / 1024, 1024)}


def film_one(job):
    folder, shot, n = job
    wide, high, _, size = SHOTS[shot]

    def picture(k):
        raw = np.fromfile(Path(folder) / shot / f"{k}.raw", np.uint8).reshape(high, wide, 4)[::-1].astype(np.float32)
        return raw[..., :3] + np.float32([17, 43, 60]) * (1 - raw[..., 3:] / 255)       # over the open sea
    out = picture(n)
    after = n + FRAMES
    if after < FILM:
        k = (n + 0.5) / (FILM - FRAMES)
        out = out * k + picture(after) * (1 - k)
    image = Image.fromarray(np.clip(np.rint(out), 0, 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)
    return write(LIVING / "whirl" / shot / f"{n}.blp", blp.encode(np.asarray(image), False))


def whirl(folder):
    shutil.rmtree(LIVING / "whirl", ignore_errors=True)
    y, x = (np.mgrid[0:512, 0:512] + 0.5) / 256 - 1
    rho = np.hypot(x, y)
    size = write(LIVING / "whirl" / "round.blp", blp.encode_cover(cover(smooth(0.98, 0.76, rho))))
    size += write(LIVING / "whirl" / "flash.blp", blp.encode_cover(cover(smooth(1.0, 0.0, rho) ** 2)[::2, ::2]))
    jobs = [(BUILD / "film", shot, n) for shot in SHOTS for n in range(FRAMES)]
    with ProcessPoolExecutor(WORKERS * 2, initializer=slow_down) as pool:
        size += sum(pool.map(film_one, jobs))
    print(f"whirl: {size / 1e6:.1f} MB")


# Boats and zeppelins --------------------------------------------------------------------------------------------------

def bled(picture):
    """From colours times their cover to colours of their own, which go on a little past the edge: what is see-through has a
    colour too, and the game mixes it into the edge's."""
    a = np.asarray(picture).astype(np.float32)
    near = np.asarray(picture.filter(ImageFilter.BoxBlur(2))).astype(np.float32)
    out = np.where(a[..., 3:] > 0, a[..., :3] / np.maximum(a[..., 3:], 1), near[..., :3] / np.maximum(near[..., 3:], 0.5)) * 255
    return Image.fromarray(np.dstack([np.clip(out, 0, 255), a[..., 3]]).round().astype(np.uint8), "RGBA")


def wake_picture(name):
    """One of fleet_wake.mjs's, as colours times their cover, fading out before its edge. Its light counts as cover too, or the
    game, whose pictures hold no colour brighter than white, would lose what the light sides add."""
    a = np.fromfile(BUILD / "fleet" / f"{name}.raw", np.uint8).reshape(512, 512, 4)[::-1].astype(np.float32)
    y, x = (np.mgrid[0:512, 0:512] + 0.5) / 256 - 1
    a[..., 3] = a.max(-1)
    return Image.fromarray((a * smooth(1.0, 0.72, np.hypot(x, y))[..., None]).round().astype(np.uint8), "RGBa")


def ship_picture(kind, n):
    """A ship in one heading, or by night (_lit) what its lamps and windows give and the haze round them: as much there as it is
    bright, to lay over the dark. (The website's: apps/web/scripts/relief/fleet.py's lit.)"""
    if "wake" in kind:
        return wake_picture(f"{kind}_{n}")
    if not kind.endswith("_lit"):
        return Image.open(BUILD / "fleet" / f"{kind}_{n}.png").convert("RGBa")
    a = np.asarray(Image.open(BUILD / "fleet" / f"{kind[:-4]}_{n}_night.png").convert("RGBA").resize((512, 512), Image.LANCZOS)).astype(np.float32)
    # (the skyships' white decks throw back far more than the others')
    a = a[..., :3] * a[..., 3:] / 255 * (0.42 if kind.startswith("sky") else 1.0)
    soft = lambda by: np.asarray(Image.fromarray(a.clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(by))).astype(np.float32)
    a = (a + 0.55 * soft(3) + 0.6 * soft(11) + 0.6 * soft(36)).clip(0, 255)
    return Image.fromarray(np.dstack([a, a.max(-1)]).astype(np.uint8), "RGBa")


def wisp(n):
    """One of the four shapes of the mist the skyships float on (packages/map's wisps.ts): many soft rounds strewn about a line,
    a small bank of cloud, thin at its ends."""
    def chance(a, b):
        v = math.sin(a * 127.1 + b * 311.7) * 43758.5453
        return v - math.floor(v)
    v, u = (np.mgrid[0:128, 0:128] + 0.5) / 128
    clear = np.ones((128, 128))
    for i in range(30):
        t = i / 29
        thick = math.sin(math.pi * t)
        x, y, r = 0.2 + 0.6 * t, 0.5 + 0.05 * math.sin(t * 5 + n * 1.9) + 0.3 * thick * (chance(n, i) - 0.5), 0.06 + 0.15 * thick * (0.5 + chance(i, n + 9))
        clear *= 1 - np.interp(np.hypot(u - x, v - y) / r, (0, 0.5, 1), (0.17, 0.08, 0))
    return write(LIVING / "fleet" / f"wisp_{n + 1}.blp", blp.encode_cover(cover(1 - clear, (240, 247, 254))))


def fleet(folder):
    """fleet_render.py's pictures (build/fleet/<kind>_<heading>.png) as sheets for each kind, eight across and four down from
    heading 0, east, round to the north; in several sizes, as a picture drawn much smaller than it is flickers and one
    drawn larger is blurred. The largest are pictures of their own (<kind>_512_<heading>), so that only the one seen is loaded."""
    shutil.rmtree(LIVING / "fleet", ignore_errors=True)
    size = 0
    for kind, cells in [(kind + by, (64, 128, 256, 512)) for by in ("", "_lit") for kind in ("ship", "elf", "zeppelin", "skyblue", "skywhite")] + [("wake1", (64, 256, 512)), ("wake2", (64, 256, 512))]:
        with ThreadPoolExecutor(4) as pool:
            pictures = list(pool.map(lambda n: ship_picture(kind, n), range(32)))
        for cell in cells:
            across, each = (1, 1) if cell == 512 else (8, 32)
            for first in range(0, 32, each):
                sheet = Image.new("RGBA", (across * cell, each // across * cell))
                for i in range(each):
                    one = bled(pictures[first + i].resize((cell, cell), Image.LANCZOS))
                    sheet.paste(one, (i % across * cell, i // across * cell))
                name = f"{kind}_{cell}" + (f"_{first}" if each == 1 else "")
                size += write(LIVING / "fleet" / f"{name}.blp", blp.encode_cover(np.asarray(sheet)))
    size += sum(wisp(n) for n in range(4))
    print(f"fleet: {size / 1e6:.1f} MB")


# Night ----------------------------------------------------------------------------------------------------------------

def lights_of(folder):
    """[x, y (picture units), reach (yards), strength, red, green, blue, flame (yards), its red, green, blue] of every light that stands, and
    those a city has once it is open. What stands over an open city goes out as it opens (gone). One whose flame is out of
    sight, under a roof, has a last 0 in the list, and no flame here: only the light it lets out."""
    data = json.loads((Path(folder) / "lamps-2.json").read_text())

    def rows(of):
        out = []
        for one in of:
            if one[0] in KINDS:
                light, flame, size = coloured(one, data["colours"])
                out.append([one[1] * 512, one[2] * 512, one[3], one[4], *light, size, *flame])
        return np.float32(out).reshape(-1, 11)
    stands = [(kind, *one) for kind in KINDS for one in data.get(kind, [])]
    gone = [one for of in data["gone"].values() for one in of]
    return rows(stands + gone), {city: rows(of) for city, of in data["inside"].items()}, rows(stands)


def lamp_colour(rgb):
    return tuple(0.06 + v / 255 * 0.94 for v in rgb)


def coloured(one, colours):
    """The colour a light throws, that its flame has, and the flame's size in yards (0 for one out of sight), as night.ts has
    them: [kind, x, y, reach, strength, number of its colour, 0 for no flame or one more than the number of its flame's]."""
    own = one[5] if len(one) > 5 else -1
    flame = one[6] if len(one) > 6 else None
    of = lambda n: lamp_colour(colours[n]) if 0 <= n < len(colours) else KINDS[one[0]][0]
    return of(own), of(flame - 1 if flame else own), 0 if flame == 0 else KINDS[one[0]][1]


def shine_piece(folder, x0, y0, n, k):
    """The light lava and fel throw (glow.webp, 32 px a game tile), for n x n pixels of k picture units each."""
    im = Image.open(Path(folder) / "water" / "glow.webp").convert("RGB")
    s = 16 / k
    part = im.transform((n, n), Image.AFFINE, (1 / s, 0, x0 / s, 0, 1 / s, y0 / s), Image.BILINEAR)
    m = (np.asarray(part).astype(np.float32) / 255) ** 2
    return m[..., :1] * np.float32([2.6, 1, 0.34]) + m[..., 1:2] * np.float32([0.5, 1.7, 0.3]) + m[..., 2:] * np.float32([0.4, 1.5, 0.4])


@lru_cache(1)
def snow(folder):
    return Image.open(Path(folder) / "mists.webp").convert("RGBA").getchannel("A")


def snow_piece(folder, x0, y0, n, k):
    """How much of a lamp's light the ground shows (16 px a game tile): less on snow, which gives back most of it."""
    s = 32 / k
    part = snow(folder).transform((n, n), Image.AFFINE, (1 / s, 0, x0 / s, 0, 1 / s, y0 / s), Image.BILINEAR)
    return np.asarray(part).astype(np.float32)[..., None] / 255


def lit(folder, lights, level, col, row, ground):
    """The ground's own colour under the light that falls on it, and the flames, to add to it by night."""
    k = 2.0 ** (8 - level)
    x0, y0 = col * INNER - GUTTER, row * INNER - GUTTER
    light, flames = shine_piece(folder, x0, y0, SIZE, k), np.zeros((SIZE, SIZE, 3), np.float32)
    x, y = lights[:, 0] / k - x0, lights[:, 1] / k - y0
    reach = lights[:, 2] * 1.4 * YARD / k
    near = (x > -reach - 9) & (x < SIZE + reach + 9) & (y > -reach - 9) & (y < SIZE + reach + 9)
    for px, py, r, (_, _, _, strength, *colour, flame, fr, fg, fb) in zip(x[near], y[near], reach[near], lights[near]):
        burns = np.float32([fr, fg, fb]) * strength
        for size, tall, on, colour, air in ((r, 0.84, light, np.float32(colour) * strength, 0), (flame * YARD / k, 1.0, flames, burns, 0), (abs(flame) * HALO * YARD / k, 1.0, flames, burns, 1)):
            if size <= 0 or air and size < 2:
                continue
            grown = max(1.0, 1.6 / size)                    # from far off it is never less than a speck
            size *= grown
            l, t = max(int(px - size), 0), max(int(py - size), 0)
            rr, b = min(int(px + size) + 2, SIZE), min(int(py + size) + 2, SIZE)
            if l >= rr or t >= b:
                continue
            u, v = (np.arange(l, rr) - px) / size, (np.arange(t, b) - py)[:, None] / (size * tall)
            d = np.clip(1 - u * u - v * v, 0, 1)[..., None]
            if on is light:                                 # two lamps together are brighter than one, never white
                add = colour * d * d * 0.5 / grown ** 1.4
                on[t:b, l:rr] = 1 - (1 - np.minimum(on[t:b, l:rr], 1)) * (1 - add)
            elif air:                                       # (round a flame the air glows too, faintly)
                on[t:b, l:rr] += colour * np.clip(1 - np.sqrt(1 - d), 0, 1) ** 2 * 0.17
            else:
                on[t:b, l:rr] += colour * (d * d * 0.22 + d ** 6 * 0.45) / grown ** 0.62
    light = np.minimum(light * 2.6 * snow_piece(folder, x0, y0, SIZE, k), 1 - SKY * 0.7)
    return np.clip(ground.astype(np.float32) * light + np.minimum(flames, 0.9) * 255, 0, 255)


def night_one(job):
    folder, lights, path, name, level, col, row = job
    k = 2.0 ** (8 - level)
    reach = 60 * YARD / k
    x, y = lights[:, 0] / k - col * INNER, lights[:, 1] / k - row * INNER
    if not ((x > -reach) & (x < INNER + reach) & (y > -reach) & (y < INNER + reach)).any() \
            and shine_piece(folder, col * INNER, row * INNER, 64, k * 8).max() < 0.02:
        return name, level, col, row, 0
    out = lit(folder, lights, level, col, row, np.asarray(Image.open(path).convert("RGB")))
    if out.max() < 10:
        return name, level, col, row, 0
    where = LIVING / "night" / (f"open/{name}" if name else "") / str(level) / f"{col}_{row}.blp"
    return name, level, col, row, write(where, blp.encode(np.rint(out).astype(np.uint8), False))


def night(folder):
    shutil.rmtree(LIVING / "night", ignore_errors=True)
    lights, inside, outside = lights_of(folder)
    jobs = []
    for level in NIGHT_LEVELS:
        for path in sorted((ADDON / "Tiles" / str(level)).glob("*.blp")):
            col, row = map(int, path.stem.split("_"))
            jobs.append((folder, lights, path, "", level, col, row))
    for city in json.loads((BUILD / "open.json").read_text()):
        own = np.concatenate([outside, inside.get(city["name"], outside[:0])])
        for level in city["levels"]:
            if int(level) <= 9:
                for path in sorted((ADDON / "Tiles" / "open" / city["name"] / level).glob("*.blp")):
                    col, row = map(int, path.stem.split("_"))
                    jobs.append((folder, own, path, city["name"], int(level), col, row))
    out, total, said, started = {}, 0, time.time(), time.time()
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for i, (name, level, col, row, size) in enumerate(pool.map(night_one, jobs, chunksize=4), 1):
            total += size
            if size:
                out.setdefault(name, {}).setdefault(level, {}).setdefault(row, []).append(col)
            if time.time() - said > 20 or i == len(jobs):
                said = time.time()
                print(f"night: {i} of {len(jobs)}, {total / 1e6:.0f} MB, {(said - started) / i * (len(jobs) - i):.0f} s left", flush=True)
    save("night", out)


# The table ------------------------------------------------------------------------------------------------------------

def by_place(folder):
    """The flames and the chimneys, by squares of a game tile: "x,y,colour,flame,strength;..." in picture units from the
    square's corner, the flame in picture units too; for a chimney "x,y;..."."""
    data = json.loads((Path(folder) / "lamps-2.json").read_text())
    flames, smoke, tints = {}, {}, {}
    stands = [(k, *one) for k in KINDS for one in data.get(k, [])] + [tuple(one) for of in data["gone"].values() for one in of if one[0] in KINDS]
    for one in stands:
        _, x, y, _, strength, *_ = one
        _, colour, size = coloured(one, data["colours"])
        if size <= 0:
            continue
        at, tint = (int(x), int(y)), tuple(round(float(v), 2) for v in colour)
        flames.setdefault(at, []).append(f"{(x % 1) * 512:.1f},{(y % 1) * 512:.1f},{tints.setdefault(tint, len(tints) + 1)},{size * YARD:.1f},{strength:.2f}")
    for x, y, *_ in data["smoke"]:
        smoke.setdefault((int(x), int(y)), []).append(f"{(x % 1) * 512:.1f},{(y % 1) * 512:.1f}")
    return {name: {f"{x}_{y}": ";".join(v) for (x, y), v in of.items()} for name, of in (("flames", flames), ("smoke", smoke))}, list(tints)


def grids(levels, pad):
    lines = []
    for level, rows in levels.items():
        first = min(min(cols) for cols in rows.values())
        lines.append(f"{pad}[{level}] = {{ col = {first}, rows = {{")
        lines += [f'{pad}    [{row}] = "{"".join("#" if n in cols else "." for n in range(first, max(cols) + 1))}",' for row, cols in rows.items()]
        lines.append(f"{pad}}} }},")
    return lines


def table():
    read = lambda name: json.loads((BUILD / f"{name}.json").read_text()) if (BUILD / f"{name}.json").exists() else {}
    lines = ["-- Generated by scripts/living.py: do not edit, and do not commit. Its header says what each part is.",
             "SmoothMapAssets.living = {", f"    frames = {FRAMES},", "    water = {"]
    for level, rows in read("water").items():
        lines.append(f"        [{level}] = {{ col = 0, rows = {{")
        lines += [f'            [{row}] = "{text}",' for row, text in rows.items()]
        lines.append("        } },")
    lines += ["    },"]
    lines += [f"    surf = {{ phases = {sea.PHASES}, cell = {sea.CELL}, rim = {sea.RIM},"]
    for level, rows in read("surf").items():
        lines += [f"        [{level}] = {{ upto = {SURF[int(level)][1]}, spacing = {SURF[int(level)][0]}, levels = {{"] + grids({level: rows}, "            ") + ["        } },"]
    # The boats' and zeppelins' courses (fleet.py): by the game's own number, its stops as which point, and points "x,y;x,y;..."
    lines += ["    },", "    fleet = {"]
    for path, one in read("fleet").items():
        lines.append(f'        [{path}] = {{ boat = {str(one["boat"]).lower()}, stops = {{ {", ".join(str(n + 1) for n in one["stops"])} }}, points = "{";".join(f"{x},{y}" for x, y in one["points"])}" }},')
    lines += ["    },", "    whirl = { "+ ", ".join(f"{shot} = {{ {w * k / 2:g}, {h * k / 2:g} }}" for shot, (w, h, k, _) in SHOTS.items()) + " },"]
    for name, rows in read("lava").items():
        lines += [f"    {name} = {{"] + grids({6: rows}, "        ") + ["    },"]
    # Where in its squares there is water or lava: 8 by 8 parts of each, north row first
    lines += ["    cells = {"]
    for what, squares in read("cells").items():
        lines += [f"        {what} = {{"] + [f'            ["{at}"] = "{text}",' for at, text in squares.items()] + ["        },"]
    lines += ["    },"]
    # Where each kind of mist lies, by game tiles (512 picture units)
    lines += ["    air = {"]
    for name, rows in mist_squares(sys.argv[1]).items():
        first = min(min(cols) for cols in rows.values())
        lines += [f"        {name} = {{ col = {first}, rows = {{"] + [f'            [{row}] = "{"".join("#" if n in cols else "." for n in range(first, max(cols) + 1))}",' for row, cols in rows.items()] + ["        } },"]
    lines += ["    },"]
    lights = read("night")
    lines += ["    night = {"] + grids(lights.get("", {}), "        ") + ["    },", "    open = {"]
    for city, levels in lights.items():
        if city:
            lines += [f"        {city} = {{"] + grids(levels, "            ") + ["        },"]
    lamps, tints = by_place(sys.argv[1])
    lines += ["    },", "    colours = { " + ", ".join("{ %g, %g, %g }" % c for c in tints) + " },"]
    for name, squares in lamps.items():
        lines += [f"    {name} = {{"] + [f'        ["{at}"] = "{text}",' for at, text in squares.items()] + ["    },"]
    lines += ["}", ""]
    write(BUILD / "Living.new", "\n".join(lines).encode("ascii"))
    replace(BUILD / "Living.new", ADDON / "Living.lua")


if __name__ == "__main__":
    slow_down()
    source, steps = sys.argv[1], sys.argv[2:] or ["waves", "water", "surf", "lava", "molten", "cells", "covers", "mist", "slopes", "fleet", "whirl", "night"]
    for step in steps:
        started = time.time()
        {"waves": waves, "water": lambda: water(source), "surf": lambda: surf(source), "lava": lambda: lava(source), "molten": lambda: molten(source), "cells": lambda: cells(source), "covers": covers, "mist": lambda: mist(source), "slopes": lambda: slopes(source), "fleet": lambda: fleet(source), "whirl": lambda: whirl(source), "night": lambda: night(source)}[step]()
        print(f"  {step}: {time.time() - started:.0f} s", flush=True)
    table()
