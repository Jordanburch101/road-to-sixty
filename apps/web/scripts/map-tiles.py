"""The game's files for the map's scripts: downloads from wago.tools, its
tables, and where the continents and zones lie (scripts/relief/ and
map-game.py use these). Run by itself it makes a flat ground from the game's
own minimap terrain, which no page shows now that they have the relief:

  python scripts/map-tiles.py <build> <cache folder>

Writes public/map/ground/<z>/<x>_<y>.webp, SIZE pixels square, and
public/map/world.json: the tiles there are, where each continent sits, and
the zones' names. public/map/ is not committed: the terrain is Blizzard's.
Needs Pillow and numpy.

The game draws its deep sea all but black, and the shallows a dark green.
Here the sea is found by its colour (Water below) and made see-through, for
a page's own sea to show, with its shallows in our own teal.

Every continent shares one grid of the game's own minimap tiles (533.33
yards): the game's tile col, row of continent c is the grid's x = col + dx,
y = row + dy, from CONTINENTS below, as the world map places them
(UiMapAssignment of map 947, to the nearest tile). Zephras Isle is on no
world map: it has the spot the addon gives it (Islands.lua). At the deepest
zoom a file is one game tile; each zoom above halves both sides.
"""
import csv
import io
import json
import shutil
import struct
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageFilter

BUILD, CACHE = sys.argv[1], Path(sys.argv[2])
OUT = Path(__file__).resolve().parent.parent / "public" / "map"
YARDS = 1600 / 3            # a tile
SIZE, DEPTH = 512, 7        # 2^7 = 128 game tiles a side hold the whole grid
PAUSE = 0.6                 # seconds after each download: wago.tools refuses a faster run
STRAY_ROWS = 9              # Kalimdor has nine tiles of nothing in its far corner, rows 0 to 2
# continent ID: world folder, continent uiMap, dx, dy
CONTINENTS = {
    1: ("kalimdor", 1414, -17, -5),
    0: ("azeroth", 1415, 28, -14),
    2991: ("2991", 2521, 0, 0),         # its dx, dy are found below (isle)
}
# A dungeon's own map, for a dungeon map drawn as the caves are (relief/city.py): RELIEF_INSTANCE=<id>:<folder>, e.g.
# 36:deadminesinstance. Only while it is set, so the scripts that go through every continent never meet it. It lies on
# no world map: its tiles are its own grid (dx, dy 0) and it has no uiMap.
if __import__("os").environ.get("RELIEF_INSTANCE"):
    _id, _folder = __import__("os").environ["RELIEF_INSTANCE"].split(":")
    CONTINENTS[int(_id)] = (_folder, 0, 0, 0)
ISLE = (0.48, 0.3)          # the middle of Zephras Isle's map on the world map, 0 to 1, as the addon's Islands.lua has it


def blp(path):
    """A BLP as an image, the uncompressed kind (encoding 3) too, which Pillow doesn't read."""
    data = Path(path).read_bytes()
    if data[:4] == b"BLP2" and data[8] == 3:
        size, at = struct.unpack_from("<2I", data, 12), struct.unpack_from("<I", data, 20)[0]
        return Image.frombytes("RGBA", size, data[at:at + size[0] * size[1] * 4], "raw", "BGRA")
    return Image.open(io.BytesIO(data))


def fetch(url, name):
    path = CACHE / name
    if path.exists():
        return path.read_bytes()
    req = urllib.request.Request(url, headers={"User-Agent": "RoadToSixty map tiles"})
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            part = path.with_suffix(".part")
            part.write_bytes(data)
            part.replace(path)
            time.sleep(PAUSE)
            return data
        except OSError as error:
            if attempt == 5:
                raise
            # Told to slow down (429): the wait it asks for, a minute if it doesn't say.
            asked = error.headers.get("Retry-After") if isinstance(error, urllib.error.HTTPError) and error.code == 429 else None
            busy = getattr(error, "code", None) == 429
            time.sleep(int(asked) + 1 if asked and asked.isdigit() else 60 if busy else 4 * (attempt + 1))


def casc(file_id):
    return fetch(f"https://wago.tools/api/casc/{file_id}?version={BUILD}", f"{BUILD}-{file_id}")


