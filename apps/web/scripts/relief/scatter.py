"""Trees and rocks for our filled land (outside every zone), so it looks like the land beside it from above: the game's
own models, each chosen from those the nearest game land uses (Elwynn's oaks by Elwynn, Duskwood's dead trees by
Duskwood), on our filled land. Trees stand in forest patches with clearings, on gentle ground; rocks on the steeper. Where and what is
fixed to the world, so blocks agree. Writes fill_ModelPlacementInformation.csv in wow.export's format (ModelFile an
absolute path), for blend_render.py's "extra_csv".
Usage: python scatter.py folder x y n export_folder   (the block blend_prep.py made for x y n)"""
import sys
ARGS = sys.argv[1:]
import csv, json, math, os
from pathlib import Path
import numpy as np
from PIL import Image
import bounds

TILE = 533.33333
import cont
DX, DY = cont.DX, cont.DY
VEG = ("tree", "bush", "shrub", "canopy", "fern", "palm", "willow", "foliage", "plant", "pine", "oak")
TREE = ("tree", "canopy", "pine", "oak", "palm", "willow")
ROCK = ("rock", "boulder")
NOT_ROCK = ("anvil", "tomb", "wall", "mound", "pile", "fence", "gate", "statue", "altar", "rune")
FOREST_STEP = 13.0       # yards between the large trees of a painted forest
MAX_WIDE = {"tree": 60.0, "bush": 15.0, "rock": 40.0}   # yards across: larger models are not scattered
SMALL_TREE = 30.0          # yards across: the most a tree of the ordinary scatter may be (painted forest takes up to 60)
SMALL = ("grass", "seaweed", "lilypad", "reed", "flower", "butterfl", "firefl", "mushroom", "detail", "lamp", "post",
         "torch", "sign", "banner", "brazier", "fence", "lantern", "candle", "supplies", "crate", "fallen", "stump", "log",
         "roots", "trunk", "branch", "lillypad")    # (roots: Feralas's lie flat and are the widest "trees" about)

_leafy = {}


def leafy(path):
    """A model whose textures are mostly green leaves with cut-out edges (Forever's trees have only numbers for names)."""
    if path in _leafy:
        return _leafy[path]
    found = False
    meta = os.path.splitext(path)[0] + ".json"
    if os.path.exists(meta):
        for t in json.load(open(meta, encoding="utf-8")).get("textures", []):
            png = os.path.normpath(os.path.join(os.path.dirname(path), t.get("fileNameExternal", "")))
            if not png.lower().endswith(".png") or not os.path.exists(png):
                continue
            im = np.asarray(Image.open(png).convert("RGBA").resize((64, 64))).astype(np.float32)
            seen = im[..., 3] >= 128
            if seen.any() and (im[..., 3] < 128).mean() > 0.15:
                r, g, b = (im[..., k][seen].mean() for k in range(3))
                if g > r * 0.95 and g > b:
                    found = True
                    break
    _leafy[path] = found
    return found


_wide = {}


def wide(path):
    """A model's largest size across the ground (yards, unscaled), from its OBJ's corners."""
    if path not in _wide:
        lo, hi = [1e9] * 3, [-1e9] * 3
        try:
            for line in open(path):
                if line.startswith("v "):
                    v = line.split()
                    for k in (0, 2):                         # x and z: the model's ground plane (y is up)
                        q = float(v[k + 1]); lo[k] = min(lo[k], q); hi[k] = max(hi[k], q)
        except OSError:
            pass
        _wide[path] = max(0.0, hi[0] - lo[0], hi[2] - lo[2])
    return _wide[path]


def kind(path):
    name = os.path.basename(path).lower()
    if any(k in name for k in SMALL):
        return None
    k = kind_(path, name)
    # Forever's great trees (Elwynn's are over 100 yards across) read as blobs over everything when scattered
    if k and wide(path) > MAX_WIDE[k]:
        return None
    return k


