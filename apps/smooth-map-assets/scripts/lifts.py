"""The lifts of Thunder Bluff and Thousand Needles, for the website's map (packages/map/src/lifts.ts) and Smooth Map's Lifts.lua:

  RELIEF_CACHE=<download cache> python scripts/lifts.py <the website's relief-live folder> <wow.export folder> <TransportAnimation.csv>
                                                         <Blender> [cars] [masks]

The towers are in the map's picture; the cars, which the game's server sets there, are not. With no step named it does both:
  cars   the game's own car (a tent on a platform), drawn by fleet_render.py as each lift has it turned
  masks  for each car the part of its way where it can be seen: 1 there, 0 where the pole, a mesa or a roof stands before it. From
         the game's land and its models as they stand there, looked at as the map is: what the eye meets first at a place hides
         the car if it lies further south than that, however high the car is just then.
and writes Living/lifts/ and Lifts.lua here, and lifts/ there. Half a minute.

How they move is the game's (TransportAnimation: https://wago.tools/db2/TransportAnimation/csv?build=<build>); where they stand no
table of the client says, so that is from an open server's own (AzerothCore's gameobject table), and fits the gangways to a yard."""
import csv
import io
import json
import math
import os
import subprocess
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parents[1] / "web" / "scripts" / "relief")]
args, sys.argv = sys.argv, sys.argv[:1]         # (the readers look at them when they load)
import adt
import blp
from build import ADDON, BUILD, replace, write

CAR = 202316                    # the model
TILE, UNIT = 1600 / 3, 512      # yards a game tile, and the picture's units
COS, SIN = math.cos(math.radians(35)), math.sin(math.radians(35))
KALIMDOR = (0, 1)               # game tiles its map is moved by on the picture
CELLS = 256, 128, 64, 32        # pixels of a car on the sheets
WIDE, HIGH = 128, 512           # a mask's
ROUND = 30.0                    # seconds up and down again. (One of the game's in two takes 0.03 longer, so that they drift apart.)
SHADE = {4170: 1, 4171: 1, 47296: 1, 47297: 1, 11898: 0.66, 11899: 0.66}      # how light one is at the bottom: the canyon lies in shadow
# Each car: the game's number for it (which says how it moves), where it stands when it sets out (x to the north, y to the west, up), which way it is turned
LIFTS = [
    (4170, -1286.24, 189.72, 130.08, -1.07338), (4171, -1308.38, 185.29, 68.5858, -0.270525),              # Thunder Bluff, west
    (47296, -1028.04, -28.3568, 69.0226, 2.9147), (47297, -1037.27, -49.2355, 140.495, 3.07178),           # and east
    (11898, -5399.19, -2504.62, 89.0211, 2.60927), (11899, -5382.5, -2489.42, -40.5284, 2.36492),          # Freewind Post
    (11898, -4665.43, -1827.67, 85.4053, 0.061086), (11899, -4670.77, -1849.61, -44.1442, -0.18326),       # the Great Lift
]


def picture(p, moved=KALIMDOR):
    """Where places in the world lie on the map's picture."""
    return np.stack([(32 - p[..., 1] / TILE + moved[0]) * UNIT, (32 - p[..., 0] / TILE + moved[1] - p[..., 2] / TILE * SIN / COS) * COS * UNIT], -1)


def ways(file):
    """How each moves: its lowest and highest place against where it sets out, and when it is how far up, 0 to 1."""
    rows = {}
    for r in csv.DictReader(open(file, encoding="utf-8")):
        rows.setdefault(int(r["TransportID"]), []).append((int(r["TimeIndex"]), float(r["Pos_2"])))
    out = {}
    for car in {c[0] for c in LIFTS}:
        steps = sorted(rows[car])
        low, high, long = min(z for _, z in steps), max(z for _, z in steps), steps[-1][0]
        out[car] = low, high, [(round(t / long * ROUND, 2), round((z - low) / (high - low), 4)) for t, z in steps]
    return out


# The cars ---------------------------------------------------------------------------------------------------------------

def car_model(folder):
    """The model as fleet_render.py reads one."""
    source = (HERE / "fleet_models.py").read_text("utf-8")
    space = dict(casc=adt.tiles.casc, struct=struct, np=np)
    exec(source[source.index("def model(file)"):source.index("def newer(hull)")], space)      # (that script runs as it loads)
    points, uvs, tris, mats, textures = space["model"](CAR)
    folder.mkdir(parents=True, exist_ok=True)
    for t in set(textures):
        if t:
            Image.open(io.BytesIO(adt.tiles.casc(t))).convert("RGBA").save(folder / f"tex_{t}.png")
    np.savez_compressed(folder / f"{CAR}.npz", verts=points, uvs=uvs, tris=tris, mats=mats, textures=np.array(textures))
    used = points[np.unique(tris)]
    return (used.min(0) + used.max(0)) / 2