def table(name):
    data = fetch(f"https://wago.tools/db2/{name}/csv?build={BUILD}", f"{BUILD}-{name}.csv")
    return list(csv.DictReader(io.StringIO(data.decode("utf-8"))))


def world_tiles(folder):
    """The world's minimap tiles from its WDT's MAID chunk: (col, row) -> file ID (as apps/addon/scripts/minimap-tiles.py)."""
    found = json.loads(fetch(f"https://wago.tools/api/files?search=world/maps/{folder}/{folder}.wdt&version={BUILD}",
                             f"{BUILD}-{folder}-wdt.json"))
    data = casc(next(iter(found)))
    i, tiles = 0, {}
    while i + 8 <= len(data):
        tag, size = data[i:i + 4][::-1], struct.unpack_from("<I", data, i + 4)[0]
        if tag == b"MAID":
            for index in range(64 * 64):
                file_id = struct.unpack_from("<8I", data, i + 8 + index * 32)[7]
                row, col = divmod(index, 64)
                if file_id and row >= STRAY_ROWS:
                    tiles[col, row] = file_id
        i += 8 + size
    return tiles


def zones():
    """Each zone's name and middle in world yards, and how wide it is, for the labels."""
    maps = {m["ID"]: m for m in table("UiMap")}
    folders = {str(uimap): c for c, (_, uimap, _, _) in CONTINENTS.items()}
    out, seen = [], set()
    for a in table("UiMapAssignment"):
        m = maps.get(a["UiMapID"])
        if not m or a["UiMapID"] in seen or m["ParentUiMapID"] not in folders or m["Type"] != "3":
            continue
        c = folders[m["ParentUiMapID"]]
        if a["MapID"] != str(c) or a["OrderIndex"] != "0":
            continue
        seen.add(a["UiMapID"])
        north0, west0, north1, west1 = (float(a[f"Region_{i}"]) for i in (0, 1, 3, 4))
        out.append({"id": int(a["UiMapID"]), "name": m["Name_lang"], "c": c, "x": round((north0 + north1) / 2),
                    "y": round((west0 + west1) / 2), "w": round(abs(west1 - west0))})
    return out


def ramp(dx, dy):
    """A tile's fade to nothing towards a neighbour that isn't there, at its dx, dy side."""
    line = Image.new("L", (64, 1))
    line.putdata([round(255 * (3 * t * t - 2 * t ** 3)) for t in (i / 63 for i in range(64))])
    if dx and dy:   # a missing corner alone: fades by the distance from it
        mask = Image.new("L", (64, 64))
        near = [min(1, (a * a + b * b) ** 0.5 / 63) for b in range(64) for a in range(64)]
        mask.putdata([round(255 * (3 * t * t - 2 * t ** 3)) for t in near])
        mask = mask.transpose(Image.FLIP_LEFT_RIGHT) if dx > 0 else mask
        mask = mask.transpose(Image.FLIP_TOP_BOTTOM) if dy > 0 else mask
    else:
        mask = line.resize((64, 64))
        mask = mask.rotate({(-1, 0): 0, (1, 0): 180, (0, -1): 270, (0, 1): 90}[dx, dy])
    return mask.resize((SIZE, SIZE), Image.BICUBIC)


def place(c, col, row):
    _, _, dx, dy = CONTINENTS[c]
    return col + dx, row + dy


def on_world_map(u, v):
    """A place on the world map (947), 0 to 1 across and down, on the grid: by each continent's own yards, and across the
    sea between them by how far over it is."""
    spots = []
    for c in (1, 0):
        a = next(a for a in table("UiMapAssignment") if a["UiMapID"] == "947" and a["MapID"] == str(c))
        u0, v0, u1, v1 = (float(a[k]) for k in ("UiMin_0", "UiMin_1", "UiMax_0", "UiMax_1"))
        south, east, north, west = (float(a[f"Region_{i}"]) for i in (0, 1, 3, 4))
        spots.append(place(c, 32 - (west - (u - u0) / (u1 - u0) * (west - east)) / YARDS, 32 - (north - (v - v0) / (v1 - v0) * (north - south)) / YARDS))
    over = min(1, max(0, (u - 1 / 3) * 3))
    return [p + (q - p) * over for p, q in zip(*spots)]


