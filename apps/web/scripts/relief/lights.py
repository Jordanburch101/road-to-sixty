"""Everything that gives light at night in the game's world, for the map's own night: each campfire, torch, lantern and
glowing plant the game places, in the open and in its buildings, with where it stands in the leaning picture; and what moves
in the air by day too (chimney smoke). Written small: lamps-3.json, a list a kind.

    python lights.py HEIGHTS_PNG RELIEF_JSON OUT/lamps-3.json     (RELIEF_EXPORT as for the renders; run by webworld.py)

Beside it goes slopes.webp, how the ground slopes, for the moon and the lamps to fall on.

From wow.export's placement lists, as blend_render.py places the same models. What stands far under the ground (a city in a
mountain, a cave) is left out: its light does not reach the map.

Each has the colour the game gives it (glows.py), as a number into the file's "colours", -1 where the game says nothing and
its kind's own will do: Duskwood's lamps are a ghost's pale green among orange torches."""
import csv, glob, json, math, os, re, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
import glows, roofs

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


def file(path, row):
    """The model a placement list's row names."""
    return os.path.normpath(os.path.join(os.path.dirname(path), row["ModelFile"].replace("\\", "/")))


def continent(job):
    """[kind, east, south (game tiles), height, reach, strength, indoors, where its flame is
    (yards), colour, model] of a continent's lights; and its buildings, each
    (model, turn and size, place)."""
    folder, export = job; props_, own, walls = {}, {}, []
    out, seen, inside, stands, built, things = [], set(), {}, {}, [], []
    for path in glob.glob(f"{export}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
        for r in rows(path):
            if r["Type"] not in ("m2", "wmo") or (r["Type"], r["ModelId"]) in seen:
                continue
            seen.add((r["Type"], r["ModelId"]))
            at = np.array([float(r["PositionX"]), -float(r["PositionZ"]), float(r["PositionY"])]); s = float(r["ScaleFactor"] or 1)
            if r["Type"] == "m2":
                k = named(r["ModelFile"]); things.append((at, 0))
                if k:
                    M = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"]))) * s
                    out.append((k[0], at[0] / TILE, -at[1] / TILE, at[2] + 2, k[1] * min(1.6, max(.6, s)), k[2], 0, at + M @ roofs.flame(file(path, r)), glows.carried(int(r["FileDataID"])), r["FileDataID"]))
                continue
            model = file(path, r)
            if model not in inside:
                props = os.path.splitext(model)[0] + "_ModelPlacementInformation.csv"; inside[model], props_[model] = [], []
                if os.path.exists(props):
                    for p in rows(props):
                        k = named(p["ModelFile"]); at_ = np.array([float(p["PositionX"]), float(p["PositionY"]), float(p["PositionZ"])])
                        props_[model].append(at_)
                        if k:
                            inside[model].append((k, p["FileDataID"], at_, at_ + roofs.spun(*(float(p["Rotation" + a]) for a in "WXYZ")) @ roofs.flame(file(props, p)) * float(p["ScaleFactor"] or 1)))
                stands[model] = os.path.exists(model); own[model] = glows.built(int(r["FileDataID"] or 0))
            if inside[model] or stands[model] or own[model]:
                M = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"]))) * s
                if stands[model]:
                    built.append((model, M, at))
                things += [(at + M @ p, 1) for p in props_[model]]; walls += [(at + M @ p, colour, far * s, strong) for p, colour, far, strong in own[model]]
                for (kind, reach, strong), id_, p, f in inside[model]:
                    q = at + M @ p; out.append((kind, q[0] / TILE, -q[1] / TILE, q[2], reach, strong, 1, at + M @ f, glows.carried(int(id_ or 0)), id_))
    # The lights the game sets down itself: a lamp of ours beside one takes its colour, and one with no lamp is a light too, as
    # nearly all of Zephras Isle's are (their models have no name to know them by). Its flame shows if something stands there
    placed = glows.placed(folder); near = glows.Near([q[0] for q in placed])
    placed = [(*q, 0) for q in placed] + [(*q, 1) for q in walls if near.find(q[0], 4.0) is None]; near = glows.Near([q[0] for q in placed]); lamps = [k for k, q in enumerate(out) if q[0] not in ("smoke", "storm")]; learned = {}
    for k in lamps:
        i = near.find(out[k][7], 5.0)
        if i is not None:
            learned.setdefault(out[k][9], []).append(placed[i][1]); out[k] = (*out[k][:8], placed[i][1], out[k][9])
    ours, stood = glows.Near([out[k][7] for k in lamps]), glows.Near([t[0] * (1, 1, 0) for t in things])
    for p, colour, far, strong, room in placed:
        if ours.find(p, 5.0) is None:
            i = stood.find(p * (1, 1, 0), 2.5)               # (a post stands well under its lamp)
            i = i if i is not None and -3 < p[2] - things[i][0][2] < 14 else None
            out.append(("glow" if i is not None else "haze", p[0] / TILE, -p[1] / TILE, p[2], round(min(28, max(6, far * 1.15)), 1), min(1., max(.25, strong * .75)), max(room, things[i][1] if i is not None else 0), p, colour, ""))
    return out, built, learned


# cities whose streets are lit by lamps alone, brighter than the lamps are elsewhere: how much further each reaches, and how
# much stronger it is (Jordan's wish: only Stormwind's Dwarven District, with its braziers, looked lived in).
STREETS = {"stormwind": (1.6, 2.0), "dalaran": (1.35, 1.6)}


def roofed(lists, lean, cities, buried):
    """The lamps a building hides from the map, by continent: {lamp: (where its light comes out and how much, or None, the
    close-up that opens its room and how far down it must come to be in it, or None)}. Those buried are not asked about,
    but for what a close-up might open. And of these the ones no model hides: {lamp: the close-up}."""
    from opened import CITIES
    zones = {}
    for c in CITIES:                                     # (the two pits' lamps lie under the ground, and are told by that)
        if c.get("open") and any(k["name"] == c["name"] for k in cities) and c["name"] not in DUG:
            for m in {z["model"] for z in c["open"] if z.get("model")} or {c["model"]}:
                zones[m.lower()] = (c["name"], c["open"])
    jobs = {}
    for c, (found, built, _) in lists.items():
        P = np.array([q[7] for q in found]); lamps = np.array([q[0] not in ("smoke", "storm") for q in found]) & ~buried[c]
        for model, M, at in built:
            jobs.setdefault(model, []).append((c, M, at, P, lamps))
    todo = []; under = {c: {} for c in lists}; clear = {c: {} for c in lists}; order = sorted(jobs, key=lambda m: -os.path.getsize(m))
    with ProcessPoolExecutor(8) as pool:
        for model, (lo, hi) in zip(order, pool.map(roofs.box, order, chunksize=1)):
            name, mine = os.path.basename(model).lower(), []
            for c, M, at, P, lamps in jobs[model]:
                q = (P - at) @ np.linalg.inv(M).T; near = np.flatnonzero(lamps & (q > lo).all(1) & (q < hi).all(1))
                mine += [(M, at, [(c, int(i), P[i]) for i in near[k:k + 250]]) for k in range(0, len(near), 250)]      # (a city's by the piece: it has thousands)
            if mine:
                many = max(1, sum(len(m[2]) for m in mine) // 250)
                todo += [(model, mine[k::many], math.acos(lean["cos"]), zones.get(name, (None, []))) for k in range(many)]
        for got in pool.map(roofs.hidden, todo, chunksize=1):
            for c, i, out, shows in got:                 # (under two models at once, neither lets its light out)
                if out == "clear":
                    clear[c][i] = shows[0]; continue
                was = under[c].get(i); under[c][i] = (None if was else out, was[1] if was and was[1] else shows)
    return under, clear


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
PITS = ("underpit", "gnomepit", "blackrock")
# and those whose mountain or ground is dug out down to the city: all its lamps show
DUG = ("ironhill", "underpit", "gnomepit", "blackrock")
# where a way out of such a city climbs to the surface: x, y, x, y on the grid. Its lamps are the city's however near the top
WAYS = {"underpit": (75.62, 20.7, 76.26, 21.2)}


def opened(folder, city, dug=False):
    """How solid a close-up's picture is at a spot of the map, 0 to 1, from its packed pieces. Of one that is a whole mountain
    (Blackrock's) only its rooms count, or with dug all the ground that is gone (city.py's "rooms")."""
    from PIL import Image
    if (spots := folder / city["folder"] / "rooms.png").exists():
        a = np.asarray(Image.open(spots).convert("RGB"))[..., 1 if dug else 0] / 255
        def spot(x, y):
            i, j = int((x * 512 - city["x"]) / city["w"] * a.shape[1]), int((y * 512 - city["y"]) / city["h"] * a.shape[0])
            return float(a[j, i]) if 0 <= i < a.shape[1] and 0 <= j < a.shape[0] else 0.0
        return spot
    piece, scale = city["piece"], city["pixels"][0] / city["w"]; got = {}
    def at(x, y):
        x, y = (x * 512 - city["x"]) * scale, (y * 512 - city["y"]) * scale; k = (int(x // piece), int(y // piece))
        if list(k) not in city["pieces"]: return 0.0
        if k not in got: got[k] = Image.open(folder / city["folder"] / f"{k[0]}_{k[1]}.webp").convert("RGBA").getchannel("A")
        x, y = int(x - k[0] * piece), int(y - k[1] * piece)
        return got[k].getpixel((x, y)) / 255 if x < got[k].width and y < got[k].height else 0.0
    return at


def halls(folder, city):
    """For a dug out mountain with rooms at several heights (city.py's "rooms": which of them lies uppermost at each spot), whether a lamp at a spot of the
    map and a height is in one that shows: in it or hung at its very edge, and not in a room that runs on under it (opened.py: "lamps", or "over")."""
    from PIL import Image
    from opened import CITIES
    a = np.asarray(Image.open(folder / city["folder"] / "rooms.png").convert("RGB")); by = {c["name"]: c for c in CITIES}; mine = by[city["name"]]
    low = [mine["height"] + by[n]["look"].get("lamps", by[n]["look"]["over"]) for n in mine["set_in"]]
    def shows(x, y, z):
        u, v = (x * 512 - city["x"]) / city["w"] * a.shape[1], (y * 512 - city["y"]) / city["h"] * a.shape[0]; i, j, r = int(u), int(v), 2          # (a map pixel is a yard here)
        if not (0 <= i < a.shape[1] and 0 <= j < a.shape[0]): return False
        near = a[max(0, j - r):j + r + 1, max(0, i - r):i + r + 1]; jj, ii = np.nonzero((near[..., 0] > 128) & (near[..., 2] > 0)); d = np.hypot(jj + max(0, j - r) - v, ii + max(0, i - r) - u)
        return bool(len(d) and d.min() < 1.7 and z > low[near[jj[d.argmin()], ii[d.argmin()], 2] - 1])
    return shows


def rooms_of(folder, cities):
    """For each city that opens, which of its close-ups shows a spot of the map: {city: (x, y) -> the close-up's name, or None}. A city in quarters
    (quarters.py) is there as "city quarter", each with an outline; the city's own name is its closed picture's, which shows no room."""
    from quarters import within
    alone = {c["name"]: opened(folder, c) for c in cities if not c.get("closer")}; found = {}
    for c in cities:
        if c.get("closer"):
            mine = [q for q in cities if q.get("outline") and q["name"].startswith(c["name"] + " ")]
            found[c["name"]] = lambda x, y, mine=mine: next((q["name"] for q in mine if alone[q["name"]](x, y) > .5 and within((x * 512, y * 512), [tuple(p) for p in q["outline"]])), None)
        elif not c.get("outline"):
            found[c["name"]] = lambda x, y, n=c["name"]: n if alone[n](x, y) > .5 else None
    return found


def covered(out, folder, cities):
    """Takes the lights that go with the ground of each pit out of the lists: {pit: [[kind, x, y, reach, strength], ...]}."""
    gone = {}
    for c in cities:
        if c["name"] not in PITS: continue
        at = opened(folder, c, dug=True)
        for kind, rows_ in out.items():
            if kind in ("inside", "gone", "smoke", "colours"): continue
            gone.setdefault(c["name"], []).extend([kind, *q] for q in rows_ if at(q[0], q[1]) > 0.5); out[kind] = [q for q in rows_ if at(q[0], q[1]) <= 0.5]
    return gone


def gathered(export, table, lean, continents, cities, folder):
    """Every light in the picture: {kind: [[x, y, reach, strength], ...]}, x and y in grid tiles down the leaning page; and
    under "inside", for each city that opens, those under the ground or a roof that show when it is open, with their kind
    first. A light whose flame is out of sight (it comes out by a door, or hung in a roof that is off) has a last 0."""
    inside = {}
    folders = {"0": "azeroth", "1": "kalimdor", "2991": "2991"}
    with ProcessPoolExecutor(3) as pool:
        lists = dict(zip(continents, pool.map(continent, [(folders[c], export) for c in continents])))
    placed, out, under, let = {}, {}, 0, []
    # (a lamp the game sets no light by, whose model carries none: as those of its model that have one, if most of them agree)
    all_ = {}
    for _, _, learned in lists.values():
        for id_, got in learned.items(): all_.setdefault(id_, []).extend(got)
    usual, colours = {}, {}
    for id_, got in all_.items():
        got = np.array(got); mid = np.median(got, 0)
        if len(got) >= 8 and (np.abs(got - mid).max(1) < 60).mean() > .6: usual[id_] = tuple(int(v) for v in mid)
    def coloured(q):
        """The number of the colour a lamp lights the ground in, most of the way to its halo's; and of its flame's, its halo's, or -1."""
        halo = glows.halo(int(q[9])) if q[9] and q[0] != "smoke" else None; c_ = q[8] or usual.get(q[9]) or halo
        if c_ and halo: c_ = [a * .35 + b * .65 for a, b in zip(c_, halo)]
        number = lambda c: colours.setdefault(tuple(min(255, int(round(v / 8)) * 8) for v in c), len(colours)) if c else -1
        return number(c_), number(halo)
    for c, (found, *_) in lists.items():
        dx, dy = continents[c]["dx"], continents[c]["dy"]; here = placed[c] = []
        for _, x, y, z, _, _, indoors, *_ in found:
            x, y = x + dx, y + dy; i, j = int(x * lean["steps"]), int(y * lean["steps"])
            way = indoors and c == "0" and any(c_["name"] in WAYS and WAYS[c_["name"]][0] < x < WAYS[c_["name"]][2] and WAYS[c_["name"]][1] < y < WAYS[c_["name"]][3] for c_ in cities)
            if way:                                      # (its last stretch is drawn lower, down to the halls' floor: lifted() in blend_render.py)
                on = min(1, max(0, (WAYS["underpit"][2] - x) * TILE / 150)); z = -53 + (z + 53) * on * on * (3 - 2 * on)
            on_map = 0 <= i < table.shape[1] and 0 <= j < table.shape[0]
            here.append((x, y, z, on_map, on_map and (way or z < table[max(0, j - 1):j + 2, max(0, i - 1):i + 2].min() - 14)))
    # (under the land of a city that is opened, not dug out as the pits are, a lamp shows only if its own room is: Blackrock's other
    # halls lie under the rock beside its cavern, and all their lamps shone on it)
    rooms_only = [c_ for c_ in cities if c_["name"] not in DUG]
    within = lambda c_, x, y, z: c_["x"] < x * 512 < c_["x"] + c_["w"] and c_["y"] < (y - z * lean["rise"]) * lean["cos"] * 512 < c_["y"] + c_["h"]
    roof, clear = roofed(lists, lean, cities, {c: np.array([not q[3] or bool(q[4]) and not any(within(c_, *q[:3]) for c_ in rooms_only) for q in here]) for c, here in placed.items()}); shown = rooms_of(folder, cities)
    deep = {c_["name"]: halls(folder, c_) for c_ in cities if c_["name"] in DUG and (folder / c_["folder"] / "rooms.png").exists()}
    for c, (found, *_) in lists.items():
        dx, dy = continents[c]["dx"], continents[c]["dy"]
        for n, (lamp, (x, y, z, on_map, buried)) in enumerate(zip(found, placed[c])):
            if not on_map:
                continue
            kind, reach, strong, indoors, (colour, own) = lamp[0], *lamp[4:7], coloured(lamp)
            # what shows of its flame: 0 nothing (a light with nothing there to burn), or its own colour's number and one
            seen = [0] if kind == "haze" else [own + 1] if own >= 0 else []; kind = "glow" if kind == "haze" else kind
            if buried:
                v = (y - z * lean["rise"]) * lean["cos"]; under += 1
                for c_ in cities:                        # (in 512 px a tile, as cities-2.json has them)
                    if c_.get("outline"): continue
                    if not within(c_, x, y, z): continue
                    name = c_["name"]
                    if name not in DUG:
                        own = clear[c].get(n) or ((roof[c].get(n) or (0, 0))[1] or (0, 1))
                        if not (own == c_["name"] or own == (c_["name"], 0)) or not (name := shown[c_["name"]](x, v)): continue
                    far, much = reach, strong
                    if c_["name"] == "gnomepit":         # (the halls past its portal are left out of it; its few lamps light it all)
                        if not shown["gnomepit"](x, v): continue
                        far, much = reach * 2, 1.1
                    if c_["name"] in deep and not deep[c_["name"]](x, v, z): continue       # (only in rooms that show: not the prison's, past the Depths' portal, nor what lies under others)
                    inside.setdefault(name, []).append([kind, round(x, 4), round(v, 4), far, much, colour, *seen])
                continue
            # one that is part of a building stands by its walls: over a smaller yard
            row = [round(x, 4), round((y - z * lean["rise"]) * lean["cos"], 4), round(reach * (.7 if indoors else 1), 1), round(strong * (.6 if indoors else 1), 2), colour, *seen]
            if n in roof[c]:                             # under a roof: it shows where that is taken off, and by the door
                way_out, shows = roof[c][n]
                if shows:
                    name, down = shows; v = round((y - (z - down) * lean["rise"]) * lean["cos"], 4)
                    if name := shown[name](x, v):           # (only where the close-up's picture has the room, not the roof)
                        inside.setdefault(name, []).append([kind, row[0], v, *row[2:5], *([0] if down else seen)])
                elif name := next((k for k, at_ in deep.items() if at_(x, row[1], z)), None):       # (in a tunnel into a dug out mountain, near its mouth: not deep under the land)
                    inside.setdefault(name, []).append([kind, *row[:2], reach, strong, colour, *seen])
                if way_out:
                    (a, b, h), much = way_out
                    let.append([kind, round(a / TILE + dx, 4), round((-b / TILE + dy - h * lean["rise"]) * lean["cos"], 4), round(reach * .5, 1), round(strong * .6 * min(1, .3 + much), 2), colour])
                continue
            out.setdefault(kind, []).append(row)
    # several lamps in one spot are one light (a chandelier's, a stand of candles)
    def one(rows_):
        kept = {}
        for q in rows_:
            at = (round(q[0] * TILE / 4), round(q[1] * TILE / 4)); o = kept.get(at)
            if not o:
                kept[at] = q
            else:
                o[2] = max(o[2], q[2]); o[3] = round(min(1.2, max(o[3], q[3]) + .1), 2)
        return sorted(kept.values())
    out = {kind: one(rows_) for kind, rows_ in out.items()}
    for kind in {q[0] for q in let}:                     # (a last 0: its light only, no flame to be seen)
        out.setdefault(kind, []).extend([*q, 0] for q in one([q[1:] for q in let if q[0] == kind]))
    out["inside"] = inside; out["colours"] = [list(q) for q in colours]
    print("under roofs:", {c: len(v) for c, v in roof.items()}, "; let out by doors:", len(let))
    print("inside:", {k: len(v) for k, v in inside.items()}); print("lights:", {k: len(v) for k, v in out.items()}, "; left out under the ground:", under)
    return out


def brighter(out, cities):
    for c in cities:
        if c["name"] not in STREETS: continue
        far, strong = STREETS[c["name"]]
        for kind in ("lamp", "moon", "torch", "glow"):
            for q in out.get(kind, []):
                if c["x"] < q[0] * 512 < c["x"] + c["w"] and c["y"] < q[1] * 512 < c["y"] + c["h"]:
                    q[2] = round(max(q[2], min(q[2] * far, 22)), 1); q[3] = round(max(q[3], min(q[3] * strong, 1.1)), 2)


def ringed():
    """The violet magic in the ground round Dalaran, a light for each patch of it that shows (ring.json: glow.py's glow.json
    for the city, as places in the leaning picture where that is violet, and how much there is: what runs behind the citadel is out)."""
    return [[x, y, 20, round(.16 + .3 * much, 2)] for x, y, much in json.loads(Path(__file__).with_name("ring.json").read_text())]


def heights(path, lean):
    from PIL import Image
    a = np.asarray(Image.open(path)).astype(np.float32); return (a[..., 0] * 256 + a[..., 1]) / lean["fine"] - lean["low"]


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); to = Path(sys.argv[3]); up = heights(sys.argv[1], w["lean"]); there = to.parent / "cities-2.json"
    slopes(up, w["lean"], to.parent / "slopes.webp")
    cities_ = json.loads(there.read_text()) if there.exists() else ()
    all_ = gathered(Path(os.environ["RELIEF_EXPORT"]).as_posix(), up, w["lean"], w["continents"], cities_, to.parent); brighter(all_, cities_); all_["ring"] = ringed(); all_["gone"] = covered(all_, to.parent, cities_)
    print("gone with the ground:", {k: len(v) for k, v in all_["gone"].items()}); to.write_text(json.dumps(all_, separators=(",", ":")))
