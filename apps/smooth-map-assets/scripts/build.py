"""Builds the relief map's data addon, SmoothMapAssets: the painted relief picture as compressed textures (BLP), and
the table Road to Sixty's Relief.lua reads (which pictures there are, and how high the ground is).

  python scripts/build.py <sharp folder> <relief scripts> <download cache> [steps]
                                 [--levels 3-9] [--only Stormwind,Teldrassil] [--mips] [--again]

  <sharp folder>    the finished relief pyramid: <level>/<x>_<y>.jpg, 256 px each, level 8 at 512 px a game tile
  <relief scripts>  apps/web/scripts/relief, for its terrain reader (adt.py)
  <download cache>  the renderer's cache of game files (RELIEF_CACHE). All three are only read.

With no step named it does the pictures, which is what changes as renders finish. Run it again after any render: only
textures whose own files changed are made anew (by the files' contents, as the renderer writes them all out again each
time), and --again makes them all.
  pictures  SmoothMapAssets/Tiles/<level>/<col>_<row>.blp
            Level 9 (1024 px a game tile, as sharp as the renders) is for the whole world, and by far the largest:
            --only makes it just for places SHARP lists, to try it while the map still changes, and keeps what is there
  open      SmoothMapAssets/Tiles/open/<city>/<level>/<col>_<row>.blp: the cities with their roofs off, the mountain or
            the tree over them cut away (the viewer's close-ups, cities.js beside the sharp folder), laid on the map
  heights   the ground's height all over the world, from the game's terrain files (once, unless the game's land changes)
  floors    the floors of cities that are one great building (CITIES), from wow.export's models: --exports <folder>.
            The terrain there is a mountain's outside (Ironforge), the ruins above (the Undercity) or a placeholder
  flights   the heights flight paths fly at: --flights <TaxiPathNode.csv>, from
            https://wago.tools/db2/TaxiPathNode/csv?build=<build>
  tests     Test/: one picture in each format for /rts reliefprobe, each with its format's name painted on
  places    prints where known places land, worked out here from the game's full heights: the list
            apps/addon/tests/relief_test.lua holds Relief.lua against
and writes SmoothMapAssets/Data.lua from what the steps left in build/. None of it is committed: the pictures
are made from the game's art. Needs Pillow and numpy.

With --count, nothing is built, and the textures level 9 takes for the whole world are counted from the files.

The game may be running with this addon linked: new textures are made in build/new/ and put in place whole, one by one,
once all are done, then the table, and only then are textures no longer listed taken away. /reload shows them.

A texture is SIZE px with GUTTER px of its neighbours all round, so SIZE - 2 * GUTTER of picture: filtering at a
texture's edge then reads the neighbour's true colours and no seam shows. SIZE 512 was picked over 256 (four times the
files and draws) and 1024 (more open sea carried along, and four times as much to load at once as the view moves).
There are no mipmaps: a view draws the level nearest its zoom, less than halved, so they would hardly be used, and
they add a third to the size on disk and in memory. --mips adds them, should far out views shimmer as they move.

Runs below normal priority, with WORKERS processes, as the renders share the machine.
"""
import argparse
import csv
import ctypes
import hashlib
import io
import json
import math
import os
import shutil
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
ADDON = ROOT / "SmoothMapAssets"
BUILD = ROOT / "build"
WORKERS = 4
SIZE, GUTTER = 512, 2
INNER = SIZE - 2 * GUTTER
SOURCE = 256                        # px of a file of the pyramid
WIDTH, HEIGHT = 46592, 23906        # the whole picture at level 8
SEA = (17, 43, 60)                  # open sea, exactly, where the pyramid has no file
SEA_SLACK = 3                       # a texture whose every pixel is this near SEA is left out
MADE_BY = 2                         # raised when a texture would come out differently from the same files (blp.py)

# Places --only can make level 9 for: map ID, then world x north to south and world y west to east, in yards.
SHARP = {
    "Stormwind": (0, -8250, -9200, 1400, 200),
    "Ironforge": (0, -4550, -5250, -650, -1400),
    "Undercity": (0, 1950, 1250, 650, -100),
    "Teldrassil": (1, 10900, 8500, 2900, 600),
}