def isle():
    """Puts Zephras Isle's own tiles on the grid, its map's middle at ISLE, to the nearest tile."""
    a = next(a for a in table("UiMapAssignment") if a["UiMapID"] == "2521" and a["OrderIndex"] == "0")
    north, west = (float(a["Region_0"]) + float(a["Region_3"])) / 2, (float(a["Region_1"]) + float(a["Region_4"])) / 2
    x, y = on_world_map(*ISLE)
    folder, uimap, _, _ = CONTINENTS[2991]
    CONTINENTS[2991] = (folder, uimap, round(x - (32 - west / YARDS)), round(y - (32 - north / YARDS)))


def terrain():
    """Grid place -> how to open its tile, all downloaded first."""
    ids = {place(c, *at): file_id for c, (folder, *_) in CONTINENTS.items() for at, file_id in world_tiles(folder).items()}
    done = 0
    with ThreadPoolExecutor(2) as pool:
        for _ in pool.map(casc, ids.values()):
            done += 1
            if done % 100 == 0:
                print(f"downloaded {done} of {len(ids)}", flush=True)
    return {at: (lambda f=file_id: Image.open(io.BytesIO(casc(f))).convert("RGB")) for at, file_id in ids.items()}


def smooth(value, low, high):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def spread(seed, allowed, steps):
    """Grows seed through allowed, a pixel a step to each side, until it stops or steps run out."""
    for step in range(steps):
        out = seed.copy()
        out[1:] |= seed[:-1]
        out[:-1] |= seed[1:]
        out[:, 1:] |= seed[:, :-1]
        out[:, :-1] |= seed[:, 1:]
        out &= allowed
        if step % 50 == 0 and (out == seed).all():
            break
        seed = out
    return seed


