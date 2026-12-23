"""Everything that gives light at night in the game's world, for the map's own night: each campfire, torch, lantern and
glowing plant the game places, in the open and in its buildings, with where it stands in the leaning picture; and what moves
in the air by day too (chimney smoke). Written small: lights.json, a list a kind.

    python lights.py HEIGHTS_PNG RELIEF_JSON OUT/lights.json     (RELIEF_EXPORT as for the renders; run by webworld.py)

Beside it goes slopes.webp, how the ground slopes, for the moon and the lamps to fall on.

From wow.export's placement lists, as blend_render.py places the same models. What stands far under the ground (a city in a
mountain, a cave) is left out: its light does not reach the map."""
import csv, glob, json, math, os, re, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np

TILE = 1600 / 3
# what a model's name says it is, the first that fits: kind, reach in yards, strength
KINDS = [
    # the Forsaken's: amber panes in iron, and chandeliers of burning slime (before the next, whose "dead" is in their names)
    (r"undead_?torch|undead\w*(lantern|lamp)", "lamp", 17, .8),
    (r"undead\w*chandelier", "green", 17, .7),
    (r"dead|unlit|empty|holder|firewood|fireworks?|firefl|firepole|campfirelog|burnt|ashes|lamp+ostbroken|(tree|bush|pine)\d|fire(ant|hawk|elemental)|candy|torchbug|stump", None, 0, 0),
    (r"(brazier|torch|fire\w*)purple", "purple", 20, .85),
    (r"(brazier|torch)\w*green", "green", 17, .8),
    (r"bluefire|blue_fire|torch.*blue|purplefire|magetower.*(lamp|torch)|dalaran.*(lamp|torch)|kirintor.*lamp", "blue", 17, .8),
    (r"greenfire|green_fire|fel.?fire|felfire|undead.*(torch|brazier|lantern|lamp)|forsaken.*(torch|lamp|lantern)|scourge.*(torch|brazier)|plague.*(torch|lantern)", "green", 17, .8),
    (r"bonfire|firepit|cookfire|campfire|fireplace|hyjal_red_wall_fire|sunkenflame|totemfire|wickerman", "fire", 27, 1.),
    (r"brazier|(?<!iron)forge(?!d)|lavapot|firebowl|cauldronfire", "fire", 23, .9),
    (r"torch|sconce", "torch", 17, .75),
    (r"nightelf.*(lamp|lantern|light)|elf.*(lamp|lantern)|moonwell|moonlamp|ne_lantern|kaldorei.*l(amp|antern)", "moon", 18, .8),
    (r"lamp|lantern|streetlight|lightpost|chandelier|spotlight", "lamp", 18, .8),
    (r"wisp", "wisp", 9, .55),
    (r"lightningbolt", "storm", 130, 1.),
    (r"purpleglow|aurapurple|feralaslightpurple|runegroundpurple", "purple", 15, .6),
    (r"feralaslight|aurablue|shrineaurablue|glow(ing)?(mushroom|shroom|plant)|mushroom.*glow|luminous", "blue", 12, .5),
]
FOUND = [(re.compile(p), k, r, s) for p, k, r, s in KINDS]
SMOKE = re.compile(r"housesmoke|blacksmith_smoke|chimney.*smoke|smokestack")


def named(name):
    n = os.path.basename(name.replace("\\", "/")).lower()
    if SMOKE.search(n):
        return "smoke", 0, 1.
    for p, k, r, s in FOUND:
        if p.search(n):
            return (k, r, s) if k else None
    return None


def turned(rx, ry, rz):
    """Blender's Euler((rx, ry, rz), "XYZ") as a matrix."""
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    return (np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]))


HALF = turned(0, 0, math.pi)


def rows(path):
    with open(path, encoding="utf-8") as f:
        yield from csv.DictReader(f, delimiter=";")


