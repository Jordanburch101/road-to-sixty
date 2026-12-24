"""What makes the map live, for Smooth Map: water, mist and the night's lights, as textures beside the map's own.

  python scripts/living.py <live folder> [waves] [water] [mist] [night]

<live folder> is the website's (apps/web/public/map/relief-live), whose data this is made from. An addon can't have shaders,
so each part is baked and then moved, blended and masked by the game:
  waves  Living/waves/<n>.blp: a square of sea that repeats without a seam, in FRAMES pictures that go round. White where it
         is lighter than the map's water and dark blue where darker, by how much in the cover.
  water  Living/water/<level>/<col>_<row>.blp: where the water is, as cover, on the levels' own grids: none at the shore, all of
         it a few yards out, so its soft edge never shows.
  mist   Living/mist/<mist, ash, haze>.blp: how thick each lies, over the whole picture; and cloud1 and cloud2, which repeat
  night  Living/night/<level>/<col>_<row>.blp, and Living/night/open/<city>/...: the land as its lamps, fires and lava light it,
         black where none does, to add to the darkened map. Made from the map's own textures, so build.py comes first.
and writes Living.lua, the table of what there is. Lights, mist and water are all on the picture's own grid already."""
import json
import math
import os
import shutil
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blp
from build import ADDON, BUILD, GUTTER, HEIGHT, INNER, SIZE, WIDTH, WORKERS, replace, save, slow_down, write

LIVING = ADDON / "Living"
FRAMES, WAVE = 48, 256
WATER_LEVELS = (4, 6)               # 6 is as fine as the water's own map (128 px a game tile)
NIGHT_LEVELS = (4, 5, 6, 7, 8)
YARD = 512 * 3 / 1600               # picture units
SKY = np.float32([0.34, 0.43, 0.68])            # the darkest the map gets (Sky.lua): lit ground is never brighter than by day
KINDS = {       # colour, the flame's size in yards (packages/map's night.ts)
    "fire": ((1, 0.56, 0.22), 4.5), "torch": ((1, 0.6, 0.27), 2.6), "lamp": ((1, 0.74, 0.42), 2.4), "moon": ((0.66, 0.8, 1), 2.6),
    "blue": ((0.36, 0.62, 1), 2.8), "green": ((0.5, 1, 0.32), 2.8), "purple": ((0.72, 0.4, 1), 3.2), "wisp": ((0.66, 0.92, 1), 1.6),
}


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cover(alpha, rgb=(255, 255, 255)):
    out = np.empty(alpha.shape + (4,), np.uint8)
    out[..., :3] = rgb
    out[..., 3] = np.clip(np.rint(alpha * 255), 0, 255)
    return out


# Waves ----------------------------------------------------------------------------------------------------------------

def waves():
    """Wave trains that each go a whole number of times across the square and round the loop, so neither has a seam."""
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:WAVE, 0:WAVE] / WAVE * 2 * math.pi
    trains = []
    while len(trains) < 46:
        kx, ky = rng.integers(-14, 15, 2)
        k = math.hypot(kx, ky)
        if not 2 <= k <= 14:
            continue
        with_wind = (kx * 0.8 + ky * 0.6) / k             # before a north-west wind
        if with_wind < 0.1 or rng.random() > with_wind:
            continue
        trains.append((kx, ky, k ** -1.15 * (0.4 + 0.6 * with_wind), max(1, round(1.05 * math.sqrt(k))), rng.random() * 2 * math.pi))
    size = 0
    for n in range(FRAMES):
        t, h = n / FRAMES * 2 * math.pi, np.zeros((WAVE, WAVE))
        dx, dy = np.zeros_like(h), np.zeros_like(h)
        for kx, ky, a, turns, at in trains:               # drawn together towards the crests, as water is
            q = kx * x + ky * y - turns * t + at
            dx += kx / math.hypot(kx, ky) * a * np.sin(q)
            dy += ky / math.hypot(kx, ky) * a * np.sin(q)
        for kx, ky, a, turns, at in trains:
            q = kx * (x + dx * 0.05) + ky * (y + dy * 0.05) - turns * t + at
            h += a * math.hypot(kx, ky) ** 0.45 * (np.cos(q) - 0.6 * np.sin(q))       # its height, and the side that faces the light
        h /= 1.9
        light, dark = smooth(0.35, 2.3, h), smooth(0.2, 2.2, -h)
        rgb = np.where((h > 0)[..., None], np.float32([206, 230, 238]), np.float32([4, 20, 38]))
        image = np.dstack([rgb, 255 * np.maximum(light * 0.75, dark * 0.6)])
        size += write(LIVING / "waves" / f"{n}.blp", blp.encode_cover(np.clip(np.rint(image), 0, 255).astype(np.uint8)))
    print(f"waves: {FRAMES} frames, {size / 1e6:.1f} MB")


