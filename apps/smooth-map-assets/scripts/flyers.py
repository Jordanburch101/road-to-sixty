"""What flies the flight paths on Smooth Map, with Onyxia over her lair, Nefarian about Blackrock Mountain and Un'Goro's devilsaws: the website's own creatures and
paths (apps/web/scripts/relief/flyers.py makes them), drawn beforehand, as an addon has no shapes to turn.

  python scripts/flyers.py <the website's relief-live folder> [tables | near | <coat> ...]

Makes Living/flyers/<coat>_<sheet>.blp: each creature in every heading (from east round to the north), and in each of those the
pictures of its wings beating (or its steps), then those of it gliding; and Flyers.lua: how the sheets lie, the paths, and in
which order they are flown. That is the website's too (packages/map's flyers.ts, rotas), so that the same gryphon is at the
same place on both. Five minutes; with tables only that is made anew, with near also the <kind>_near ones: the four that are ridden,
twice as sharp, for the character and their group (Smooth Map's Riders.lua), who are drawn larger; and with coats named only
those. veil_<name>.blp is what stands before one on the far side of its round, as a mask: clear where it is."""
import gzip
import json
import math
import shutil
import struct
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blp
from build import ADDON, BUILD, CHARS, WORKERS, replace, slow_down, write
from living import bled

OUT = ADDON / "Living" / "flyers"
SHEET, OVER = 2048, 3                                   # a sheet's side, and how many times as large each is drawn first
COS, SIN = math.cos(math.radians(35)), math.sin(math.radians(35))
SUN = np.float32([-0.375, 0.375, 0.848])                # (flyers.ts's: the light, and what of it each side gets)
# the model, a picture's pixels, headings, pictures of the wings' beat and of the glide
COATS = {"gryphon": ("gryphon", 96, 32, 10, 3), "wyvern": ("wyvern", 96, 32, 10, 3), "hippogryph": ("hippogryph", 96, 32, 10, 3), "bat": ("bat", 96, 32, 10, 3),
         "onyxia": ("onyxia", 256, 24, 8, 2), "nefarian": ("nefarian", 256, 24, 8, 2), "devilsaw": ("devilsaw", 128, 24, 10, 0), "devilsaw_iron": ("devilsaw", 128, 24, 10, 0), "devilsaw_mosh": ("devilsaw", 128, 24, 10, 0)}
COATS |= {f"{kind}_near": (kind, 192, 24, 10, 3) for kind in ("gryphon", "wyvern", "hippogryph", "bat")}
KEEP, WAS = 3, 5                                        # every which of a path's points is kept; the numbers each has in the file
BETWEEN, RESTS, HASTE = 55, 8, 3                        # rotas(): where the continents part on the grid, and seconds between flights


def model(live, kind):
    data = gzip.decompress((live / f"{kind}.bin").read_bytes())
    long = struct.unpack_from("<I", data)[0]
    shape, at = json.loads(data[4:4 + long]), 4 + long
    n, many = shape["points"], shape["flap"] + shape["glide"]
    places = np.frombuffer(data, np.int16, many * n * 3, at).reshape(many, n, 3) / 32767 * shape["size"]
    at += many * n * 6
    faces = np.frombuffer(data, np.int8, many * n * 3, at).reshape(many, n, 3) / 127
    at += many * n * 3
    skin = np.frombuffer(data, np.uint16, n * 2, at).reshape(n, 2) / 65535
    at += n * 4
    return shape, places, faces, skin, np.frombuffer(data, np.uint16, shape["triangles"] * 3, at).reshape(-1, 3)


def frames(shape, flap, glide):
    """Which of the file's pictures are drawn: so many of its wings' beat and of its glide, evenly apart."""
    return [round(i * shape["flap"] / flap) for i in range(flap)] + [shape["flap"] + round(i * shape["glide"] / glide) for i in range(glide)]


def seen(places, yaw):
    """Points as the leaning map shows them: right, down, and how near."""
    c, s = math.cos(yaw), math.sin(yaw)
    x, y, z = places[..., 0] * c - places[..., 1] * s, places[..., 0] * s + places[..., 1] * c, places[..., 2]
    return np.stack([x, -(y * COS + z * SIN), z * COS - y * SIN], -1)