def kind_(path, name):
    if any(k in name for k in TREE) or (not any(k in name for k in VEG + ROCK) and leafy(path)):
        return "tree"
    if any(k in name for k in ROCK) and not any(k in name for k in NOT_ROCK):
        return "rock"
    if any(k in name for k in ("bush", "shrub")):
        return "bush"
    return None


def samples(export, x0, y0, tiles, weight):
    """The game's own trees and rocks placed on its own land round the block: (east, north, kind, model path)."""
    out = []
    c0, r0 = x0 - DX, y0 - DY
    # two tiles round the block: its neighbours choose from much the same trees, so the kind does not change at its edge
    for j in range(-2, tiles + 2):
        for i in range(-2, tiles + 2):
            f = Path(export) / "maps" / cont.MAP / f"adt_{c0 + i}_{r0 + j}_ModelPlacementInformation.csv"
            if not f.exists():
                continue
            for row in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
                if row["Type"] != "m2":
                    continue
                path = os.path.normpath(os.path.join(f.parent, row["ModelFile"]))
                k = kind(path)
                if not k:
                    continue
                e = float(row["PositionX"]) - c0 * TILE
                n = -(float(row["PositionZ"]) - r0 * TILE)
                pi, pj = int(e / TILE * 512), int(-n / TILE * 512)
                # on our own land already: not the game's choice (known only inside this block, so a painted forest,
                # which must choose alike in every block, takes them all)
                ours = 0 <= pi < weight.shape[1] and 0 <= pj < weight.shape[0] and weight[pj, pi] > 0.3
                out.append((e, n, k, path, ours))
    return out


