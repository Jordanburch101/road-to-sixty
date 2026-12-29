"""The places that open on Smooth Map: every mine and cave under the land, cut open, and for these and the cities how a
light runs through them as they open, and where one stands when one is in them.

  python scripts/places.py <sharp folder> <live folder> <pits> <exports> [WMOAreaTable.csv]

  <sharp folder>  the finished relief pyramid, as build.py has it; cities.js lies beside it
  <live folder>   the website's (relief-live): caves.json, cities-2.json, ways-2.json and floors.bin
  <pits>          the caves as rendered (apps/web/scripts/relief/cavelay.py's WORK): cave-<uid>/over_plain.png and rooms.png
  <exports>       wow.export's folder, for which parts of a cave the game takes for indoors

It makes Places/caves_<n>.blp: sheets of caves, each laid on the land round it, so DXT1 will do (at the pits' own detail: twice
the land's sharpest, four times for the one-room dens). They have mipmaps, as a cave is one picture for every zoom.
Places/light/<place>.blp: ACROSS by DOWN pictures of the place's box, each with GUTTER px round it. The first STEPS are how far the light
has come as it opens, in the cover, and in the colours the warm light that goes ahead of it, to be added. The last of those is all of the
place, and so its shape. The one after them (ROOMS) has its rooms alone, which by night stay as light as by day.
And Places.lua, the table; its form is in Smooth Map's Places.lua. Five minutes, or half a one where no
cave has changed."""
import csv
import gzip
import hashlib
import heapq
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
from build import ADDON, BUILD, CHARS, WORKERS, cities_of, piece, replace, slow_down, write

Image.MAX_IMAGE_PIXELS = None
OUT = ADDON / "Places"
SHEET, PAD = 2048, 8            # a sheet's side, and px of land round each cave, which the smaller mipmaps run into
STEPS, ROOMS, GUTTER = 30, 30, 2        # (pictures are counted from 0)
ACROSS, DOWN = 8, 4             # pictures on a sheet
# How wide the light's edge is, and the warm light before and behind its front, in the time it takes to go through a place (it goes REACH
# in all). One step fades into the next, which looks like one light moving only while its edge is several steps wide: at one
# step's width it came by jerks, as Jordan saw in game.
REACH, EDGE, FRONT, TRAIL = 1.62, 0.22, 0.08, 0.18
FINE = 45                       # from how many picture units on a place has pictures of 128 px, not 64
SIDE, ROCK = 200, 2.6           # the light's way is found on so many cells; how much slower it goes in rock (reveal.ts)
WARM = np.float32([255, 158, 66])
YARDS, CELLS = 1600 / 3, 128    # floors.bin's cells to a game tile
COS, SIN = math.cos(math.radians(35)), math.sin(math.radians(35))
TOWNS = {"stormwind": 1453, "ironhill": 1455, "underpit": 1458, "darnassus": 1457, "thunderbluff": 1456}        # the map the game shows in each
OUTDOORS = {"dalaran", "blackrock", "gnomepit"}         # where the game doesn't take one for indoors
UNDER = {"blackrock", "gnomepit"}                        # and the ones that lie wholly under the land, so that by its shape one on the hill would be in it
GRID = 48


def fine(w, h):
    return 64 if max(w, h) < FINE else 128


def smooth(v):
    v = np.clip(v, 0, 1)
    return v * v * (3 - 2 * v)


def resized(a, size):
    return np.asarray(Image.fromarray(a.astype(np.float32)).resize(size, Image.BILINEAR))