# Water ----------------------------------------------------------------------------------------------------------------

def water_piece(folder, level, x0, y0, n):
    """How many yards inside the water each pixel of a level lies; under 0 on land, and in lava and slime."""
    out = np.full((n, n), 16.0, np.float32)             # (past the maps of it, open sea)
    for ty in range(y0 // 256, (y0 + n - 1) // 256 + 1):
        for tx in range(x0 // 256, (x0 + n - 1) // 256 + 1):
            path = Path(folder) / "water" / str(level) / f"{tx}_{ty}.webp"
            if tx < 0 or ty < 0 or not path.exists():
                continue
            im = np.asarray(Image.open(path).convert("RGB")).astype(np.int16)
            kind = im[..., 2] // 32
            inside = np.where((kind == 1) | (kind == 2) | (kind == 6), (im[..., 0] - 128) / 8, -16)
            ax, ay = tx * 256 - x0, ty * 256 - y0
            l, t, r, b = max(ax, 0), max(ay, 0), min(ax + im.shape[1], n), min(ay + im.shape[0], n)
            out[t:b, l:r] = inside[t - ay:b - ay, l - ax:r - ax]
    return out


def water_one(job):
    folder, level, col, row = job
    inside = water_piece(folder, level, col * INNER - GUTTER, row * INNER - GUTTER, SIZE)
    a = smooth(-0.5, 5, inside)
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


# Mist -----------------------------------------------------------------------------------------------------------------

def mist(folder):
    lies = Image.open(Path(folder) / "mists.webp").convert("RGB")
    size = 0
    for i, name in enumerate(("mist", "ash", "haze")):
        k = np.asarray(lies.getchannel(i).resize((2048, 1024), Image.BICUBIC).filter(ImageFilter.GaussianBlur(3))).astype(np.float32) / 255
        k = np.where(k < 0.05, 0, k)                    # (a trace of it is none: over the open sea it was a pattern)
        size += write(LIVING / "mist" / f"{name}.blp", blp.encode_cover(cover(smooth(0.04, 0.75, k))))
    drift = np.asarray(Image.open(Path(folder) / "drift.webp").convert("RGB")).astype(np.float32) / 255

    def billows(fine, low, high):
        """The site's drifting noise, bent and laid over itself, still without a seam: whole turns of it only."""
        n = 512
        y, x = np.mgrid[0:n, 0:n] / n

        def at(u, v, c=0):
            u, v = (u % 1) * 256, (v % 1) * 256
            i, j = u.astype(int), v.astype(int)
            fu, fv = u - i, v - j
            d = drift[..., c]
            return (d[j % 256, i % 256] * (1 - fu) + d[j % 256, (i + 1) % 256] * fu) * (1 - fv) + (d[(j + 1) % 256, i % 256] * (1 - fu) + d[(j + 1) % 256, (i + 1) % 256] * fu) * fv
        bend = at(x, y, 1) - 0.5, at(x + 0.6, y + 0.4, 1) - 0.5
        banks = at(x + bend[0] * 0.12, y + bend[1] * 0.12)
        wisps = at(2 * x + bend[0] * 0.3 + 0.37, 3 * y + bend[1] * 0.3 + 0.37)
        v = banks * (1 - fine) + wisps * fine
        lit = np.clip((v - np.roll(v, (14, 14), (0, 1))) * 2.2, -1, 1) * 22
        rgb = np.clip(np.float32([214, 224, 232]) + lit[..., None], 0, 255)
        return np.dstack([rgb, 255 * smooth(low, high, v)]).astype(np.uint8)
    size += write(LIVING / "mist" / "cloud1.blp", blp.encode_cover(billows(0.35, 0.28, 0.85)))
    size += write(LIVING / "mist" / "cloud2.blp", blp.encode_cover(billows(0.5, 0.42, 0.95)))
    print(f"mist: {size / 1e6:.1f} MB")


# Night ----------------------------------------------------------------------------------------------------------------

def lights_of(folder):
    """[x, y (picture units), reach (yards), strength, red, green, blue, flame (yards)] of every light that stands, and
    those a city has once it is open. What stands over an open city goes out as it opens (gone)."""
    data = json.loads((Path(folder) / "lights.json").read_text())

    def rows(of):
        return np.float32([[x * 512, y * 512, reach, strength, *KINDS[kind][0], KINDS[kind][1]]
                           for kind, x, y, reach, strength in of if kind in KINDS]).reshape(-1, 8)
    stands = [(kind, *one) for kind in KINDS for one in data.get(kind, [])]
    gone = [one for of in data["gone"].values() for one in of]
    return rows(stands + gone), {city: rows(of) for city, of in data["inside"].items()}, rows(stands)


def shine_piece(folder, x0, y0, n, k):
    """The light lava and fel throw (glow.webp, 32 px a game tile), for n x n pixels of k picture units each."""
    im = Image.open(Path(folder) / "water" / "glow.webp").convert("RGB")
    s = 16 / k
    part = im.transform((n, n), Image.AFFINE, (1 / s, 0, x0 / s, 0, 1 / s, y0 / s), Image.BILINEAR)
    m = (np.asarray(part).astype(np.float32) / 255) ** 2
    return m[..., :1] * np.float32([2.6, 1, 0.34]) + m[..., 1:2] * np.float32([0.5, 1.7, 0.3]) + m[..., 2:] * np.float32([0.4, 1.5, 0.4])


def lit(folder, lights, level, col, row, ground):
    """The ground's own colour under the light that falls on it, and the flames, to add to it by night."""
    k = 2.0 ** (8 - level)
    x0, y0 = col * INNER - GUTTER, row * INNER - GUTTER
    light, flames = shine_piece(folder, x0, y0, SIZE, k), np.zeros((SIZE, SIZE, 3), np.float32)
    x, y = lights[:, 0] / k - x0, lights[:, 1] / k - y0
    reach = lights[:, 2] * 1.4 * YARD / k
    near = (x > -reach - 9) & (x < SIZE + reach + 9) & (y > -reach - 9) & (y < SIZE + reach + 9)
    for px, py, r, (_, _, _, strength, *colour, flame) in zip(x[near], y[near], reach[near], lights[near]):
        colour = np.float32(colour) * strength
        for size, tall, on in ((r, 0.84, light), (flame * YARD / k, 1.0, flames)):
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
            else:
                on[t:b, l:rr] += colour * (d * d * 0.22 + d ** 6 * 0.45) / grown ** 0.62
    light = np.minimum(light * 2.2, 1 - SKY * 0.7)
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
    lights = read("night")
    lines += ["    },", "    night = {"] + grids(lights.get("", {}), "        ") + ["    },", "    open = {"]
    for city, levels in lights.items():
        if city:
            lines += [f"        {city} = {{"] + grids(levels, "            ") + ["        },"]
    lines += ["    },", "}", ""]
    write(BUILD / "Living.new", "\n".join(lines).encode("ascii"))
    replace(BUILD / "Living.new", ADDON / "Living.lua")


if __name__ == "__main__":
    slow_down()
    source, steps = sys.argv[1], sys.argv[2:] or ["waves", "water", "mist", "night"]
    for step in steps:
        started = time.time()
        {"waves": waves, "water": lambda: water(source), "mist": lambda: mist(source), "night": lambda: night(source)}[step]()
        print(f"  {step}: {time.time() - started:.0f} s", flush=True)
    table()