FORMAT = 1                          # the table's form: raised with FORMAT in Road to Sixty's Relief.lua
OPEN_LEVELS = (7, 8, 9, 10, 11)     # an open city's levels; 10 and 11 (2048 and 4096 px a game tile) for those rendered that sharp
YARDS = 1600 / 3                    # a game tile
SAMPLES = 32                        # heights a game tile each way (16.7 yards apart; 16 was up to twice as far off)
STEP = 0.3                          # yards a height is stored to
LOWEST = -400                       # yards: the lowest stored; ground below it is under some sea or no ground
CHARS = [chr(c) for c in range(32, 127) if chr(c) not in '"\\']     # 93 characters a Lua string holds as they are
# Cities that are one model: map ID, its name in the export, the height most of its streets lie at, how far from that
# its floors go (yards). The Undercity lies under ruins one walks too, and a position doesn't say which: the city wins,
# as people spend their time there and the map opens to it.
CITIES = {
    "Ironforge": (0, r"ironforge\20884", 502, 45),
    "Undercity": (0, r"undercity\20736", -50, 35),
    "Orgrimmar": (1, r"orgrimmar\21142", 25, 60),
    "Stormwind": (0, r"stormwindcity\21138", 95, 40),
    "Dalaran": (0, r"dalaran\18950", 97, 30),           # (its streets are 50 yards over the hill it stands on)
    "Booty Bay": (0, r"unknown\21064", 24, 26),
}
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

@lru_cache(maxsize=160)
def file_bytes(folder, level, x, y):
    """A file of the pyramid, or None for open sea. A render may be replacing it, so a broken read is tried again."""
    path = Path(folder) / str(level) / f"{x}_{y}.jpg"
    for attempt in range(8):
        try:
            data = path.read_bytes()
            if data[-2:] == b"\xff\xd9":        # a JPEG's end: a shorter one is still being written
                return data
        except FileNotFoundError:
            # (a file being replaced is gone for a moment: only one missing twice is sea)
            if attempt:
                return None
        except OSError:
            pass
        time.sleep(0.02 if attempt == 0 else 0.5)
    raise OSError(f"{path} could not be read whole")


@lru_cache(maxsize=48)
def source(folder, level, x, y):
    data = file_bytes(folder, level, x, y)
    return None if data is None else np.asarray(Image.open(io.BytesIO(data)).convert("RGB"))