def way(room, gates):
    """When the light comes to each cell, 0 to about 1 (packages/map's reveal.ts, wayThrough): along the rooms, not through
    their walls. It goes in at every gate at once: there one doesn't know by which somebody came."""
    h, w = room.shape
    ys, xs = np.nonzero(room)
    far = np.full(h * w, 1 << 30)
    starts = set()
    for gx, gy in gates or [(0.5, 0.5)]:
        if len(xs):
            i = np.argmin(np.hypot(xs - gx * (w - 1), ys - gy * (h - 1)))
            starts.add(int(ys[i]) * w + int(xs[i]))
        else:
            starts.add(h // 2 * w + w // 2)
    heap = [(0, i) for i in starts]
    far[list(starts)] = 0
    cost, flat = np.where(room, 1, ROCK).ravel().tolist(), far.tolist()
    ways = [(u, v, 14 if u and v else 10) for u in (-1, 0, 1) for v in (-1, 0, 1) if u or v]
    while heap:
        d, i = heapq.heappop(heap)
        if flat[i] < d:
            continue
        x, y = i % w, i // w
        for u, v, long in ways:
            if 0 <= x + u < w and 0 <= y + v < h:
                n = (y + v) * w + x + u
                to = d + long * cost[n]
                if to < flat[n]:
                    flat[n] = to
                    heapq.heappush(heap, (to, n))
    far = np.float32(flat).reshape(h, w)
    most = far[room].max() if room.any() else far.max()
    rough = np.random.default_rng(1).random((h, w)) - 0.5
    return np.minimum(1.25, far / max(most, 1)) + rough * 0.015


def light(name, shape, room, gates, cell):
    """The sheet of a place: shape and room are its cover and its rooms, 0 to 1, over its box."""
    h, w = shape.shape
    k = SIDE / max(w, h)
    grid = max(8, round(w * k)), max(8, round(h * k))
    if room is None:            # (nothing known of its rooms: from its middle to all sides)
        when = way(np.ones(grid[::-1], bool), None)
    else:
        when = way(resized(room, grid) > 0.45, gates)
    inner = cell - 2 * GUTTER
    fit = lambda a: np.pad(resized(a, (inner, inner)), GUTTER, mode="edge")
    when, cover = fit(when), fit(shape)
    # (its box ends there: nothing of it may reach the picture beside it)
    cover[0], cover[-1], cover[:, 0], cover[:, -1] = 0, 0, 0, 0
    sheet = np.zeros((cell * DOWN, cell * ACROSS, 4), np.float32)
    for n in range(STEPS + 1):
        y, x = n // ACROSS * cell, n % ACROSS * cell
        at = sheet[y:y + cell, x:x + cell]
        if n == ROOMS:
            at[..., 3] = 255 * (fit(room) if room is not None else 0)
            continue
        p = (n + 1) / STEPS
        past = -0.12 + p * REACH - when
        at[..., 3] = 255 * cover * (1 if p == 1 else smooth(past / EDGE))
        glow = np.exp(-((past - 0.1) / np.where(past < 0.1, FRONT, TRAIL)) ** 2) * min(1, (1 - p) * 4)
        at[..., :3] = WARM * (glow * 0.63)[..., None]
    return write(OUT / "light" / f"{name}.blp", blp.encode_cover(np.clip(np.rint(sheet), 0, 255).astype(np.uint8)))


def cave(job):
    """One cave: its picture on the land, its light, and the row of its box."""
    sharp, pits, row, gates, px = job
    file, name, *_ = row
    uid = file.split("-")[0]
    d = Path(pits) / f"cave-{uid}"
    im, room = Image.open(d / "over_plain.png").convert("RGBA"), Image.open(d / "rooms.png").convert("L")
    x, y = json.loads((d / "over_plain.json").read_text())
    x0, y0, x1, y1 = im.getchannel("A").point(lambda v: 255 if v > 6 else 0).getbbox()
    k = 512 / px                # picture units a pixel
    x, y = x + x0 * k, y + y0 * k
    im, room = im.crop((x0, y0, x1, y1)), room.crop((x0, y0, x1, y1))
    w, h = im.width * k, im.height * k
    most = SHEET - 2 * PAD
    if max(im.size) > most:
        by = most / max(im.size)
        size = round(im.width * by), round(im.height * by)
        im, room = im.convert("RGBa").resize(size, Image.LANCZOS).convert("RGBA"), room.resize(size, Image.LANCZOS)
    # the land under it and PAD px round it, from its sharpest pictures (two pixels a unit)
    kx, ky = w / im.width, h / im.height
    left, top, right, low = (x - PAD * kx) * 2, (y - PAD * ky) * 2, (x + w + PAD * kx) * 2, (y + h + PAD * ky) * 2
    l, t = math.floor(left) - 2, math.floor(top) - 2
    land = Image.fromarray(piece(sharp, 9, l, t, math.ceil(right) + 2 - l, math.ceil(low) + 2 - t))
    land = land.resize((im.width + 2 * PAD, im.height + 2 * PAD), Image.BICUBIC, (left - l, top - t, right - l, low - t)).convert("RGBA")
    land.alpha_composite(im, (PAD, PAD))
    a = np.asarray(im.getchannel("A")).astype(np.float32) / 255
    r = np.asarray(room).astype(np.float32) / 255
    # (not the faint shade round its edge: the low sun lies on the land beside it, but not on this, and it would show as a line)
    size = light(uid, np.clip((a - 0.2) / 0.6, 0, 1), r, gates, fine(w, h))
    small = room.resize((max(1, round(w)), max(1, round(h))), Image.BOX)          # one pixel a unit, for which floors are its own
    return dict(id=uid, name=name, x=round(x, 1), y=round(y, 1), w=round(w, 1), h=round(h, 1)), np.asarray(land.convert("RGB")), np.asarray(small), size


def city(job):
    sharp, live, c, own = job
    a = Image.open(Path(sharp).parent / c["file"]).convert("RGBA").getchannel("A").resize((512, 512), Image.BOX)
    room = None
    if "way" in own:
        room = Image.open(Path(live) / own["way"]).convert("RGBA").getchannel("A").resize((512, 512), Image.BILINEAR)
    k = max(c["w"], c["h"]) / 512
    true = max(1, round(c["w"] / k)), max(1, round(c["h"] / k))
    f = lambda im: np.asarray(im.resize(true, Image.BILINEAR)).astype(np.float32) / 255
    # (its own cover is cut finer than this sheet can: Living/cover, laid on as well)
    size = light(c["name"], np.ones(true[::-1], np.float32), f(room) if room else None, own.get("in"), 128)
    grid = np.asarray(a.resize((GRID, GRID), Image.BOX)) > 110
    # (those that lie under the land by their rooms, or by their shape where those aren't known)
    under = (room or a).resize((max(1, round(c["w"])), max(1, round(c["h"]))), Image.BOX)
    return dict(id=c["name"], name="", city=True, of=c["of"], line=c.get("line"), x=c["x"], y=c["y"], w=c["w"], h=c["h"]), ["".join("#" if v else "." for v in r) for r in grid], np.asarray(under), size


def pack(pictures):
    """Where each lies on the sheets: shelves, the tallest first, each on the first shelf of any sheet with room for it.
    [(sheet, x, y), ...] by the pictures' order, and how many sheets."""
    at, shelves, filled = {}, [], []                    # shelves: [sheet, y, height, how far it is full]; filled: how far each sheet is
    for i in sorted(range(len(pictures)), key=lambda i: -pictures[i].shape[0]):
        h, w = (-(-v // 4) * 4 for v in pictures[i].shape[:2])            # (on DXT's own blocks)
        shelf = next((s for s in shelves if s[2] >= h and s[3] + w <= SHEET), None)
        if not shelf:
            n = next((n for n, y in enumerate(filled) if y + h <= SHEET), len(filled))
            if n == len(filled):
                filled.append(0)
            shelf = [n, filled[n], h, 0]
            shelves.append(shelf)
            filled[n] += h
        at[i] = shelf[0], shelf[3], shelf[1]
        shelf[3] += w
    return at, len(filled)


def sheet_one(job):
    n, parts, had = job
    out = np.zeros((SHEET, SHEET, 3), np.uint8)
    out[:] = 60
    for x, y, art in parts:
        h, w = art.shape[:2]
        h_, w_ = min(SHEET - y, -(-h // 4) * 4), min(SHEET - x, -(-w // 4) * 4)
        out[y:y + h_, x:x + w_] = np.pad(art, ((0, h_ - h), (0, w_ - w), (0, 0)), mode="edge")
    # (packed again only where it changed: that takes most of the time)
    key, path = hashlib.sha1(out.tobytes()).hexdigest()[:16], OUT / f"caves_{n}.blp"
    if key != had or not path.exists():
        write(path, blp.encode(out, True))
    return path.stat().st_size, key


def floors(live):
    """Every floor under the land: its cell's column and row, its height, and where it is on the picture."""
    raw = (Path(live) / "floors.bin").read_bytes()
    raw = gzip.decompress(raw) if raw[:2] == b"\x1f\x8b" else raw
    wide = json.loads((Path(live) / "floors.json").read_text())["width"]
    n = int(np.frombuffer(raw, np.uint32, 1)[0])
    at, z = np.frombuffer(raw, np.uint32, n, 4), np.frombuffer(raw, np.int16, n, 4 + 4 * n) / 2
    col, row = (at % wide).astype(int), (at // wide).astype(int)
    return col, row, z, (col + 0.5) / CELLS * 512, (row + 0.5) / CELLS * 512 * COS - z * SIN * 512 / YARDS


def own(place, small, F):
    """A place's floors as text: its corner, cells across and down, lowest height, and three characters for each floor: how many cells
    on from the last (the last character: that many, and no floor), and its height in half yards."""
    col, row, z, x, y = F
    near = np.flatnonzero((x > place["x"] - 2) & (x < place["x"] + place["w"] + 2) & (y > place["y"] - 2) & (y < place["y"] + place["h"] + 2))
    grown = np.asarray(Image.fromarray(small).filter(ImageFilter.MaxFilter(5)))
    i = np.clip((x[near] - place["x"]).astype(int), 0, small.shape[1] - 1)
    j = np.clip((y[near] - place["y"]).astype(int), 0, small.shape[0] - 1)
    near = near[grown[j, i] > 90]
    if len(near) < 8:
        return None
    c0, r0, wide, low = col[near].min(), row[near].min(), np.ptp(col[near]) + 1, z[near].min()
    cell = (row[near] - r0) * wide + col[near] - c0
    out, last, skip = [], 0, len(CHARS) - 1
    for n in np.lexsort((z[near], cell)):
        on = int(cell[n]) - last
        while on >= skip:
            out.append(CHARS[skip])
            on -= skip
        v = int(round((z[near][n] - low) * 2))
        out.append(CHARS[on] + CHARS[v // len(CHARS)] + CHARS[v % len(CHARS)])
        last = int(cell[n])
    return dict(col=int(c0), row=int(r0), wide=int(wide), tall=int(np.ptp(row[near]) + 1), low=float(low), cells="".join(out))


def outdoors(model, exports, areas):
    """Whether the game takes one for outdoors in most of a cave: its groups' own flags, and the area table's, which win."""
    j = json.loads(exports[model.replace(".obj", ".json")].read_text())
    inside = whole = 0
    for g in j["groups"]:
        out = bool(g["flags"] & 8)
        flags = areas.get((j["wmoID"], g["groupID"]), areas.get((j["wmoID"], -1), 0))
        out = True if flags & 4 else False if flags & 2 else out
        a, b = g["boundingBox1"], g["boundingBox2"]
        size = abs((b[0] - a[0]) * (b[1] - a[1]))
        inside, whole = inside + (0 if out else size), whole + size
    return inside < 0.15 * whole


def main():
    sharp, live, pits, exported = sys.argv[1:5]
    started = time.time()
    listed = {str(c["uid"]): c for c in json.loads((Path(__file__).resolve().parents[3] / "apps/web/scripts/relief/caves.json").read_text(encoding="utf-8"))}
    rows, ways = json.loads((Path(live) / "caves.json").read_text(encoding="utf-8")), json.loads((Path(live) / "ways-2.json").read_text())
    uid = lambda r: r[0].split("-")[0]
    cities = cities_of(Path(sharp).parent)
    exports = {p.name: p for p in Path(exported).glob("world/wmo/**/*_set*.json")}
    areas = {}
    if len(sys.argv) > 5:
        with open(sys.argv[5], encoding="utf-8") as f:
            areas = {(int(r["WMOID"]), int(r["WMOGroupID"])): int(r["Flags"]) for r in csv.DictReader(f) if r["NameSetID"] == "0"}
    keys = BUILD / "sheets.json"
    had = json.loads(keys.read_text()) if keys.exists() else []
    shutil.rmtree(OUT / "light", ignore_errors=True)
    with ProcessPoolExecutor(WORKERS + 2, initializer=slow_down) as pool:
        towns = list(pool.map(city, [(sharp, live, c, ways.get(c["name"], {})) for c in cities]))
        holes = list(pool.map(cave, [(sharp, pits, r, ways.get(uid(r), {}).get("in"), listed[uid(r)].get("px", 2048)) for r in rows], chunksize=4))
        print(f"  {len(holes)} caves laid, {len(towns)} cities: {time.time() - started:.0f} s", flush=True)
        at, many = pack([h[1] for h in holes])
        jobs = [(n, [(at[i][1], at[i][2], holes[i][1]) for i in at if at[i][0] == n], had[n] if n < len(had) else "") for n in range(many)]
        made = list(pool.map(sheet_one, jobs))
        size = sum(m[0] for m in made)
    keys.write_text(json.dumps([m[1] for m in made]))
    for old in OUT.glob("caves_*.blp"):
        if int(old.stem.split("_")[1]) >= many:
            old.unlink()
    print(f"  {many} sheets, {size / 1e6:.0f} MB; lights {sum(p[3] for p in towns + holes) / 1e6:.0f} MB: {time.time() - started:.0f} s", flush=True)
    F = floors(live)
    lines = ["-- Generated by scripts/places.py: do not edit, and do not commit. Smooth Map's Places.lua has the form.", "SmoothMapAssets.places = {",
             f"    steps = {STEPS}, rooms = {ROOMS}, gutter = {GUTTER}, across = {ACROSS}, down = {DOWN},"]
    known = 0
    for i, (place, art, small, _) in enumerate(holes + towns):
        parts = [f'id = "{place["id"]}"', *(f"{key} = {place[key]:g}" if key not in "xy" else f"{key} = {place[key]:.1f}" for key in "xywh")]
        if place["name"]:
            parts.append(f'name = {json.dumps(place["name"], ensure_ascii=False)}')
        if place.get("city"):
            parts += ["city = true", f"cell = 128"]
            if place["line"]:
                parts.append("line = { " + ", ".join(f"{v:.1f}" for p in place["line"] for v in p) + " }")
            if place["of"] in TOWNS:
                parts.append(f'town = {TOWNS[place["of"]]}')
            elif place["id"] not in UNDER:
                parts.append("grid = { " + ", ".join(f'"{r}"' for r in art) + " }")
            open_air = place["id"] in OUTDOORS
        else:
            n, x, y = at[i]
            h, w = art.shape[:2]
            parts += [f"cell = {fine(place['w'], place['h'])}", "sheet = {%d, %s}" % (n, ", ".join(f"{v / SHEET:.6g}" for v in (x + PAD, x + w - PAD, y + PAD, y + h - PAD)))]
            open_air = outdoors(listed[place["id"]]["model"], exports, areas)
        if open_air:
            parts.append("air = true")
        under = own(place, small, F) if place.get("of") not in TOWNS else None
        if under:
            known += 1
            parts.append("floors = {%d, %d, %d, %d, %g, \"%s\"}" % (under["col"], under["row"], under["wide"], under["tall"], under["low"], under["cells"]))
        lines.append("    { " + ", ".join(parts) + " },")
    lines += ["}", ""]
    size = write(BUILD / "Places.new", "\n".join(lines).encode("utf-8"))
    replace(BUILD / "Places.new", ADDON / "Places.lua")
    print(f"Places.lua: {size / 1e6:.1f} MB, {known} of {len(holes) + len(towns)} with floors under the land; {time.time() - started:.0f} s")


if __name__ == "__main__":
    slow_down()
    main()
