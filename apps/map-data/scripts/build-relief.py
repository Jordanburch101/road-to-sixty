"""Builds the relief map's data addon, RoadToSixty_Relief: the painted relief picture as compressed textures (BLP), and
the table its Relief.lua reads (which pictures there are, and how high the ground is).

  python scripts/build-relief.py <sharp folder> <relief scripts> <download cache> [pictures] [heights] [tests]
                                 [--levels 3-7] [--region <name>] [--no-mips]

  <sharp folder>    the finished relief pyramid: <level>/<x>_<y>.jpg, 256 px each, level 8 at 512 px a game tile
  <relief scripts>  apps/web/scripts/relief, for its terrain reader (adt.py)
  <download cache>  the renderer's cache of game files (RELIEF_CACHE). All three are only read.

With no step named it does the first three:
  pictures  RoadToSixty_Relief/Tiles/<level>/<col>_<row>.blp, and Tga/ for the coarse level TGA_LEVEL
  heights   the ground's height all over the world, from the game's terrain files
  tests     Test/: one picture in each format for /rts reliefprobe, each with its format's name painted on
  places    prints where known places land, worked out here from the game's full heights: the list
            apps/addon/tests/relief_test.lua holds Relief.lua against (only when named)
and writes RoadToSixty_Relief/ReliefData.lua from what the steps left in build/. None of it is committed: the pictures
are made from the game's art. Needs Pillow and numpy.

A texture is SIZE px with GUTTER px of its neighbours all round, so SIZE - 2 * GUTTER of picture: filtering at a
texture's edge then reads the neighbour's true colours and no seam shows, in the first mipmap too. SIZE 512 was picked
over 256 (four times the files and draws) and 1024 (more open sea carried along).

Runs below normal priority, with WORKERS processes, as the renders share the machine.
"""
import argparse
import ctypes
import io
import json
import math
import os
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from functools import lru_cache
from pathlib import Path

sys.dont_write_bytecode = True      # the relief scripts' folder is somebody else's: leave no __pycache__ there
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blp

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "RoadToSixty_Relief"
BUILD = ROOT / "build"
WORKERS = 3
SIZE, GUTTER = 512, 2
INNER = SIZE - 2 * GUTTER
SOURCE = 256                        # px of a file of the pyramid
WIDTH, HEIGHT = 46592, 23906        # the whole picture at level 8
SEA = (17, 43, 60)                  # open sea, exactly, where the pyramid has no file
SEA_SLACK = 3                       # a texture whose every pixel is this near SEA is left out
TGA_LEVEL = 4                       # the whole world as TGA at this level, should BLP not load
# Level 8 for one piece of the world: map ID, then the game tiles (col, row) it covers, from and to
REGIONS = {
    "elwynn": (0, 28, 47, 35, 52),
    "teldrassil": (1, 27, 10, 33, 16),
}

YARDS = 1600 / 3                    # a game tile
SAMPLES = 32                        # heights a game tile each way (16.7 yards apart; 16 was up to twice as far off)
STEP = 0.3                          # yards a height is stored to
LOWEST = -400                       # yards: the lowest stored; ground below it is under some sea or no ground
CHARS = [chr(c) for c in range(32, 127) if chr(c) not in '"\\']     # 93 characters a Lua string holds as they are
MAPS = {0: 0, 1: 0, 2991: 250}      # map ID -> its sea's height in yards (Zephras Isle hangs in the air; islesea.py)


def slow_down():
    """Below normal priority on Windows, for this process and so its workers."""
    if os.name == "nt":
        k = ctypes.windll.kernel32
        k.GetCurrentProcess.restype = ctypes.c_void_p
        k.SetPriorityClass.argtypes = (ctypes.c_void_p, ctypes.c_uint32)
        k.GetPriorityClass.argtypes = (ctypes.c_void_p,)
        k.SetPriorityClass(k.GetCurrentProcess(), 0x4000)
        assert k.GetPriorityClass(k.GetCurrentProcess()) == 0x4000


# Pictures -------------------------------------------------------------------------------------------------------------