def files_of(col, row):
    """The pyramid's files a texture is cut from: x, y of each."""
    x0, y0 = col * INNER - GUTTER, row * INNER - GUTTER
    return [(x, y) for y in range(y0 // SOURCE, (y0 + SIZE - 1) // SOURCE + 1)
            for x in range(x0 // SOURCE, (x0 + SIZE - 1) // SOURCE + 1) if x >= 0 and y >= 0]


def key_of(folder, level, col, row, mips):
    """What a texture is made from, as a short code: the same code, the same texture. Empty when it is all missing."""
    data = [file_bytes(folder, level, x, y) for x, y in files_of(col, row)]
    if not any(data):
        return ""
    h = hashlib.sha1(f"{MADE_BY} {SIZE} {GUTTER} {mips}".encode())
    for d in data:
        h.update(hashlib.sha1(d or b"").digest())
    return h.hexdigest()[:16]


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


def replace(new, path):
    """Puts a finished file in place of the old one, in one step, waiting while the game has the old one open."""
    path.parent.mkdir(parents=True, exist_ok=True)
    for attempt in range(40):
        try:
            return os.replace(new, path)
        except PermissionError:
            time.sleep(0.25)
    raise PermissionError(f"{path} stayed in use")


def one(job):
    """Makes a texture in build/new/ if what it is made from changed. Returns its place, code, size (0 for open sea),
    and whether it is new."""
    folder, level, col, row, mips, old_key, old_size = job
    key = key_of(folder, level, col, row, mips)
    name = f"{level}/{col}_{row}"
    if not key:
        return name, "", 0, False
    if key == old_key and (not old_size or (ADDON / "Tiles" / f"{name}.blp").exists()):
        return name, key, old_size, False
    image = texture(folder, level, col, row)
    if is_sea(image):
        return name, key, 0, False
    return name, key, write(BUILD / "new" / f"{name}.blp", blp.encode(image, mips)), True


def built():
    """What pictures() left: {"level/col_row": (what it is made from, size)}, and the levels made for the whole world."""
    if not (BUILD / "tiles.json").exists():
        return {}, set()
    data = json.loads((BUILD / "tiles.json").read_text())
    if "whole" not in data:         # (as first saved, when level 9 was made for Stormwind alone)
        data = {"tiles": data, "whole": [3, 4, 5, 6, 7, 8]}
    return data["tiles"], set(data["whole"])


def pictures(folder, levels, mips, again, only):
    old, whole = built()
    codes = {} if again else old
    jobs = []
    for level in levels:
        k = 2 ** (8 - level)
        wanted = sharp_places(level, only) if level > 8 and only else ((col, row) for row in range(math.ceil(HEIGHT / k / INNER))
                                                         for col in range(math.ceil(WIDTH / k / INNER)))
        for col, row in sorted(wanted):
            key, size = codes.get(f"{level}/{col}_{row}", ("", 0))
            jobs.append((folder, level, col, row, mips, key, size))
    shutil.rmtree(BUILD / "new", ignore_errors=True)
    asked = {f"{level}/{col}_{row}" for _, level, col, row, *_ in jobs}
    tiles = {n: v for n, v in old.items() if n not in asked}
    whole |= {level for level in levels if level < 9 or not only}
    made, total, started, said = [], 0, time.time(), time.time()
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for i, (name, key, size, new) in enumerate(pool.map(one, jobs, chunksize=8), 1):
            if key:
                tiles[name] = key, size
            if new:
                made.append(name)
                total += size
            if time.time() - said > 20 or i == len(jobs):
                said = time.time()
                print(f"pictures: {i} of {len(jobs)} looked at, {len(made)} made anew ({total / 1e6:.0f} MB), "
                      f"{(said - started) / i * (len(jobs) - i):.0f} s left", flush=True)
    for name in made:
        replace(BUILD / "new" / f"{name}.blp", ADDON / "Tiles" / f"{name}.blp")
    # the open sea behind the textures, as a texture too, so the card gives it the same shade as theirs
    write(BUILD / "new" / "sea.blp", blp.encode(np.full((64, 64, 3), SEA, np.uint8), False))
    replace(BUILD / "new" / "sea.blp", ADDON / "Tiles" / "sea.blp")
    save("tiles", {"tiles": tiles, "whole": sorted(whole)})
    for level in sorted({int(n.split("/")[0]) for n in tiles}):
        sizes = [v[1] for n, v in tiles.items() if n.startswith(f"{level}/") and v[1]]
        print(f"  level {level}: {len(sizes)} textures, {sum(sizes) / 1e6:.1f} MB")
    print(f"  {time.time() - started:.0f} s in all, putting them in place included")
    print(f"  all: {sum(1 for v in tiles.values() if v[1])} textures, {sum(v[1] for v in tiles.values()) / 1e6:.1f} MB")


def sharp_places(level, names):
    """The textures of a level over some of the places SHARP lists, high ground above them included."""
    k, lean, rise = 2 ** (level - 8), math.cos(math.radians(35)), math.sin(math.radians(35))
    out = set()
    for m, north, south, west, east in (SHARP[n] for n in names):
        dx, dy = {0: (28, -14), 1: (-17, -5), 2991: (10, -10)}[m]
        x0, x1 = ((32 - y / YARDS + dx + 17) * 512 * k for y in (west, east))
        y0, y1 = (((32 - x / YARDS + dy + 6) * lean - h * rise / YARDS) * 512 * k for x, h in ((north, 300 if m != 1 else 1400), (south, 0)))
        out |= {(col, row) for col in range(int(x0 // INNER), int(x1 // INNER) + 1)
                for row in range(int(y0 // INNER), int(y1 // INNER) + 1)}
    return out


def open_city(job):
    """A city with its roof off, laid on the map, as textures on the levels' own grids: only where it differs."""
    folder, city = job
    viewer = Path(folder).parent
    whole = Image.open(viewer / city["file"]).convert("RGBA").convert("RGBa")       # (enlarged and shrunk by its own cover)
    levels, total = {}, 0
    for level in OPEN_LEVELS:
        k = 2.0 ** (level - 8)
        if k * 512 > city["px"]:
            continue
        size = round(city["w"] * k), round(city["h"] * k)
        at_x, at_y = round(city["x"] * k), round(city["y"] * k)
        art = np.asarray(whole.resize(size, Image.LANCZOS)).astype(np.float32)
        rows = {}
        for row in range((at_y - GUTTER) // INNER, (at_y + size[1] + GUTTER) // INNER + 1):
            for col in range((at_x - GUTTER) // INNER, (at_x + size[0] + GUTTER) // INNER + 1):
                x0, y0 = col * INNER - GUTTER, row * INNER - GUTTER
                l, t = max(at_x - x0, 0), max(at_y - y0, 0)
                r, b = min(at_x + size[0] - x0, SIZE), min(at_y + size[1] - y0, SIZE)
                if l >= r or t >= b:
                    continue
                part = art[t + y0 - at_y:b + y0 - at_y, l + x0 - at_x:r + x0 - at_x]
                if part[..., 3].max() < 1:
                    continue
                if level > 9:       # (the map's own pictures end at 9)
                    n = 2 ** (level - 9)
                    small = piece(folder, 9, x0 // n - 1, y0 // n - 1, SIZE // n + 3, SIZE // n + 3)
                    big = Image.fromarray(small).resize((SIZE + 3 * n, SIZE + 3 * n), Image.BICUBIC)
                    dx, dy = x0 - (x0 // n - 1) * n, y0 - (y0 // n - 1) * n
                    base = np.asarray(big)[dy:dy + SIZE, dx:dx + SIZE].astype(np.float32)
                else:
                    base = texture(folder, level, col, row).astype(np.float32)
                base[t:b, l:r] = part[..., :3] + base[t:b, l:r] * (1 - part[..., 3:] / 255)
                image = np.clip(base + 0.5, 0, 255).astype(np.uint8)
                total += write(ADDON / "Tiles" / "open" / city["name"] / str(level) / f"{col}_{row}.blp", blp.encode(image, False))
                rows.setdefault(row, []).append(col)
        levels[level] = rows
    return {"name": city["name"], "rooms": city["rooms"], "x": city["x"], "y": city["y"], "w": city["w"], "h": city["h"], "levels": levels}, total


def cities_of(viewer):
    """The cities that open, of the viewer's list. One in quarters (the relief's quarters.py) is a place for each, "stormwind-keep",
    with its outline (line), the city's name (of), and the name its lamps have on the website (rooms)."""
    out = []
    for c in json.loads((Path(viewer) / "cities.js").read_text().split("=", 1)[1].strip().rstrip(";")):
        if c["cut"]:
            continue
        for p in c.get("parts") or [None]:
            out.append(dict(c, of=c["name"], rooms=c["name"]) if p is None else dict(p, name=f'{c["name"]}-{p["name"]}', of=c["name"], rooms=f'{c["name"]} {p["name"]}', line=p["outline"], px=c["px"]))
    return out


def open_cities(folder):
    cities = cities_of(Path(folder).parent)
    shutil.rmtree(ADDON / "Tiles" / "open", ignore_errors=True)
    out = []
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for city, size in pool.map(open_city, [(folder, c) for c in cities]):
            out.append(city)
            print(f"open: {city['name']}, {size / 1e6:.1f} MB", flush=True)
    save("open", out)


def land(job):
    folder, level, col, row = job
    return (col, row) if any(file_bytes(folder, level, x, y) for x, y in files_of(col, row)) and not is_sea(
        texture(folder, level, col, row)) else None


def count(folder, level):
    """How many textures a whole level would take, and where they are (build/count<level>.json)."""
    k = 2 ** (8 - level)
    jobs = [(folder, level, col, row) for row in range(math.ceil(HEIGHT / k / INNER))
            for col in range(math.ceil(WIDTH / k / INNER))]
    found, said = [], time.time()
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        for i, at in enumerate(pool.map(land, jobs, chunksize=16), 1):
            if at:
                found.append(at)
            if time.time() - said > 20 or i == len(jobs):
                said = time.time()
                print(f"count: {i} of {len(jobs)}, {len(found)} with land", flush=True)
    save(f"count{level}", found)
    size = blp.HEADER + SIZE * SIZE // 2
    print(f"level {level}: {len(found)} textures of {size} bytes, {len(found) * size / 1e6:.0f} MB")


def tidy():
    """Takes away textures the table no longer lists."""
    tiles = built()[0]
    for path in (ADDON / "Tiles").glob("*/*.blp"):
        if not tiles.get(f"{path.parent.name}/{path.stem}", ("", 0))[1]:
            path.unlink()
            print(f"  took away {path.parent.name}/{path.name}, open sea now")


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


def triangles(path):
    """A model's corners and triangles, from wow.export's OBJ."""
    points, faces = [], []
    with open(path, encoding="utf8", errors="ignore") as f:
        for line in f:
            if line.startswith("v "):
                points.append([float(a) for a in line.split()[1:4]])
            elif line.startswith("f "):
                faces.append([int(a.split("/")[0]) - 1 for a in line.split()[1:4]])
    return np.array(points), np.array(faces)


def floors(exports):
    """The height of each city's floors on the height table's samples: of the surfaces one could stand on over a spot,
    the one nearest the height its streets lie at."""
    out = {}
    for city, (m, model, level, reach) in CITIES.items():
        folder = Path(exports) / "maps" / {0: "azeroth", 1: "kalimdor"}[m]
        place = None
        for lists in folder.glob("adt_*_ModelPlacementInformation.csv"):
            with open(lists, encoding="utf8") as f:
                for row in csv.DictReader(f, delimiter=";"):
                    if row["Type"] == "wmo" and model in row["ModelFile"]:
                        place = lists.parent / row["ModelFile"].replace("\\", "/"), row
            if place:
                break
        points, faces = triangles(place[0])
        px, py, pz, turn = (float(place[1][k]) for k in ("PositionX", "PositionY", "PositionZ", "RotationY"))
        a = math.radians(turn - 90)
        # in cells: four to a sample, columns east and rows south from the world's corner, as the table's are
        cell = YARDS / SAMPLES / 4
        u = (points[:, 0] * math.cos(a) + points[:, 2] * math.sin(a) + px) / cell
        v = (-points[:, 0] * math.sin(a) + points[:, 2] * math.cos(a) + pz) / cell
        z = points[:, 1] + py
        ax, ay, az = u[faces[:, 0]], v[faces[:, 0]], z[faces[:, 0]]
        e1 = np.stack([u[faces[:, 1]] - ax, v[faces[:, 1]] - ay, (z[faces[:, 1]] - az) / cell], -1)
        e2 = np.stack([u[faces[:, 2]] - ax, v[faces[:, 2]] - ay, (z[faces[:, 2]] - az) / cell], -1)
        n = np.cross(e1, e2)
        flat = -n[:, 2] > 0.7 * np.linalg.norm(n, axis=1)       # faces up, not too steep to stand on
        flat &= np.abs(z[faces].mean(1) - level) < reach
        lo_x, hi_x = np.ceil(u[faces].min(1)).astype(int), np.floor(u[faces].max(1)).astype(int)
        lo_y, hi_y = np.ceil(v[faces].min(1)).astype(int), np.floor(v[faces].max(1)).astype(int)
        flat &= (hi_x >= lo_x) & (hi_y >= lo_y)
        x0, y0 = lo_x[flat].min(), lo_y[flat].min()
        grid = np.full((hi_y[flat].max() - y0 + 1, hi_x[flat].max() - x0 + 1), np.nan)
        for i in np.nonzero(flat)[0]:
            gx, gy = np.meshgrid(np.arange(lo_x[i], hi_x[i] + 1), np.arange(lo_y[i], hi_y[i] + 1))
            d = e1[i, 0] * e2[i, 1] - e2[i, 0] * e1[i, 1]
            s = ((gx - ax[i]) * e2[i, 1] - (gy - ay[i]) * e2[i, 0]) / d
            t = ((gy - ay[i]) * e1[i, 0] - (gx - ax[i]) * e1[i, 1]) / d
            h = az[i] + (s * e1[i, 2] + t * e2[i, 2]) * cell
            old = grid[gy - y0, gx - x0]
            better = (s >= -1e-6) & (t >= -1e-6) & (s + t <= 1 + 1e-6) & ~(np.abs(old - level) <= np.abs(h - level))
            grid[gy - y0, gx - x0] = np.where(better, h, old)
        # each sample the middle one of the cells round it, then the walls between rooms from the samples beside them
        found = {}
        for j in range(math.floor(y0 / 4), math.ceil((y0 + grid.shape[0]) / 4) + 1):
            for i in range(math.floor(x0 / 4), math.ceil((x0 + grid.shape[1]) / 4) + 1):
                near = grid[max(j * 4 - 2 - y0, 0):max(j * 4 + 3 - y0, 0), max(i * 4 - 2 - x0, 0):max(i * 4 + 3 - x0, 0)]
                near = near[np.isfinite(near)]
                if near.size:
                    found[i, j] = float(np.median(near))
        for _ in range(2):
            beside = {}
            for (i, j) in found:
                for at in ((i - 1, j), (i + 1, j), (i, j - 1), (i, j + 1)):
                    if at not in found:
                        beside.setdefault(at, []).append(found[i, j])
            found.update({at: sum(h) / len(h) for at, h in beside.items()})
        out[city] = {"map": m, "samples": [[i, j, round(h, 1)] for (i, j), h in found.items()]}
        print(f"floors: {city}, {len(found)} samples, {min(found.values()):.0f} to {max(found.values()):.0f} yards", flush=True)
    save("floors", out)


def unpack_heights(text):
    digit = {c: i for i, c in enumerate(CHARS)}
    v = [digit[text[i]] * len(CHARS) + digit[text[i + 1]] for i in range(0, len(text), 2)]
    return np.array(v, float).reshape(SAMPLES + 1, SAMPLES + 1) * STEP + LOWEST


def lay_floors(tiles, city, sea):
    """The packed heights of a map's tiles with a city's floors in them."""
    laid = {}
    for i, j, h in city["samples"]:
        for col in {i // SAMPLES, (i - 1) // SAMPLES}:          # (a tile's first samples are its neighbour's last too)
            for row in {j // SAMPLES, (j - 1) // SAMPLES}:
                laid.setdefault((col, row), []).append((j - row * SAMPLES, i - col * SAMPLES, h))
    out = {}
    for (col, row), at in laid.items():
        name = f"{col}_{row}"
        s = unpack_heights(tiles[name]) if name in tiles else np.full((SAMPLES + 1,) * 2, float(sea))
        for r, c, h in at:
            s[r, c] = h
        out[name] = pack_heights(s)
    return {**tiles, **out}


def flights(source):
    """Every flight path's points: world x, y and height, in yards, for each map."""
    paths = {}
    with open(source, encoding="utf8") as f:
        for r in csv.DictReader(f):
            if int(r["ContinentID"]) in MAPS:
                paths.setdefault((int(r["ContinentID"]), int(r["PathID"])), []).append(
                    (int(r["NodeIndex"]), *(round(float(r[f"Loc_{i}"])) for i in range(3))))
    out = {}
    for (m, _), nodes in sorted(paths.items()):
        if len(nodes) > 1:
            out.setdefault(m, []).append(";".join("%d,%d,%d" % n[1:] for n in sorted(nodes)))
    save("flights", out)
    print("flights:", ", ".join(f"map {m} {len(v)} paths" for m, v in out.items()))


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
    (BUILD / f"{name}.new").write_text(json.dumps(data))
    replace(BUILD / f"{name}.new", BUILD / f"{name}.json")


def table():
    """Data.lua, in the form its header gives, from both steps' results."""
    tiles, whole = built()
    levels = {}
    for name, (_, size) in tiles.items():
        level, at = name.split("/")
        if size:
            levels.setdefault(int(level), []).append(tuple(map(int, at.split("_"))))
    high = json.loads((BUILD / "heights.json").read_text())
    made = hashlib.sha1((BUILD / "heights.json").read_bytes() + (
        (BUILD / "floors.json").read_bytes() if (BUILD / "floors.json").exists() else b"")).hexdigest()[:8]
    lines = ["-- Generated by scripts/build.py: do not edit, and do not commit. apps/addon/RoadToSixty/Relief.lua has the form.",
             "SmoothMapAssets = {",
             f'    format = {FORMAT}, made = "{made}",',
             f"    width = {WIDTH}, height = {HEIGHT}, size = {SIZE}, gutter = {GUTTER},",
             "    levels = {"]
    for level, found in sorted(levels.items()):
        rows = {}
        for col, row in found:
            rows.setdefault(row, set()).add(col)
        k = 2 ** (8 - level)
        cols = math.ceil(WIDTH / k / INNER)
        lines.append(f"        [{level}] = {{ part = {str(level not in whole).lower()}, rows = {{")
        for row, have in sorted(rows.items()):
            lines.append(f'            [{row}] = "{"".join("#" if c in have else "." for c in range(cols))}",')
        lines.append("        } },")
    lines += ["    },", "    cities = {"]
    for c in json.loads((BUILD / "open.json").read_text()) if (BUILD / "open.json").exists() else []:
        lines.append(f'        {{ name = "{c["name"]}", x = {c["x"]}, y = {c["y"]}, w = {c["w"]}, h = {c["h"]}, levels = {{')
        for level, rows in c["levels"].items():
            first = min(min(cols) for cols in rows.values())
            lines.append(f"            [{level}] = {{ col = {first}, rows = {{")
            for row, cols in rows.items():
                lines.append(f'                [{row}] = "{"".join("#" if n in cols else "." for n in range(first, max(cols) + 1))}",')
            lines.append("            } },")
        lines.append("        } },")
    lines += ["    },", f"    samples = {SAMPLES}, step = {STEP}, lowest = {LOWEST},", "    maps = {"]
    city = json.loads((BUILD / "floors.json").read_text()) if (BUILD / "floors.json").exists() else {}
    fly = json.loads((BUILD / "flights.json").read_text()) if (BUILD / "flights.json").exists() else {}
    for m, e in high.items():
        for c in city.values():
            if c["map"] == int(m):
                e["tiles"] = lay_floors(e["tiles"], c, e["sea"])
        lines.append(f'        [{m}] = {{ dx = {e["dx"]}, dy = {e["dy"]}, sea = {e["sea"]}, heights = {{')
        lines += [f'            ["{k}"] = "{v}",' for k, v in e["tiles"].items()]
        lines.append("        }, flights = {")
        lines += [f'            "{path}",' for path in fly.get(m, [])]
        lines.append("        } },")
    lines += ["    },", "}", ""]
    size = write(BUILD / "Data.new", "\n".join(lines).encode("ascii"))
    replace(BUILD / "Data.new", ADDON / "Data.lua")
    print(f"Data.lua: {size / 1e6:.1f} MB")


def levels_of(text):
    a, _, b = text.partition("-")
    return range(int(a), int(b or a) + 1)


def main():
    p = argparse.ArgumentParser(description="Builds SmoothMapAssets's pictures and table (see this file's header).")
    p.add_argument("sharp")
    p.add_argument("scripts")
    p.add_argument("cache")
    p.add_argument("steps", nargs="*")
    p.add_argument("--levels", type=levels_of, default=range(3, 10))
    p.add_argument("--mips", action="store_true")
    p.add_argument("--only", type=lambda v: v.split(","), default=[])
    p.add_argument("--exports")
    p.add_argument("--flights")
    p.add_argument("--count", action="store_true")
    p.add_argument("--again", action="store_true")
    a = p.parse_args()
    slow_down()
    if a.count:
        return count(a.sharp, 9)
    steps = a.steps or ["pictures"]
    if "tests" in steps:
        tests(a.sharp)
    if "heights" in steps:
        heights(a.scripts, a.cache)
    if "pictures" in steps:
        pictures(a.sharp, a.levels, a.mips, a.again, a.only)
    if "open" in steps:
        open_cities(a.sharp)
    if "floors" in steps:
        floors(a.exports)
    if "flights" in steps:
        flights(a.flights)
    if "places" in steps:
        places(a.scripts, a.cache)
    if a.steps != ["places"] and (BUILD / "tiles.json").exists() and (BUILD / "heights.json").exists():
        table()
        tidy()


if __name__ == "__main__":
    main()