def main():
    folder, x, y, n, export = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3]), ARGS[4]
    tiles = n + 2
    x0, y0 = x - 1, y - 1
    weight = np.asarray(Image.open(folder / "weight.png").convert("L")).astype(np.float32) / 255
    H = np.load(folder / ("heights_fine.npy" if (folder / "heights_fine.npy").exists() else "heights.npy")).astype(np.float64)
    W = np.load(folder / "water.npy")
    N = H.shape[0]
    cell = TILE * tiles / (N - 1)
    every = samples(export, x0, y0, tiles, weight)
    found = [s for s in every if not s[4]]
    # (Forever's great trees, numbers for names under models/unknown, stood as hollow shells: only small ones of them)
    usable = lambda s: s[2] == "tree" and not ("unknown" in s[3].lower() and wide(s[3]) > SMALL_TREE)
    big_trees = [s for s in every if usable(s)]
    trees = [s for s in found if usable(s) and wide(s[3]) <= SMALL_TREE] or [s for s in found if usable(s)]
    rocks = [s for s in found if s[2] == "rock"]
    bushes = [s for s in found if s[2] == "bush"]
    print(len(trees), "trees,", len(rocks), "rocks and", len(bushes), "bushes of the game's own round about")
    if not trees and not rocks:
        return

    def nearest(pool, e, nn, rng):
        arr = np.array([(p[0], p[1]) for p in pool])
        d = np.hypot(arr[:, 0] - e, arr[:, 1] - nn)
        near = np.argsort(d)[:16]
        return pool[int(rng.choice(near))][3]

    _pools = {}

    def biggest(pool, e, nn, rng):
        """One of the larger of the trees the game grows nearest: a painted forest's should close over the ground
        (big wide crowns, Jordan's pick over trees of an ordinary size)."""
        if id(pool) not in _pools:
            _pools[id(pool)] = (np.array([(p[0], p[1]) for p in pool]), np.array([wide(p[3]) for p in pool]))
        arr, widths = _pools[id(pool)]
        # Weighted by width over all the game's trees within reach, falling off over about 250 yards, so one wood
        # blends into the next: the widest few of the nearest switched all at once where a wider kind came into reach,
        # and even the nearest 200 lie within a hundred yards where the game's trees stand thick (Tirisfal's met the
        # Plaguelands', Alterac's pines Hillsbrad's oaks, along a tile's edge).
        d = np.hypot(arr[:, 0] - e, arr[:, 1] - nn)
        near = np.nonzero(d < 1000)[0]
        if not len(near):
            near = np.argsort(d)[:32]
        w = (widths[near] ** 2 + 1e-6) * np.exp(-d[near] / 250.0)
        return pool[int(rng.choice(near, p=w / w.sum()))][3]

    # where to grow: our filled land (engine.wild_mask's, which also checks the ground looks like the game's placeholder;
    # the zones' outlines alone have gaps, a strip across Elwynn among them)
    grow = weight
    gy, gx = np.gradient(H, cell)
    slope = np.hypot(gx, gy)
    # a grove on ground unfinished.py filled (its grove.png): how thick the trees stand
    grove = np.asarray(Image.open(folder / "grove.png")) if (folder / "grove.png").exists() else None
    # (in the south of Stormwind, filled.npy's 255, Elwynn's own trees, and no painted forest: that was there to hide the pit)
    filled = np.load(folder / "filled.npy") if grove is not None and (folder / "filled.npy").exists() else None
    elwynn = {k: next((s[3] for s in every if s[2] == "tree" and os.path.basename(s[3]).lower() == k + ".obj"), None) for k in ("elwynntreecanopy04", "elwynntreemid01", "elwynnpine01")}
    elwynn["elwynnbush09"] = next((s[3] for s in every if os.path.basename(s[3]).lower() == "elwynnbush09.obj"), None); elwynn["elwynncliffrock01"] = next((s[3] for s in every if os.path.basename(s[3]).lower() == "elwynncliffrock01.obj"), None)
    rows, ours = [], []                                      # (ours: the south's, which no note about painted forest thins out)
    step = 7.0                                               # yards between possible trees
    size = TILE * tiles
    k = 0
    for gyi in np.arange(step / 2, size, step):
        for gxi in np.arange(step / 2, size, step):
            # world-fixed jitter and choices, so a spot gets the same tree in every block
            wx, wy = (x0 * TILE + gxi), (y0 * TILE + gyi)
            seed = int(abs(wx * 73856093) + abs(wy * 19349663)) % (2 ** 31)
            rng = np.random.default_rng(seed)
            e = gxi + rng.uniform(-0.45, 0.45) * step
            nn = -(gyi + rng.uniform(-0.45, 0.45) * step)
            pi, pj = int(e / TILE * 512), int(-nn / TILE * 512)
            if not (0 <= pi < grow.shape[1] and 0 <= pj < grow.shape[0]):
                continue
            if grove is not None and trees and (thick := grove[min(grove.shape[0] - 1, int(-nn / cell)), min(grove.shape[1] - 1, int(e / cell))]):
                ci, cj = min(N - 1, int(round(e / cell))), min(N - 1, int(round(-nn / cell)))
                if filled is not None and filled[cj, ci] == 255 and all(elwynn.values()):
                    # a wood, its edge, a glade or the foot of the wall: how often each plant stands in a spot, and its least and most size
                    t = thick / 255; low = bounds.fbm(np.array([wx / TILE * 26.0]), np.array([wy / TILE * 26.0]), 2, 907)[0] > 0.05          # (bushes keep together)
                    big, mid, bush = ("elwynntreecanopy04", .28, .55), ("elwynntreemid01", 1.0, 1.9), ("elwynnbush09", 1.1, 2.2); small = ("elwynntreecanopy04", .10, .18)
                    kinds = [(.03 + .14 * low, *bush), (.02 + .08 * low, *small)] if thick < 2 else [(.29, *big), (.12, *mid), (.10, *bush), (.10, *small)] if t > .66 else [(.05, *big), (.15, *mid), (.08 + .15 * low, *bush), (.08 + .12 * low, *small)] if t > .36 \
                        else [(.010, *big), (.035, *mid), (.01 + .09 * low, *bush), (.02 + .07 * low, *small), (.006, "elwynncliffrock01", .2, .4)]
                    u = rng.random(); pick = next((kd for i_, kd in enumerate(kinds) if u < sum(q[0] for q in kinds[:i_ + 1])), None)
                    if slope[cj, ci] < 0.9 and pick:
                        ours.append([elwynn[pick[1]], f"{e + (x0 - DX) * TILE:.3f}", f"{H[cj, ci] - 0.5:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                                     "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{rng.uniform(pick[2], pick[3]):.3f}", "0", "m2", "0", "0", ""])
                        k += 1
                    continue
                if slope[cj, ci] < 0.6 and rng.random() < thick / 255 * 0.3:
                    rows.append([nearest(trees, e, nn, rng), f"{e + (x0 - DX) * TILE:.3f}", f"{H[cj, ci] - 0.5:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                                 "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{rng.uniform(0.35, 0.6):.3f}", "0", "m2", "0", "0", ""])
                    k += 1
                continue
            ci, cj = int(round(e / cell)), int(round(-nn / cell))
            if not (0 <= ci < N and 0 <= cj < N):
                continue
            if grow[pj, pi] < 0.35:
                continue                                     # the game's own land
            edge = np.clip((grow[pj, pi] - 0.35) / 0.5, 0, 1)          # thinning out towards the game's own land
            ci, cj = int(round(e / cell)), int(round(-nn / cell))
            if not (0 <= ci < N and 0 <= cj < N):
                continue
            wi, wj = min(W.shape[1] - 1, int(e / TILE * 128)), min(W.shape[0] - 1, int(-nn / TILE * 128))
            if np.isfinite(W[wj, wi]):
                continue                                     # water
            s = slope[cj, ci]
            # woods and clearings: a broad pattern for where woods stand, a finer one for glades within them
            forest = bounds.fbm(np.array([wx / TILE * 1.6]), np.array([wy / TILE * 1.6]), 4, 271)[0] * 0.5 + 0.5
            glade = bounds.fbm(np.array([wx / TILE * 7.0]), np.array([wy / TILE * 7.0]), 3, 613)[0] * 0.5 + 0.5
            u = rng.random()
            wood = np.clip((forest - 0.44) / 0.12, 0, 1) * np.clip((glade - 0.3) / 0.12, 0, 1)
            if trees and s < 1.1 and u < wood * (1 - (s / 1.1) ** 2) * 0.8 * edge ** 1.5:
                model = nearest(trees, e, nn, rng); sc = rng.uniform(0.8, 1.3)
            elif rocks and s > 0.6 and u < (0.01 + 0.025 * min(1, (s - 0.6) / 0.6)) * edge:
                model = nearest(rocks, e, nn, rng); sc = rng.uniform(0.6, 1.3)
            elif bushes and s < 0.7 and u < 0.16 * edge * (1 - wood) * np.clip((forest - 0.3) / 0.2, 0, 1):
                model = nearest(bushes, e, nn, rng); sc = rng.uniform(1.2, 2.2)
            else:
                continue
            h = H[cj, ci] - 0.5
            rows.append([model, f"{e + (x0 - DX) * TILE:.3f}", f"{h:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                         "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{sc:.3f}", "0", "m2", "0", "0", ""])
            k += 1
    if filled is not None: slope = np.where(filled >= 200, 99.0, slope)
    # Forest painted on the map (RELIEF_FOREST: notes.py's forest.json, circles on the ground in grid tiles): large
    # trees close together, on any land, the game's too, so the ground under them does not show.
    fp = os.environ.get("RELIEF_FOREST")
    if big_trees and fp and os.path.exists(fp):
        circles = [c for c in json.load(open(fp)) if x0 - 1 < c["x"] < x0 + tiles + 1 and y0 - 1 < c["y"] < y0 + tiles + 1]
        # notes marked "clear" take every painted forest's trees off their area (trees too big over buildings, note 36)
        clear = np.array([(c["x"], c["y"], c["r"]) for c in circles if c.get("clear") and not c["erase"]]).reshape(-1, 3)
        circles = [c for c in circles if not c.get("clear")]
        # notes whose trees come from elsewhere in the game ("from": patterns in the export, Redridge's round crowns where
        # Ashenvale's stood as a dark hole beside the desert) have a pass of their own, sized and spaced for them
        chosen = [c for c in circles if c.get("from") and not c["erase"]]
        circles = [c for c in circles if not c.get("from") or c["erase"]]
        # notes asking for a denser wood of bigger trees ("dense": how many times closer, "big": how much larger) have a
        # pass of their own on a finer grid, without clearings; the ordinary pass leaves their circles to it
        # ("steep": the most slope its trees may stand on, more than the usual 2.5 for a cliff's shadow to cover)
        thick = np.array([(c["x"], c["y"], c["r"], c.get("dense", 1), c.get("big", 1), c["note"], c.get("steep", 2.5)) for c in circles
                          if not c["erase"] and c.get("dense", 1) > 1]).reshape(-1, 7)
        paint = np.array([(c["x"], c["y"], c["r"], c["note"]) for c in circles if not c["erase"] and c.get("dense", 1) <= 1]).reshape(-1, 4)
        rub = np.array([(c["x"], c["y"], c["r"], c["note"]) for c in circles if c["erase"]]).reshape(-1, 4)

        # notes naming the trees they want ("only": pieces of the models' names): the widest trees within reach were
        # Ashenvale's dark pines in Orgrimmar (note 45), where Durotar's own belong
        only = {c["note"]: tuple(c["only"]) for c in circles if c.get("only")}
        pools = {}

        def pool(notes):
            """The trees to choose from where these notes paint: all, or those the first note that names any names."""
            names = next((only[i] for i in sorted(set(notes.tolist())) if i in only), None)
            if names not in pools:
                pools[names] = [s for s in big_trees if names is None
                                or any(k in os.path.basename(s[3]).lower() for k in names)] or big_trees
            return pools[names]

        def rubbed(tx, ty, notes):
            """Erased by every note that paints here: a note's erase strokes take out its own forest only (#2's once
            cleared #25's)."""
            if not len(rub):
                return False
            by = set(rub[(rub[:, 0] - tx) ** 2 + (rub[:, 1] - ty) ** 2 <= rub[:, 2] ** 2, 3].tolist())
            return bool(by) and set(notes.tolist()) <= by
        planted = 0
        ordinary = len(rows)                                 # the rows before this are the ordinary scatter's
        if len(thick):
            fstep = FOREST_STEP / float(thick[:, 3].max())
            for gyi in np.arange(fstep / 2, size, fstep):
                for gxi in np.arange(fstep / 2, size, fstep):
                    wx, wy = (x0 * TILE + gxi), (y0 * TILE + gyi)
                    rng = np.random.default_rng(int(abs(wx * 61740361) + abs(wy * 15485863)) % (2 ** 31))
                    e = gxi + rng.uniform(-0.4, 0.4) * fstep
                    nn = -(gyi + rng.uniform(-0.4, 0.4) * fstep)
                    tx, ty = x0 + e / TILE, y0 - nn / TILE
                    hit = (thick[:, 0] - tx) ** 2 + (thick[:, 1] - ty) ** 2 <= thick[:, 2] ** 2
                    if not hit.any() or rubbed(tx, ty, thick[hit, 5]):
                        continue
                    ci, cj = int(round(e / cell)), int(round(-nn / cell))
                    if not (0 <= ci < N and 0 <= cj < N):
                        continue
                    wi, wj = min(W.shape[1] - 1, int(e / TILE * 128)), min(W.shape[0] - 1, int(-nn / TILE * 128))
                    if np.isfinite(W[wj, wi]) or slope[cj, ci] > float(thick[hit, 6].max()):
                        continue
                    model = biggest(pool(thick[hit, 5]), e, nn, rng); sc = rng.uniform(1.2, 1.7) * float(thick[hit, 4].max())
                    rows.append([model, f"{e + (x0 - DX) * TILE:.3f}", f"{H[cj, ci] - 0.5:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                                 "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{sc:.3f}", "0", "m2", "0", "0", ""])
                    planted += 1
        if len(paint):
            fstep = FOREST_STEP
            for gyi in np.arange(fstep / 2, size, fstep):
                for gxi in np.arange(fstep / 2, size, fstep):
                    wx, wy = (x0 * TILE + gxi), (y0 * TILE + gyi)
                    rng = np.random.default_rng(int(abs(wx * 83492791) + abs(wy * 297121507)) % (2 ** 31))
                    e = gxi + rng.uniform(-0.4, 0.4) * fstep
                    nn = -(gyi + rng.uniform(-0.4, 0.4) * fstep)
                    tx, ty = x0 + e / TILE, y0 - nn / TILE
                    d2 = (paint[:, 0] - tx) ** 2 + (paint[:, 1] - ty) ** 2
                    inside = (d2 <= paint[:, 2] ** 2).any()
                    if not inside or rubbed(tx, ty, paint[d2 <= paint[:, 2] ** 2, 3]):
                        continue
                    # a wood, not a carpet: clearings where a fine pattern dips, and thinner towards the paint's edge
                    # (well inside a circle counts as deep), so it does not end in a wall
                    deep = (d2 <= (paint[:, 2] * 0.55) ** 2).any()
                    glade = bounds.fbm(np.array([wx / TILE * 6.0]), np.array([wy / TILE * 6.0]), 3, 617)[0] * 0.5 + 0.5
                    keep = np.clip((glade - 0.28) / 0.14, 0, 1) * (1.0 if deep else 0.45)
                    if rng.random() > keep:
                        continue
                    ci, cj = int(round(e / cell)), int(round(-nn / cell))
                    if not (0 <= ci < N and 0 <= cj < N):
                        continue
                    wi, wj = min(W.shape[1] - 1, int(e / TILE * 128)), min(W.shape[0] - 1, int(-nn / TILE * 128))
                    if np.isfinite(W[wj, wi]) or slope[cj, ci] > 2.5:
                        continue
                    model = biggest(pool(paint[d2 <= paint[:, 2] ** 2, 3]), e, nn, rng); sc = rng.uniform(1.2, 1.7)
                    rows.append([model, f"{e + (x0 - DX) * TILE:.3f}", f"{H[cj, ci] - 0.5:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                                 "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{sc:.3f}", "0", "m2", "0", "0", ""])
                    planted += 1
        if chosen:
            at = np.array([(c["x"], c["y"], c["r"], c["note"], c.get("big", 1), c.get("steep", 2.5)) for c in chosen])
            kinds = {c["note"]: sorted(str(p) for q in c["from"] for p in Path(export).glob(q)) for c in chosen}
            fstep = TILE / 32                                # (a whole number of steps a tile: blocks agree where they meet)
            for gyi in np.arange(fstep / 2, size, fstep):
                for gxi in np.arange(fstep / 2, size, fstep):
                    wx, wy = (x0 * TILE + gxi), (y0 * TILE + gyi)
                    rng = np.random.default_rng(int(abs(round(wx * 10) * 7349) + abs(round(wy * 10) * 9151)) % (2 ** 31))
                    e, nn = gxi + rng.uniform(-0.4, 0.4) * fstep, -(gyi + rng.uniform(-0.4, 0.4) * fstep)
                    tx, ty = x0 + e / TILE, y0 - nn / TILE
                    hit = at[(at[:, 0] - tx) ** 2 + (at[:, 1] - ty) ** 2 <= at[:, 2] ** 2]
                    if not len(hit) or rubbed(tx, ty, hit[:, 3]) or not kinds[int(hit[0, 3])]:
                        continue
                    ci, cj = int(round(e / cell)), int(round(-nn / cell))
                    if not (0 <= ci < N and 0 <= cj < N):
                        continue
                    wi, wj = min(W.shape[1] - 1, int(e / TILE * 128)), min(W.shape[0] - 1, int(-nn / TILE * 128))
                    if np.isfinite(W[wj, wi]) or slope[cj, ci] > hit[:, 5].max():
                        continue
                    those = kinds[int(hit[0, 3])]; model = those[int(rng.integers(len(those)))]
                    sc = rng.uniform(28, 42) * hit[0, 4] / max(wide(model), 1)          # crowns this many yards across
                    rows.append([model, f"{e + (x0 - DX) * TILE:.3f}", f"{H[cj, ci] - 0.5:.3f}", f"{(y0 - DY) * TILE - nn:.3f}",
                                 "0", f"{rng.uniform(0, 360):.2f}", "0", "", f"{sc:.3f}", "0", "m2", "0", "0", ""])
                    planted += 1
        # under painted forest, only its trees: the small rocks and bushes scattered there before are taken out
        every_paint = np.vstack([paint[:, :3], thick[:, :3], np.array([(c["x"], c["y"], c["r"]) for c in chosen]).reshape(-1, 3)])
        if len(every_paint):
            def under(r_):
                tx, ty = x0 + (float(r_[1]) - (x0 - DX) * TILE) / TILE, y0 + ((float(r_[3]) - (y0 - DY) * TILE)) / TILE
                return ((every_paint[:, 0] - tx) ** 2 + (every_paint[:, 1] - ty) ** 2 <= every_paint[:, 2] ** 2).any()
            before = len(rows)
            rows[:] = [r_ for i_, r_ in enumerate(rows) if i_ >= ordinary or not under(r_)]
            k -= before - len(rows)
            # (fewer ordinary rows now: counted as before, the first of the painted trees passed for ordinary ones and
            # no clear note could take them out, note 46)
            ordinary -= before - len(rows)
        if len(clear):
            def cleared(r_):
                # a tree whose crown reaches in counts, not only one standing inside: #26's big crowns, standing
                # just outside, still spread over the buildings #36 cleared
                tx, ty = x0 + (float(r_[1]) - (x0 - DX) * TILE) / TILE, y0 + ((float(r_[3]) - (y0 - DY) * TILE)) / TILE
                crown = wide(r_[0]) * float(r_[8]) / 2 / TILE
                return ((clear[:, 0] - tx) ** 2 + (clear[:, 1] - ty) ** 2 <= (clear[:, 2] + crown) ** 2).any()
            before = len(rows)
            rows[:] = [r_ for i_, r_ in enumerate(rows) if i_ < ordinary or not cleared(r_)]
            planted -= before - len(rows)
        print("forest painted on the map:", planted, "large trees")
        k += planted
    if (folder / "courts.json").exists() and filled is not None:          # (between a city's houses: unfinished.py has chosen each spot)
        ours += [[elwynn[n_], f"{e_:.3f}", f"{h_:.3f}", f"{z_:.3f}", "0", f"{t_:.2f}", "0", "", f"{s_:.3f}", "0", "m2", "0", "0", ""] for n_, e_, h_, z_, s_, t_ in json.load(open(folder / "courts.json")) if elwynn.get(n_)]
    rows += ours
    with open(folder / "fill_ModelPlacementInformation.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["ModelFile", "PositionX", "PositionY", "PositionZ", "RotationX", "RotationY", "RotationZ", "RotationW",
                    "ScaleFactor", "ModelId", "Type", "FileDataID", "DoodadSetIndexes", "DoodadSetNames"])
        w.writerows(rows)
    print("fill_ModelPlacementInformation.csv:", k, "trees and rocks placed on our land")


if __name__ == "__main__":
    main()