def continent(job):
    """[kind, east, south (game tiles), height, reach, strength, indoors] of a continent's lights."""
    folder, export = job
    out, seen, inside = [], set(), {}
    for path in glob.glob(f"{export}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
        for r in rows(path):
            if r["Type"] not in ("m2", "wmo") or (r["Type"], r["ModelId"]) in seen:
                continue
            seen.add((r["Type"], r["ModelId"]))
            at = np.array([float(r["PositionX"]), -float(r["PositionZ"]), float(r["PositionY"])]); s = float(r["ScaleFactor"] or 1)
            if r["Type"] == "m2":
                k = named(r["ModelFile"])
                if k:
                    out.append((k[0], at[0] / TILE, -at[1] / TILE, at[2] + 2, k[1] * min(1.6, max(.6, s)), k[2], 0))
                continue
            model = os.path.normpath(os.path.join(os.path.dirname(path), r["ModelFile"].replace("\\", "/")))
            if model not in inside:
                props = os.path.splitext(model)[0] + "_ModelPlacementInformation.csv"; inside[model] = []
                if os.path.exists(props):
                    for p in rows(props):
                        k = named(p["ModelFile"])
                        if k:
                            inside[model].append((k, (float(p["PositionX"]), float(p["PositionY"]), float(p["PositionZ"]))))
            if inside[model]:
                M = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"]))) * s
                for (kind, reach, strong), p in inside[model]:
                    q = at + M @ np.array(p); out.append((kind, q[0] / TILE, -q[1] / TILE, q[2], reach, strong, 1))
    return out


FALLS = re.compile(r"^(?!frozen|.*(sand|ripple|splash|mist|lava|_set\d)).*(waterfall|_falls)")


STRAY = [(80.0, 35.14)]          # falls the land hides all but a corner of, by eye: x and y on the leaning page


def sheet(path):
    """A waterfall model's sheet: its triangles' corners (yards, z up) and where each is on it, across and down, 0 to 1."""
    v, vt, f = [], [], []
    for line in open(path):
        p = line.split()
        if not p:
            continue
        if p[0] == "v":
            v.append((float(p[1]), -float(p[3]), float(p[2])))
        elif p[0] == "vt":
            vt.append((float(p[1]), float(p[2])))
        elif p[0] == "f":
            c = [tuple(int(q) - 1 for q in w.split("/")[:2]) for w in p[1:]]
            f += [(c[0], c[k], c[k + 1]) for k in range(1, len(c) - 1)]
    if not f or not vt:
        return None
    P, T = np.array(v)[[[q[0] for q in t] for t in f]], np.array(vt)[[[q[1] for q in t] for t in f]]
    # each piece of it by itself, as its picture runs over several: a piece fades at its own edges
    of = list(range(len(v)))
    def root(k):
        while of[k] != k:
            of[k] = of[of[k]]; k = of[k]
        return k
    spot = {}
    for k, p in enumerate(v):                          # (corners in one spot are one: the file splits them where the picture is cut)
        of[k] = spot.setdefault(tuple(round(w, 2) for w in p), k)
    for t in f:
        for q in t[1:]:
            of[root(q[0])] = root(t[0][0])
    piece = np.array([root(t[0][0]) for t in f])
    for k in np.unique(piece):
        m = piece == k; a, b = T[m].min((0, 1)), T[m].max((0, 1)); T[m] = (T[m] - a) / np.maximum(b - a, 1e-6)
    # down is the way the water goes: whichever of the picture's two ways its height follows
    z = P[..., 2].ravel(); along = max((0, 1), key=lambda k: abs(np.corrcoef(T[..., k].ravel(), z)[0, 1]) if T[..., k].std() > 0 else 0)
    down = T[..., along]; down = 1 - down if np.corrcoef(down.ravel(), z)[0, 1] > 0 else down
    return P, np.stack([T[..., 1 - along], down], -1)


def falling(export, table, lean, continents, grown=()):
    """The waterfalls (the renders leave them out, as the game makes them of moving pictures): triangles in the leaning
    picture, [x, y, across, down] a corner, those a hill hides left out; whether it is fel; and where each one's foot is."""
    n, out, feet, models = lean["steps"], [], [], {}
    def up(x, y):
        return table[np.clip((y * n).astype(int), 0, table.shape[0] - 1), np.clip((x * n).astype(int), 0, table.shape[1] - 1)]
    for c, folder in {"0": "azeroth", "1": "kalimdor", "2991": "2991"}.items():
        seen = set()
        for path in glob.glob(f"{export}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
            for r in rows(path):
                name = os.path.basename(r["ModelFile"].replace("\\", "/")).lower()
                if r["Type"] != "m2" or r["ModelId"] in seen or not FALLS.search(name):
                    continue
                seen.add(r["ModelId"]); model = os.path.normpath(os.path.join(os.path.dirname(path), r["ModelFile"].replace("\\", "/")))
                if model not in models:
                    models[model] = sheet(model) if os.path.exists(model) else None
                if models[model] is None:
                    continue
                P, T = models[model]; s = float(r["ScaleFactor"] or 1)
                M = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"]))) * s
                q = P @ M.T + np.array([float(r["PositionX"]), -float(r["PositionZ"]), float(r["PositionY"])])
                x, y, z = q[..., 0] / TILE + continents[c]["dx"], -q[..., 1] / TILE + continents[c]["dy"], q[..., 2]
                # hidden: on the way from it to the eye, south and up, the ground is higher
                far = np.arange(1, 90) * 6.0; seen_ = np.ones(x.shape, bool)
                for d in far:
                    seen_ &= up(x, y + d / TILE) < z + 12 + d / math.tan(math.acos(lean["cos"]))
                # (a scrap of one between the rocks is no waterfall: mostly in sight, or not at all; nor one our own forest grew over)
                if seen_.mean() < .6 or np.ptp(z) < 8 or any((x.mean() - a) ** 2 + (v0 - b) ** 2 < .01 for a, b in STRAY for v0 in [((y - z * lean["rise"]) * lean["cos"]).mean()]) or any((x.mean() - gx) ** 2 + (y.mean() - gy) ** 2 < (gr + .03) ** 2 for gx, gy, gr in grown):
                    continue
                keep = np.ones(len(x), bool)
                v = (y - z * lean["rise"]) * lean["cos"]; fel = int("felwood" in name)
                for i in np.flatnonzero(keep):
                    out.append([fel] + [round(float(w), 5) for k in range(3) for w in (x[i, k], v[i, k], T[i, k, 0], T[i, k, 1])])
                low = z[keep] < z[keep].min() + 3; feet.append([round(float(x[keep][low].mean()), 4), round(float(v[keep][low].mean()), 4), round(float(np.ptp(x[keep]) * TILE), 1), 1])
    print("waterfalls:", len(feet), "in sight,", len(out), "triangles")
    return out, feet


def slopes(table, lean, path):
    """How the ground slopes at each spot of the leaning picture (not of the plan: a hill hides what is behind it), for the
    moon and the lamps to fall on: red, how it rises to the east, green, to the north, about 128, a third of a yard a yard
    a quarter of the way; blue, its height."""
    from PIL import Image
    n = lean["steps"]; yard = TILE / n; h, w = table.shape; more = 4
    # Land that ends in the sea slopes as it does up to there: the drop from a cliff's foot to the water, which has no
    # height on Zephras Isle, is no slope, and lit it was a row of dots.
    p = np.pad(table, 1, mode="edge"); sea = table == 0
    to = lambda a: np.where(sea | (a == 0), table, a)
    east, north = (to(p[1:-1, 2:]) - to(p[1:-1, :-2])) / (2 * yard), (to(p[:-2, 1:-1]) - to(p[2:, 1:-1])) / (2 * yard)
    tall = int(h * lean["cos"]) + 1; out = np.zeros((tall, w, 3), np.float32); cols = np.arange(w)
    for k in range((h - 1) * more):                        # from the north to the south, what is nearer over what is further
        j, f = divmod(k, more); f /= more
        f = np.where(sea[j] != sea[j + 1], round(f), f)     # (nothing stands between a cliff's foot and the sea under it)
        z = table[j] * (1 - f) + table[j + 1] * f
        v = np.clip(((j + f) - z * lean["rise"] * n) * lean["cos"], 0, tall - 1.001).astype(int)
        q = np.stack([a[j] * (1 - f) + a[j + 1] * f for a in (east, north)] + [z], -1)
        out[v, cols] = q; out[np.minimum(v + 1, tall - 1), cols] = q
    v = np.dstack([128 + out[..., 0] * 96, 128 + out[..., 1] * 96, 20 + out[..., 2] * .12])
    Image.fromarray(np.clip(v, 0, 255).astype(np.uint8)).save(path, quality=88, method=5)
    return tall


# close-ups that open the ground itself: what stood on it there is gone while they show, and its lights with it
PITS = ("underpit",)
# where a way out of such a city climbs to the surface: x, y, x, y on the grid. Its lamps are the city's however near the top
WAYS = {"underpit": (75.62, 20.7, 76.26, 21.2)}


def opened(folder, city):
    """How solid a close-up's picture is at a spot of the map, 0 to 1, from its packed pieces."""
    from PIL import Image
    piece, scale = city["piece"], city["pixels"][0] / city["w"]; got = {}
    def at(x, y):
        x, y = (x * 512 - city["x"]) * scale, (y * 512 - city["y"]) * scale; k = (int(x // piece), int(y // piece))
        if list(k) not in city["pieces"]: return 0.0
        if k not in got: got[k] = Image.open(folder / city["folder"] / f"{k[0]}_{k[1]}.webp").convert("RGBA").getchannel("A")
        x, y = int(x - k[0] * piece), int(y - k[1] * piece)
        return got[k].getpixel((x, y)) / 255 if x < got[k].width and y < got[k].height else 0.0
    return at


def covered(out, folder, cities):
    """Takes the lights that go with the ground of each pit out of the lists: {pit: [[kind, x, y, reach, strength], ...]}."""
    gone = {}
    for c in cities:
        if c["name"] not in PITS: continue
        at = opened(folder, c)
        for kind, rows_ in out.items():
            if kind in ("inside", "gone", "falls", "spray", "smoke"): continue
            gone.setdefault(c["name"], []).extend([kind, *q] for q in rows_ if at(q[0], q[1]) > 0.5); out[kind] = [q for q in rows_ if at(q[0], q[1]) <= 0.5]
    return gone


def gathered(export, table, lean, continents, cities=(), grown=()):
    """Every light in the picture: {kind: [[x, y, reach, strength], ...]}, x and y in grid tiles down the leaning page; and
    under "inside", for each cut-away city, those under the ground that show when it is open, with their kind first."""
    inside = {}
    folders = {"0": "azeroth", "1": "kalimdor", "2991": "2991"}
    with ProcessPoolExecutor(3) as pool:
        lists = dict(zip(continents, pool.map(continent, [(folders[c], export) for c in continents])))
    out, under = {}, 0
    for c, found in lists.items():
        dx, dy = continents[c]["dx"], continents[c]["dy"]
        for kind, x, y, z, reach, strong, indoors in found:
            x, y = x + dx, y + dy; i, j = int(x * lean["steps"]), int(y * lean["steps"])
            way = indoors and c == "0" and any(c_["name"] in WAYS and WAYS[c_["name"]][0] < x < WAYS[c_["name"]][2] and WAYS[c_["name"]][1] < y < WAYS[c_["name"]][3] for c_ in cities)
            if way:                                      # (its last stretch is drawn lower, down to the halls' floor: lifted() in blend_render.py)
                on = min(1, max(0, (WAYS["underpit"][2] - x) * TILE / 150)); z = -53 + (z + 53) * on * on * (3 - 2 * on)
            if not (0 <= i < table.shape[1] and 0 <= j < table.shape[0]):
                continue
            if way or z < table[max(0, j - 1):j + 2, max(0, i - 1):i + 2].min() - 14:
                v = (y - z * lean["rise"]) * lean["cos"]; under += 1
                for c_ in cities:                        # (in 512 px a tile, as cities.json has them)
                    if c_["x"] < x * 512 < c_["x"] + c_["w"] and c_["y"] < v * 512 < c_["y"] + c_["h"]:
                        inside.setdefault(c_["name"], []).append([kind, round(x, 4), round(v, 4), reach, strong])
                continue
            # one behind walls lights them from within: a little of it comes out, over a small yard
            row = [round(x, 4), round((y - z * lean["rise"]) * lean["cos"], 4), round(reach * (.7 if indoors else 1), 1), round(strong * (.6 if indoors else 1), 2)]
            out.setdefault(kind, []).append(row)
    # several lamps in one spot are one light (a chandelier's, a stand of candles)
    for kind, rows_ in out.items():
        kept = {}
        for q in rows_:
            at = (round(q[0] * TILE / 4), round(q[1] * TILE / 4)); o = kept.get(at)
            if not o:
                kept[at] = q
            else:
                o[2] = max(o[2], q[2]); o[3] = round(min(1.2, max(o[3], q[3]) + .1), 2)
        out[kind] = sorted(kept.values())
    out["inside"] = inside; out["falls"], out["spray"] = falling(export, table, lean, continents, grown)
    print("inside:", {k: len(v) for k, v in inside.items()}); print("lights:", {k: len(v) for k, v in out.items()}, "; left out under the ground:", under)
    return out


def heights(path, lean):
    from PIL import Image
    a = np.asarray(Image.open(path)).astype(np.float32); return (a[..., 0] * 256 + a[..., 1]) / lean["fine"] - lean["low"]


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); to = Path(sys.argv[3]); up = heights(sys.argv[1], w["lean"]); there = to.parent / "cities.json"
    # our own forests (notes.py's forest.json, in the map's grid; ours here starts at the picture's corner)
    f = Path(os.environ.get("RELIEF_FOREST", "")); grown = [(c["x"] + 17, c["y"] + 6, c["r"]) for c in json.loads(f.read_text()) if not c.get("erase") and not c.get("clear")] if f.is_file() else ()
    slopes(up, w["lean"], to.parent / "slopes.webp")
    cities_ = json.loads(there.read_text()) if there.exists() else ()
    all_ = gathered(Path(os.environ["RELIEF_EXPORT"]).as_posix(), up, w["lean"], w["continents"], cities_, grown); all_["gone"] = covered(all_, to.parent, cities_)
    print("gone with the ground:", {k: len(v) for k, v in all_["gone"].items()}); to.write_text(json.dumps(all_, separators=(",", ":")))