@lru_cache(maxsize=48)
def source(folder, level, x, y):
    """A file of the pyramid, or None for open sea. A render may be replacing it, so a broken read is tried again."""
    path = Path(folder) / str(level) / f"{x}_{y}.jpg"
    for attempt in range(6):
        try:
            return np.asarray(Image.open(io.BytesIO(path.read_bytes())).convert("RGB"))
        except FileNotFoundError:
            # (a file being replaced is gone for a moment: only one missing twice is sea)
            if attempt:
                return None
            time.sleep(0.02)
        except OSError:
            if attempt == 5:
                raise
            time.sleep(0.5)


def piece(folder, level, x0, y0, w, h):
    """The picture of a level from x0, y0 (which may lie outside it), w x h."""
    out = np.empty((h, w, 3), np.uint8)
    out[:] = SEA
    for ty in range(y0 // SOURCE, (y0 + h - 1) // SOURCE + 1):
        for tx in range(x0 // SOURCE, (x0 + w - 1) // SOURCE + 1):
            im = source(folder, level, tx, ty) if tx >= 0 and ty >= 0 else None
            if im is None:
                continue
            ax, ay = tx * SOURCE - x0, ty * SOURCE - y0
            l, t, r, b = max(ax, 0), max(ay, 0), min(ax + im.shape[1], w), min(ay + im.shape[0], h)
            out[t:b, l:r] = im[t - ay:b - ay, l - ax:r - ax]
    return out


def texture(folder, level, col, row):
    return piece(folder, level, col * INNER - GUTTER, row * INNER - GUTTER, SIZE, SIZE)


def is_sea(image):
    return np.abs(image.astype(int) - SEA).max() <= SEA_SLACK


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return len(data)


def tga(image, path):
    """As the addon's own TGA files are, which the game is known to load: 32 bit, not compressed."""
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(image).convert("RGBA").save(path)
    return path.stat().st_size


def one(job):
    folder, level, col, row, mips = job
    image = texture(folder, level, col, row)
    if is_sea(image):
        return level, col, row, 0
    size = write(ADDON / "Tiles" / str(level) / f"{col}_{row}.blp", blp.encode(image, mips))
    if level == TGA_LEVEL:
        tga(image, ADDON / "Tga" / str(level) / f"{col}_{row}.tga")
    return level, col, row, size


def region_box(name):
    """A region's textures at level 8: col, row from and to. Room is left above it, as high ground is drawn further up."""
    dx, dy = {0: (28, -14), 1: (-17, -5)}[REGIONS[name][0]]
    _, c0, r0, c1, r1 = REGIONS[name]
    lean = math.cos(math.radians(35))
    return (int((c0 + dx + 17) * 512 // INNER), int(((r0 + dy + 6) * lean - 0.3) * 512 // INNER),
            int((c1 + dx + 17) * 512 // INNER), int((r1 + dy + 6) * lean * 512 // INNER))


def pictures(folder, levels, region, mips):
    boxes = {}
    for level in levels:
        k = 2 ** (8 - level)
        boxes[level] = 0, 0, math.ceil(WIDTH / k / INNER) - 1, math.ceil(HEIGHT / k / INNER) - 1
    boxes[8] = region_box(region)
    jobs = [(folder, level, col, row, mips) for level, (c0, r0, c1, r1) in boxes.items()
            for row in range(r0, r1 + 1) for col in range(c0, c1 + 1)]
    found = {level: [] for level in boxes}
    total, started, said = 0, time.time(), time.time()
    for sort in ("Tiles", "Tga"):       # a texture that is sea now must not stay from a run before
        for old in (ADDON / sort).glob("*/*_*.*"):
            old.unlink()
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for i, (level, col, row, size) in enumerate(pool.map(one, jobs, chunksize=8), 1):
            if size:
                found[level].append((col, row))
                total += size
            if time.time() - said > 20 or i == len(jobs):
                said = time.time()
                print(f"pictures: {i} of {len(jobs)}, {total / 1e6:.0f} MB, "
                      f"{(said - started) / i * (len(jobs) - i):.0f} s left", flush=True)
    for level, tiles in found.items():
        print(f"  level {level}: {len(tiles)} textures")
    save("pictures", {"region": region, "mips": mips,
                      "levels": {level: {"tiles": tiles, "part": level == 8} for level, tiles in found.items()}})


# Heights --------------------------------------------------------------------------------------------------------------

def terrain(scripts, cache):
    """The renderer's terrain reader, kept from downloading: what its cache lacks is an error, never a write to it."""
    os.environ["RELIEF_CACHE"] = str(cache)
    os.environ.setdefault("RELIEF_CONTINENT", "0")
    sys.path.insert(0, str(scripts))
    import adt
    def read_only(_, name):
        return (Path(cache) / name).read_bytes()
    adt.tiles.fetch = read_only
    adt.tiles.isle()                # finds where Zephras Isle lies on the grid
    return adt


def surface(adt, file_id, sea):
    """A game tile's 129 x 129 heights where one stands or swims: the ground, or the water over it."""
    ground, water, _ = adt.read(file_id)
    level = np.full_like(ground, np.nan)
    level[:128, :128] = water
    level[128], level[:, 128] = level[127], level[:, 127]       # (the shared edge has no water of its own)
    return np.maximum(np.fmax(ground, level), sea if sea else LOWEST)


def pack_heights(samples):
    v = np.clip(np.rint((samples.ravel() - LOWEST) / STEP), 0, len(CHARS) ** 2 - 1).astype(int)
    return "".join(CHARS[a // len(CHARS)] + CHARS[a % len(CHARS)] for a in v)


def heights(scripts, cache):
    adt = terrain(scripts, cache)
    out = {}
    for m, sea in MAPS.items():
        folder, _, dx, dy = adt.tiles.CONTINENTS[m]
        ids = {k: v[0] for k, v in adt.wdt_ids(folder).items()}
        tiles, said = {}, time.time()
        for i, ((col, row), file_id) in enumerate(sorted(ids.items()), 1):
            s = surface(adt, file_id, sea)[::128 // SAMPLES, ::128 // SAMPLES]
            if np.abs(s - sea).max() > STEP:
                tiles[f"{col}_{row}"] = pack_heights(s)
            if time.time() - said > 20 or i == len(ids):
                said = time.time()
                print(f"heights: map {m}, {i} of {len(ids)} tiles, {len(tiles)} kept", flush=True)
        out[m] = {"dx": dx, "dy": dy, "sea": sea, "tiles": tiles}
    save("heights", out)


# Tests ----------------------------------------------------------------------------------------------------------------

def tests(folder):
    """The same picture (Goldshire) in each format, its name painted into its pixels, so what shows
    in the game can't be mistaken for another file. File names differ too: the game is given paths without endings."""
    # 256 px of level 8 round Goldshire
    x, y = 39364, 17477
    image = piece(folder, 8, x - 128, y - 128, 256, 256)
    font = ImageFont.load_default(size=22)
    kinds = {"test_tga": "TGA", "test_dxt_mips": "BLP DXT1 mips", "test_dxt": "BLP DXT1", "test_raw": "BLP raw"}
    for name, label in kinds.items():
        im = Image.fromarray(image)
        d = ImageDraw.Draw(im)
        d.rectangle((0, 0, 255, 30), fill=(20, 20, 20))
        d.text((8, 2), label, fill=(255, 255, 255), font=font)
        a = np.asarray(im)
        if name == "test_tga":
            tga(a, ADDON / "Test" / f"{name}.tga")
        else:
            write(ADDON / "Test" / f"{name}.blp", blp.encode(a, name == "test_dxt_mips", name == "test_raw"))
    print("tests: wrote", ", ".join(kinds))


# Known places ---------------------------------------------------------------------------------------------------------

PLACES = {      # flight masters where the game has them (TaxiNodes), then Goldshire and spots on Zephras Isle
    "Goldshire": (0, -9464, 62), "Stormwind": (0, -8833, 479), "Sentinel Hill": (0, -10629, 1037),
    "Booty Bay": (0, -14272, 300), "Light's Hope Chapel": (0, 2271, -5341), "Ironforge": (0, -4822, -1155),
    "Crossroads": (1, -442, -2596), "Thunder Bluff": (1, -1197, 30), "Orgrimmar": (1, 1678, -4316),
    "Rut'theran Village": (1, 8644, 841), "Darnassus": (1, 9947, 2557), "Everlook": (1, 6799, -4742),
    "Gadgetzan": (1, -7224, -3735), "Zephras Isle, middle": (2991, 2650, 1000), "Zephras Isle, south": (2991, 2000, 1200),
    "the open sea": (0, -9000, 6000),
}


def places(scripts, cache):
    adt = terrain(scripts, cache)
    for name, (m, x, y) in PLACES.items():
        folder, _, dx, dy = adt.tiles.CONTINENTS[m]
        col, row = 32 - y / YARDS, 32 - x / YARDS
        ids = adt.wdt_ids(folder).get((int(col), int(row)))
        high = float(MAPS[m])
        if ids:
            s = surface(adt, ids[0], MAPS[m])
            u, v = (col % 1) * 128, (row % 1) * 128
            i, j = int(u), int(v)
            u, v = u - i, v - j
            high = float((s[j, i] * (1 - u) + s[j, i + 1] * u) * (1 - v) + (s[j + 1, i] * (1 - u) + s[j + 1, i + 1] * u) * v)
        px = (col + dx + 17) * 512
        py = (row + dy + 6) * 512 * math.cos(math.radians(35)) - high * math.sin(math.radians(35)) * 512 / YARDS
        print(f'    {{ "{name}", {m}, {x}, {y}, {high:.1f}, {px:.1f}, {py:.1f} }},')


# The table ------------------------------------------------------------------------------------------------------------

def save(name, data):
    BUILD.mkdir(exist_ok=True)
    (BUILD / f"{name}.json").write_text(json.dumps(data))


def table():
    """ReliefData.lua, in the form its header gives, from both steps' results."""
    pics = json.loads((BUILD / "pictures.json").read_text())
    high = json.loads((BUILD / "heights.json").read_text())
    lines = ["-- Generated by scripts/build-relief.py: do not edit, and do not commit. Relief.lua's header has the form.",
             "RoadToSixtyRelief = {",
             f"    width = {WIDTH}, height = {HEIGHT}, size = {SIZE}, gutter = {GUTTER}, tgaLevel = {TGA_LEVEL},",
             f'    region = "{pics["region"]}",',
             "    levels = {"]
    for level, e in sorted(pics["levels"].items(), key=lambda kv: int(kv[0])):
        rows = {}
        for col, row in e["tiles"]:
            rows.setdefault(row, set()).add(col)
        k = 2 ** (8 - int(level))
        cols = math.ceil(WIDTH / k / INNER)
        lines.append(f'        [{level}] = {{ part = {str(e["part"]).lower()}, rows = {{')
        for row, have in sorted(rows.items()):
            lines.append(f'            [{row}] = "{"".join("#" if c in have else "." for c in range(cols))}",')
        lines.append("        } },")
    lines += ["    },", f"    samples = {SAMPLES}, step = {STEP}, lowest = {LOWEST},", "    maps = {"]
    for m, e in high.items():
        lines.append(f'        [{m}] = {{ dx = {e["dx"]}, dy = {e["dy"]}, sea = {e["sea"]}, heights = {{')
        lines += [f'            ["{k}"] = "{v}",' for k, v in e["tiles"].items()]
        lines.append("        } },")
    lines += ["    },", "}", ""]
    size = write(ADDON / "ReliefData.lua", "\n".join(lines).encode("ascii"))
    print(f"ReliefData.lua: {size / 1e6:.1f} MB")


def levels_of(text):
    a, _, b = text.partition("-")
    return range(int(a), int(b or a) + 1)


def main():
    p = argparse.ArgumentParser(description="Builds RoadToSixty_Relief's pictures and table (see this file's header).")
    p.add_argument("sharp")
    p.add_argument("scripts")
    p.add_argument("cache")
    p.add_argument("steps", nargs="*")
    p.add_argument("--levels", type=levels_of, default=range(3, 8))
    p.add_argument("--region", choices=REGIONS, default="elwynn")
    p.add_argument("--no-mips", action="store_true")
    a = p.parse_args()
    slow_down()
    steps = a.steps or ["pictures", "heights", "tests"]
    if "tests" in steps:
        tests(a.sharp)
    if "heights" in steps:
        heights(a.scripts, a.cache)
    if "pictures" in steps:
        pictures(a.sharp, a.levels, a.region, not a.no_mips)
    if "places" in steps:
        places(a.scripts, a.cache)
    if a.steps != ["places"] and (BUILD / "pictures.json").exists() and (BUILD / "heights.json").exists():
        table()


if __name__ == "__main__":
    main()