def cars(blender, folder):
    """A picture of each, and how many yards wide they all are."""
    jobs = []
    for turn in sorted({turn_of(c) for c in LIFTS}):
        # (one start of Blender for each heading: fleet_render.py goes on from the first in steps)
        jobs.append(subprocess.Popen([blender, "-b", "-P", str(HERE / "fleet_render.py"), "--", str(folder), str(CAR), str(folder), str(turn), "32", str(CELLS[0]), "64"],
                                     stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT))
        if len(jobs) == 3:
            jobs.pop(0).wait()
    for job in jobs:
        job.wait()
    return float((folder / f"{CAR}.txt").read_text())


def turn_of(car):
    """Which of the 32 headings it has: 0 is east, and they go round to the north. (The game's 0 is north.)"""
    return round((car[4] + math.pi / 2) / (2 * math.pi) * 32) % 32


def sheet(folder, cell):
    """The eight on one sheet, four across; colours carried on where nothing is, or their edges would be dark."""
    out = Image.new("RGBA", (cell * 4, cell * 2))
    for i, c in enumerate(LIFTS):
        one = Image.open(folder / f"{CAR}_{turn_of(c)}.png").convert("RGBa").resize((cell, cell), Image.LANCZOS)
        a, solid = np.asarray(one.convert("RGBA")).copy(), np.asarray(one)[..., 3]
        soft = np.asarray(one.resize((max(4, cell // 16),) * 2, Image.BOX).resize((cell, cell), Image.BICUBIC).convert("RGBA"))
        a[solid < 8, :3] = soft[solid < 8, :3]
        out.paste(Image.fromarray(a), (i % 4 * cell, i // 4 * cell))
    return out


# What stands before them ------------------------------------------------------------------------------------------------

def scene(export, x, y, reach=170, name="kalimdor"):
    """The game's land and all that stands on it about a place, as triangles (..., 3, 3)."""
    maps, ids, out, seen, read = Path(export) / "maps" / name, adt.wdt_ids(name), [], set(), {}

    def shape(path):
        if path not in read:
            points, faces = [], []
            for line in open(path):
                if line.startswith("v "):
                    points.append([float(v) for v in line.split()[1:4]])
                elif line.startswith("f "):
                    faces.append([int(v.split("/")[0]) - 1 for v in line.split()[1:4]])
            p = np.array(points).reshape(-1, 3)
            read[path] = np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1), np.array(faces)
        return read[path]

    for col in range(int(32 - (y + reach) / TILE), int(32 - (y - reach) / TILE) + 1):
        for row in range(int(32 - (x + reach) / TILE), int(32 - (x - reach) / TILE) + 1):
            with np.errstate(all="ignore"):
                high = adt.read_fine(ids[col, row][0])
            north, west = TILE * (32 - row - np.arange(257) / 256), TILE * (32 - col - np.arange(257) / 256)
            i, j = np.where(abs(north - x) < reach)[0], np.where(abs(west - y) < reach)[0]
            land = np.stack([np.repeat(north[i], len(j)), np.tile(west[j], len(i)), high[np.ix_(i, j)].ravel()], 1)
            n = len(j)
            at = (np.arange(len(i) - 1)[:, None] * n + np.arange(n - 1)).ravel()
            out += [land[np.stack([at, at + 1, at + n], 1)], land[np.stack([at + 1, at + n + 1, at + n], 1)]]
            stands = maps / f"adt_{col}_{row}_ModelPlacementInformation.csv"
            for m in csv.DictReader(open(stands, encoding="utf-8"), delimiter=";") if stands.exists() else ():
                a, b = 32 * TILE - float(m["PositionZ"]), 32 * TILE - float(m["PositionX"])
                key, path = (m["ModelFile"], round(a, 1), round(b, 1)), (maps / m["ModelFile"].replace("\\", "/")).resolve()
                if key in seen or abs(a - x) > reach or abs(b - y) > reach or not path.exists():
                    continue
                seen.add(key)
                points, faces = shape(path)
                by = math.radians(float(m["RotationY"]) - 180)
                stood = np.stack([points[:, 0] * math.cos(by) - points[:, 1] * math.sin(by), points[:, 0] * math.sin(by) + points[:, 1] * math.cos(by), points[:, 2]], 1)
                if len(faces):
                    out.append((stood * float(m["ScaleFactor"]) + [a, b, float(m["PositionY"])])[faces])
    out = np.concatenate(out)
    return out[np.isfinite(out).all((1, 2))]


def northing(tris, box, wide, high, moved=KALIMDOR):
    """How far north what the eye meets first lies, for each pixel of a box of the picture."""
    p = (picture(tris, moved) - box[:2]) * [wide / box[2], high / box[3]]
    near = tris[..., 2] * COS - tris[..., 0] * SIN
    best, north = np.full((high, wide), -np.inf), np.full((high, wide), np.inf)
    low, top = np.floor(p.min(1)).astype(int), np.ceil(p.max(1)).astype(int)
    for i in np.where((top >= 0).all(1) & (low < [wide, high]).all(1))[0]:
        a, b, c = p[i]
        area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        x0, y0, x1, y1 = max(low[i, 0], 0), max(low[i, 1], 0), min(top[i, 0], wide - 1), min(top[i, 1], high - 1)
        if abs(area) < 1e-9 or x1 < x0 or y1 < y0:
            continue
        x, y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        u = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / area
        v = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / area
        at = slice(y0, y1 + 1), slice(x0, x1 + 1)
        of = lambda n: n[0] + (n[1] - n[0]) * u + (n[2] - n[0]) * v
        here = of(near[i])
        nearer = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (here > best[at])
        best[at], north[at] = np.where(nearer, here, best[at]), np.where(nearer, of(tris[i, :, 0]), north[at])
    return north


def mask(export, car, way):
    """Where it can be seen, and the box of the picture that is."""
    _, x, y, z, _ = car
    low, high, _ = way
    (across, foot), (_, top) = picture(np.array([[x, y, z + low], [x, y, z + high]]))
    box = across - 14, top - 20, 28, foot - top + 32
    fine = 3
    north = northing(scene(export, x, y), box, WIDE * fine, HIGH * fine)
    seen = (north > x - 3).reshape(HIGH, fine, WIDE, fine).mean((1, 3))
    # (nothing of it shows past the box: a mask carries on with what is at its edge)
    seen[[0, -1]], seen[:, [0, -1]] = 0, 0
    return np.rint(seen * 255).astype(np.uint8), box


def main():
    live, export, animation, blender = args[1:5]
    steps = args[5:] or ["cars", "masks"]
    work, site, ours = BUILD / "lifts", Path(live) / "lifts", ADDON / "Living" / "lifts"
    way = ways(animation)
    middle = car_model(work)
    size = 0
    if "cars" in steps:
        cars(blender, work.resolve())
    site.mkdir(parents=True, exist_ok=True)
    for cell in CELLS:
        one = sheet(work, cell)
        if cell in (256, 64):
            one.save(site / f"cars_{cell}.webp", quality=90)
        size += write(ours / f"cars_{cell}.blp", blp.encode_cover(np.asarray(one)))
    lifts = []
    for n, car in enumerate(LIFTS):
        low, high, steps_ = way[car[0]]
        if "masks" in steps:
            seen, box = mask(export, car, way[car[0]])
            np.savez(work / f"mask_{n}.npz", seen=seen, box=box)
        kept = np.load(work / f"mask_{n}.npz")
        seen, box = kept["seen"], kept["box"]
        white = np.full((HIGH, WIDE, 4), 255, np.uint8)
        white[..., 3] = seen
        Image.fromarray(white).save(site / f"mask_{n + 1}.webp", lossless=True)
        size += write(ours / f"mask_{n + 1}.blp", blp.encode_cover(white))
        foot = picture(np.array([car[1], car[2], car[3] + low]))
        # Its shadow is only drawn where the car stands in plain sight at the bottom: behind a rock it would lie on that.
        px, py = (foot - box[:2]) / box[2:] * [WIDE, HIGH]
        plain = seen[int(py - 9 / box[3] * HIGH):int(py - 1 / box[3] * HIGH), int(px - 5 / box[2] * WIDE):int(px + 5 / box[2] * WIDE)].mean() / 255
        lifts.append(dict(x=round(float(foot[0]), 2), y=round(float(foot[1]), 2), up=round((high - low) * SIN / TILE * UNIT, 2), shade=SHADE[car[0]], casts=bool(plain > 0.9), box=[round(float(v), 2) for v in box], steps=steps_))
    # how wide a car's picture is, and how far its middle is over the car's floor, in the picture's units
    wide = float((work / f"{CAR}.txt").read_text()) / TILE * UNIT
    over = float(middle[2]) * SIN / TILE * UNIT
    (site / "lifts.json").write_text(json.dumps(dict(wide=round(wide, 2), over=round(over, 2), round=ROUND, lifts=lifts), separators=(",", ":")))
    lines = ["-- Generated by scripts/lifts.py: do not edit, and do not commit. Smooth Map's Lifts.lua has the form.",
             f"SmoothMapAssets.lifts = {{ wide = {wide:.2f}, over = {over:.2f}, round = {ROUND:g},"]
    for one in lifts:
        lines.append(f"    {{ x = {one['x']}, y = {one['y']}, up = {one['up']}, shade = {one['shade']}, casts = {str(one['casts']).lower()}, box = {{ {', '.join(map(str, one['box']))} }}, steps = {{ {', '.join(f'{t}, {s}' for t, s in one['steps'])} }} }},")
    write(BUILD / "Lifts.new", "\n".join([*lines, "}", ""]).encode("utf-8"))
    replace(BUILD / "Lifts.new", ADDON / "Lifts.lua")
    print("with a shadow:", [n + 1 for n, one in enumerate(lifts) if one["casts"]])
    print(f"lifts: {len(lifts)} cars, {size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