class Water:
    """Where the sea is, from the whole world at PX pixels a tile. The deep is what is all but black and joined to the
    edge of the world; the shallows are the dark greens beside it, SHALLOWS pixels out at most, as a dark wood by the
    shore has the same colour. The black that is not joined to it is lakes."""
    PX, SHALLOWS = 64, 40
    DEEP, TEAL, LAKE = (13, 66, 84), (84, 158, 154), (15, 52, 70)

    def __init__(self, grid):
        px, xs, ys = self.PX, [x for x, _ in grid], [y for _, y in grid]
        self.x0, self.y0 = min(xs) - 1, min(ys) - 1
        size = (max(xs) + 2 - self.x0) * px, (max(ys) + 2 - self.y0) * px
        world = Image.new("RGB", size)
        for (x, y), tile in grid.items():
            world.paste(tile().resize((px, px), Image.BOX), ((x - self.x0) * px, (y - self.y0) * px))
        dark = np.asarray(world.filter(ImageFilter.GaussianBlur(1.2))).max(2) < 24
        edge = np.zeros_like(dark)
        edge[0] = edge[-1] = edge[:, 0] = edge[:, -1] = True
        deep = spread(edge, dark, 6000)
        r, g, b = np.moveaxis(np.asarray(world.filter(ImageFilter.GaussianBlur(2))).astype(np.float32), 2, 0)
        green = (np.maximum(np.maximum(r, g), b) < 92) & (g > r * 1.18) & (np.maximum(g, b) >= r + 4)
        sea = spread(deep, deep | green, self.SHALLOWS)
        picture = lambda mask, blur: Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur))
        self.sea, self.shore, self.lake = picture(sea, 1.4), picture(~sea, 15), picture(dark & ~deep, 2)
        self.land = picture(~sea, 1.4)

    def part(self, layer, x, y):
        """A tile's own part of a layer, 0 to 1 and SIZE across, its edges smooth into its neighbours'."""
        px, left, top = self.PX, (x - self.x0) * self.PX, (y - self.y0) * self.PX
        near = layer.crop((left - 2, top - 2, left + px + 2, top + px + 2))
        scale = SIZE / px
        big = near.resize((round((px + 4) * scale),) * 2, Image.BICUBIC)
        cut = round(2 * scale)
        return np.asarray(big.crop((cut, cut, cut + SIZE, cut + SIZE))).astype(np.float32)[..., None] / 255

    def paint(self, image, x, y):
        """A tile with its sea see-through. The deeper, the more of the page's own shows; the shore has a glow."""
        pixels = np.asarray(image).astype(np.float32)
        sea, shore, lake = (self.part(layer, x, y) for layer in (self.sea, self.shore, self.lake))
        light = pixels.max(2, keepdims=True)
        shallow = smooth(light, 12, 88)
        water = np.array(self.DEEP) + (np.array(self.TEAL) - np.array(self.DEEP)) * np.clip(shallow * 0.8 + shore * 0.35, 0, 1)
        water_alpha = np.clip(shallow * 0.75 + smooth(shore, 0.02, 0.75) * 0.85, 0, 1)
        land = pixels + (np.array(self.LAKE) - pixels) * lake * (1 - smooth(light, 20, 60)) * 0.85
        alpha = (1 - sea) + sea * water_alpha
        colour = (land * (1 - sea) + water * sea * water_alpha) / np.maximum(alpha, 1e-3)
        return Image.fromarray(np.concatenate([np.clip(colour, 0, 255), alpha * 255], 2).round().astype(np.uint8), "RGBA")


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    shutil.rmtree(OUT / "ground", ignore_errors=True)
    isle()
    grid = terrain()
    print(f"{len(grid)} tiles of the game's", flush=True)
    water = Water(grid)
    # The whole land as a mask, for the sea's light to be cut by, and where it lies on the grid.
    shape = water.land.resize((water.land.width // 4, water.land.height // 4), Image.LANCZOS)
    mask = Image.new("RGBA", shape.size)
    mask.putalpha(shape)
    mask.save(OUT / "land.webp", "WEBP", quality=80)
    land = [water.x0, water.y0, water.x0 + water.land.width // water.PX, water.y0 + water.land.height // water.PX]

    def save(z, x, y, image):
        path = OUT / "ground" / str(z) / f"{x}_{y}.webp"
        path.parent.mkdir(parents=True, exist_ok=True)
        image.save(path, "WEBP", quality=80, method=4)

    # The continents end in straight lines out at sea: their outer tiles fade into the page's.
    sides = {(dx, dy): ramp(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy}
    levels, level = {}, {}
    for (x, y), tile in grid.items():
        image = tile()
        if image.width != SIZE:
            image = image.resize((SIZE, SIZE), Image.LANCZOS)
        image = water.paint(image, x, y)
        if image.getchannel("A").getextrema()[1] < 8:
            continue        # open sea, which the page has of its own
        gone = [side for (dx, dy), side in sides.items() if (x + dx, y + dy) not in grid
                and (not (dx and dy) or ((x + dx, y) in grid and (x, y + dy) in grid))]
        if gone:
            mask = gone[0]
            for side in gone[1:]:
                mask = ImageChops.multiply(mask, side)
            image.putalpha(ImageChops.multiply(image.getchannel("A"), mask))
        save(DEPTH, x, y, image)
        level[x, y] = image.resize((SIZE // 2, SIZE // 2), Image.LANCZOS)
    levels[DEPTH] = sorted(level)
    print(f"zoom {DEPTH}: {len(level)} tiles", flush=True)
    for z in range(DEPTH - 1, -1, -1):
        up = {}
        for (x, y), quarter in level.items():
            # See-through where there is no ground, so the page's sea shows.
            image = up.setdefault((x // 2, y // 2), Image.new("RGBA", (SIZE, SIZE)))
            image.paste(quarter.convert("RGBA"), (x % 2 * SIZE // 2, y % 2 * SIZE // 2))
        level = {}
        for (x, y), image in up.items():
            save(z, x, y, image)
            level[x, y] = image.resize((SIZE // 2, SIZE // 2), Image.LANCZOS)
        levels[z] = sorted(level)
        print(f"zoom {z}: {len(level)} tiles", flush=True)

    (OUT / "world.json").write_text(json.dumps({
        "build": BUILD, "size": SIZE, "depth": DEPTH, "land": land,
        "continents": {c: {"dx": dx, "dy": dy} for c, (_, _, dx, dy) in CONTINENTS.items()},
        "zones": zones(),
        "tiles": {z: [f"{x}_{y}" for x, y in keys] for z, keys in levels.items()},
    }, separators=(",", ":")), encoding="utf-8")
    size = sum(p.stat().st_size for p in (OUT / "ground").rglob("*.webp"))
    print(f"done: {size / 1e6:.0f} MB", flush=True)


if __name__ == "__main__":
    main()