def drawn(job):
    """A creature in one heading, in each of its pictures."""
    live, coat, n, span = job
    kind, cell, turns, flap, glide = COATS[coat]
    shape, places, faces, skin, corners = model(Path(live), kind)
    art = np.asarray(Image.open(Path(live) / f"{coat.removesuffix('_near')}.webp").convert("RGBA")).astype(np.float32)
    m, yaw, out = cell * OVER, 2 * math.pi * n / turns, []
    for f in frames(shape, flap, glide):
        p, face = seen(places[f], yaw), faces[f]
        c, s = math.cos(yaw), math.sin(yaw)
        face = np.stack([face[:, 0] * c - face[:, 1] * s, face[:, 0] * s + face[:, 1] * c, face[:, 2]], -1)
        xy = p[:, :2] / span * m + m / 2
        near, colour = np.full((m, m), -1e9, np.float32), np.zeros((m, m, 4), np.float32)
        for a, b, d in corners:
            q = xy[[a, b, d]]
            l, t = np.maximum(np.floor(q.min(0)).astype(int), 0)
            r, u = np.minimum(np.ceil(q.max(0)).astype(int) + 1, m)
            area = (q[1, 0] - q[0, 0]) * (q[2, 1] - q[0, 1]) - (q[1, 1] - q[0, 1]) * (q[2, 0] - q[0, 0])
            if l >= r or t >= u or abs(area) < 1e-6:
                continue
            x, y = np.arange(l, r) + 0.5, (np.arange(t, u) + 0.5)[:, None]
            w1 = ((x - q[0, 0]) * (q[2, 1] - q[0, 1]) - (y - q[0, 1]) * (q[2, 0] - q[0, 0])) / area
            w2 = ((q[1, 0] - q[0, 0]) * (y - q[0, 1]) - (q[1, 1] - q[0, 1]) * (x - q[0, 0])) / area
            w0 = 1 - w1 - w2
            z = w0 * p[a, 2] + w1 * p[b, 2] + w2 * p[d, 2]
            on = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6) & (z > near[t:u, l:r])
            if not on.any():
                continue
            w = np.stack([w0[on], w1[on], w2[on]], -1)
            at = w @ skin[[a, b, d]]
            texel = art[np.clip((at[:, 1] * art.shape[0]).astype(int), 0, art.shape[0] - 1), np.clip((at[:, 0] * art.shape[1]).astype(int), 0, art.shape[1] - 1)]
            there = texel[:, 3] >= 102
            turned = w @ face[[a, b, d]]
            lit = np.maximum(0, turned @ SUN / np.maximum(np.linalg.norm(turned, axis=1), 1e-6))[:, None]
            rows, cols = np.nonzero(on)
            rows, cols = rows[there] + t, cols[there] + l
            near[rows, cols] = z[on][there]
            colour[rows, cols, :3] = np.minimum(texel[there, :3] * (np.float32([0.66, 0.69, 0.76]) + np.float32([0.8, 0.73, 0.6]) * lit[there]), 255)
            colour[rows, cols, 3] = 255
        # (its colours times their cover, so that shrunk its edge isn't dark)
        out.append(np.asarray(bled(Image.fromarray(np.rint(colour).astype(np.uint8), "RGBa").resize((cell, cell), Image.BOX))))
    return coat, n, out


def text(v, places):
    v = int(round(v)) + (len(CHARS) ** places) // 2
    assert 0 <= v < len(CHARS) ** places
    out = ""
    for _ in range(places):
        v, d = divmod(v, len(CHARS))
        out = CHARS[d] + out
    return out


def path_text(at):
    """A path's points (half yards), every KEEP-th and the last, two characters a number and each less the one before."""
    points = np.cumsum(np.array(at).reshape(-1, WAS), 0)
    take = sorted({*range(0, len(points), KEEP), len(points) - 1})
    # (whole steps of the curve, so its points stay evenly apart)
    grid = np.linspace(0, len(points) - 1, len(take))
    kept = np.stack([np.interp(grid, np.arange(len(points)), points[:, k]) for k in range(WAS)], -1)
    kept[:, :4] = np.rint(kept[:, :4])
    was, out = np.zeros(4), []
    for row in kept:
        out.append("".join(text(v, 3 if not out else 2) for v in row[:4] - was))
        was = row[:4]
    return "".join(out)


def sees(at):
    """How much of one can be seen at each of the file's points: all of them, or a gate would be somewhere beside itself."""
    return "".join(CHARS[int(round(min(max(v, 0), 1) * 90))] for v in np.cumsum(np.array(at).reshape(-1, WAS), 0)[:, 4])


def rotas(paths):
    """All the flights of a continent one after another, each from where the last came down if any goes on from there."""
    ends = {}
    for p in paths:
        q = np.cumsum(np.array(p["at"]).reshape(-1, WAS), 0)[:, :2] / 2
        ends[p["id"]] = q[0], q[-1]
    close = lambda a, b: math.hypot(*(a - b)) < 80
    out = []
    for side in (0, 1):
        left = [p for p in paths if (0 if ends[p["id"]][0][0] < BETWEEN * 1600 / 3 else 1) == side]
        flights, last = [], None
        while left:
            on = [p for p in left if p["kind"] == last["kind"] and close(ends[p["id"]][0], ends[last["id"]][1])] if last else []
            away = [p for p in on if not close(ends[p["id"]][1], ends[last["id"]][0])]
            of = away or on or left
            last = of[(len(flights) * 7) % len(of)]
            left.remove(last)
            flights.append(last)
        if flights:
            out.append(flights)
    return out


def main():
    live, started = Path(sys.argv[1]) / "flyers", time.time()
    tables = "tables" in sys.argv                       # (only the paths anew: a second)
    near = "near" in sys.argv
    some = [v for v in sys.argv[2:] if v in COATS]
    if not tables and not near and not some:
        shutil.rmtree(OUT, ignore_errors=True)
    lines = ["-- Generated by scripts/flyers.py: do not edit, and do not commit. Smooth Map's Flyers.lua has the form.", "SmoothMapAssets.flyers = {", "    sheets = {"]
    jobs, spans, size = [], {}, 0
    for coat, (kind, cell, turns, flap, glide) in COATS.items():
        shape, places, *_ = model(live, kind)
        # (as far as any part of it reaches in any heading, and room for the picture to be turned a little)
        reach = max(np.abs(seen(places[frames(shape, flap, glide)], 2 * math.pi * n / turns)[..., :2]).max() for n in range(turns))
        spans[coat] = 2 * reach * 1.13
        if coat in some or not some and (coat.endswith("_near") or not near):
            jobs += [(str(live), coat, n, spans[coat]) for n in range(turns)]
        across = SHEET // cell
        lines.append(f'        {coat} = {{ cell = {cell / SHEET:.8g}, across = {across}, each = {across * across}, turns = {turns}, flap = {flap}, glide = {glide}, '
                     f'seconds = {{ {shape["seconds"][0]:g}, {shape["seconds"][1]:g} }}, wide = {shape["wide"]:g}, span = {spans[coat]:.2f}' + (f', stride = {shape["stride"]:g}' if "stride" in shape else "") + " },")
    sheets = {}
    with ProcessPoolExecutor(WORKERS + 2, initializer=slow_down) as pool:
        for coat, n, pictures in () if tables else pool.map(drawn, jobs):
            cell, across = COATS[coat][1], SHEET // COATS[coat][1]
            for i, picture in enumerate(pictures):
                at = n * len(pictures) + i
                sheet = sheets.setdefault((coat, at // (across * across)), np.zeros((SHEET, SHEET, 4), np.uint8))
                y, x = at % (across * across) // across * cell, at % across * cell
                sheet[y:y + cell, x:x + cell] = picture
        print(f"  drawn: {time.time() - started:.0f} s", flush=True)
        size = sum(pool.map(write, (OUT / f"{coat}_{n}.blp" for coat, n in sheets), pool.map(blp.encode_cover, sheets.values())))
    paths = json.loads((live / "paths.json").read_text())
    order = rotas(paths)
    lines += ["    },", "    rotas = {"]
    for flights in order:
        lines.append("        {")
        lines += [f'            {{ id = {p["id"]}, kind = "{p["kind"]}", seconds = {p["seconds"]:g}, sees = "{sees(p["at"])}", "{path_text(p["at"])}" }},' for p in flights]
        lines.append("        },")
    lines += ["    },", "    rounds = {"]
    for p in json.loads((live / "rounds.json").read_text()):
        extra = "".join(f", {k} = {v}" for k, v in (("walks", str(p.get("walks", False)).lower()), ("large", p.get("large", 1)), ("coat", f'"{p.get("coat", p["kind"])}"')))
        if veil := p.get("veil"):
            extra += f', veil = {{ name = "{veil["name"]}", at = {veil["at"]}, {", ".join(map(str, veil["box"]))} }}'
            size += write(OUT / f"veil_{veil['name']}.blp", blp.encode_cover(np.asarray(Image.open(live / f"veil_{veil['name']}.webp").convert("RGBA"))))
        lines.append(f'        {{ id = {p["id"]}, kind = "{p["kind"]}", seconds = {p["seconds"]:g}{extra}, sees = "{sees(p["at"])}", "{path_text(p["at"])}" }},')
    lines += ["    },", "}", ""]
    table = write(BUILD / "Flyers.new", "\n".join(lines).encode("ascii"))
    replace(BUILD / "Flyers.new", ADDON / "Flyers.lua")
    print(f"flyers: {len(sheets)} sheets, {size / 1e6:.0f} MB; {len(paths)} paths, {table / 1e6:.2f} MB; {time.time() - started:.0f} s")


if __name__ == "__main__":
    slow_down()
    main()
