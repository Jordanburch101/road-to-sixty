"""Each city's own picture, sharper than the map's, for the viewer to show over the map close up. The cities under the
ground (Ironforge, the Undercity) are cut away: only the city, its ceilings and near walls seen through, on a slab of
dark rock (blend_render.py's S["city"] with cut); the rest are rendered as the map renders them, at more pixels a tile,
their edges faded so they sit on the map.

A city is found by its WMO in the export's placement lists (its place and its size), or given as a rectangle of game
tiles (Thunder Bluff, built of many models). Its ground is prepared once in work/<name> (kept: a second render skips
it), the render graded as finish.py grades the map, and written to out/cities/<name>.png, with out/cities.js giving
each picture's place on the map picture (its corner and size in the map's pixels at sea level, as continent.py lays
its blocks).

Usage: python city.py work_folder out_folder [name ...] [--px N] [--again]
  RELIEF_EXPORT names the wow.export export; --px the city pictures' pixels a tile (default 1024, 2048 for one cut away); --try only
  looks: a picture in the work folder, the map untouched; --variant opens the buildings a city's variants name;
  --finish grades and lays the last render again; --again prepares
  the ground again."""
import contextlib
import csv, glob, json, math, os, re, shutil, subprocess, sys, time
from pathlib import Path
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

Image.MAX_IMAGE_PIXELS = None
HERE = Path(__file__).resolve().parent
import adt
import cont            # (gives Zephras Isle its place on the grid)
import gpu
import finish
import quarters
from opened import CITIES
from caves import CAVES, CRAGS, hue, rock

T = 533.33333
FADE = 0.06              # of a side: the fade of an uncut city's picture into the map round it

args = [a for k, a in enumerate(sys.argv[1:]) if not a.startswith("--") and sys.argv[k] not in ("--px", "--variant", "--quarter")]
work, out = Path(args[0]), Path(args[1])
names = set(args[2:])
PX = int(sys.argv[sys.argv.index("--px") + 1]) if "--px" in sys.argv else 0
again = "--again" in sys.argv
quarter = sys.argv[sys.argv.index("--quarter") + 1] if "--quarter" in sys.argv else None          # only that part of an opened city, which has a picture of its own (opened.py's "apart")
closed = "--closed" in sys.argv        # the city as it stands, for a sharper look at it than the map gives: cities/<name>.closed.png
variant = sys.argv[sys.argv.index("--variant") + 1] if "--variant" in sys.argv else ""
# --flat: the city seen straight down (no tilt), as the game's own city maps are, into its work folder only (city_flat.png),
# to compare with them; nothing is placed on the map
flat = "--flat" in sys.argv
export = Path(os.environ["RELIEF_EXPORT"])
preset = json.loads((HERE / "preset.json").read_text())
look = preset["continent"]
R = dict(preset["render"], **look["render"])
tan_t, cos_t = math.tan(math.radians(R["tilt"])), math.cos(math.radians(R["tilt"]))
blender = os.environ.get("BLENDER") or next(
    (str(p) for p in sorted(Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe"))[::-1]), "blender")
manifest = json.loads(open(out / "manifest.js").read().split("=", 1)[1].rstrip().rstrip(";"))
gx0, gy0 = manifest["grid"]
map_px = manifest["px"]


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def run(cmd, env):
    r = subprocess.run(cmd, cwd=HERE, env=env, capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"{Path(cmd[1]).name} failed:\n{r.stdout[-2000:]}\n{r.stderr[-2000:]}")
    return r.stdout + (r.stderr if "Traceback" in r.stderr else "")           # (Blender ends without an error of its own when its script fails)


def locate(c):
    """The city's rectangle in game tiles (x, y, w, h) and the height its middle stands at."""
    if "rect" in c:
        return c["rect"], c.get("height", 0)
    folder = adt.tiles.CONTINENTS[c["continent"]][0]
    for f in glob.glob(str(export / "maps" / folder / "adt_*_ModelPlacementInformation.csv")):
        for r in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
            # (one model stands in many places: a cave is one of them, by the number the game gave it)
            if os.path.basename(r["ModelFile"]).lower() == c["model"].lower() and r["ModelId"] == str(c.get("uid", r["ModelId"])):
                p = os.path.normpath(os.path.join(os.path.dirname(f), r["ModelFile"]))
                meta = json.load(open(os.path.splitext(p)[0] + ".json", encoding="utf-8"))
                lo, hi = meta["boundingBox1"], meta["boundingBox2"]
                # its box, turned as wmowater.py turns a building, and a little round it
                a = math.radians(90 + float(r["RotationY"])); ca, sa = math.cos(a), math.sin(a)
                at = [(float(r["PositionX"]) - (x * ca - y * sa), float(r["PositionZ"]) + (x * sa + y * ca))
                      for x in (lo[0], hi[0]) for y in (lo[1], hi[1])]
                x0, x1 = min(x for x, _ in at) / T - 0.08, max(x for x, _ in at) / T + 0.08
                y0, y1 = min(y for _, y in at) / T - 0.08, max(y for _, y in at) / T + 0.08
                return (x0, y0, x1 - x0, y1 - y0), float(r["PositionY"])
    raise SystemExit(f"{c['name']}: its model {c['model']} is placed nowhere in the export")


def model_json(c):
    """wow.export's description of the city's model, beside its OBJ."""
    return next((export / "world" / "wmo").rglob(Path(c["model"]).with_suffix(".json").name))


def lifted(a, on, aim, least=0.6):
    """A picture (0 to 255) brought up where it is too dim to make out: so that the middle of what `on` marks is `aim` bright, by a curve
    that leaves its lights be, and by no more than makes it look lit. One bright enough is as it was."""
    if not on.any(): return a
    mid = float(np.median(a[on].mean(1))) / 255
    if mid >= aim / 255 or mid <= 0: return a
    v = np.maximum(a.max(-1, keepdims=True) / 255, 1e-3); return a * v ** (max(least, np.log(aim / 255) / np.log(mid)) - 1)


def glowing(im, px, tint):
    """A soft light over what lies round the brightest slime (CITIES' halo, its colour): the render lights the walls
    beside it, and this is the haze over it, as an eye would see it glow."""
    from PIL import ImageFilter
    yd = px / T
    a = np.asarray(im.convert("RGBA")).astype(np.float32)
    r_, g_, b_ = a[..., 0], a[..., 1], a[..., 2]
    m = np.clip((g_ - 105) / 90, 0, 1) * np.clip((g_ / np.maximum(r_, 1) - 1.15) / 0.3, 0, 1) * np.clip((g_ / np.maximum(b_, 1) - 2.0) / 1.0, 0, 1) * a[..., 3] / 255
    m = Image.fromarray((m * 255).astype(np.uint8))
    halo = sum(w * np.asarray(m.filter(ImageFilter.GaussianBlur(s * yd))).astype(np.float32) / 255 for s, w in ((2.0, 0.5), (7.0, 0.9), (18.0, 0.9)))
    light = halo[..., None] * np.array(tint, np.float32) * 235
    a[..., :3] = 255 - (255 - a[..., :3]) * (1 - np.clip(light / 255, 0, 0.9))          # screened: it lightens, never clips
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")


def backed(im, px):
    """A cut-away city on its dark rock: its own outline closed, its gaps filled, a rim wider and rounded, laid behind it,
    with a thin edge under it to the south. Flat and even, so the rock between the halls is plain shadow."""
    from PIL import ImageFilter
    yd = px / T
    a = np.asarray(im.getchannel("A")).astype(np.float32) / 255
    pad = int(round(36 * yd)); a = np.pad(a, pad)
    k = 4                                                    # worked out coarse, drawn smooth
    small = Image.fromarray((a * 255).astype(np.uint8)).resize((a.shape[1] // k, a.shape[0] // k), Image.BOX)
    def grow(m, yards):
        return m.filter(ImageFilter.GaussianBlur(yards * yd / k / 1.3)).point(lambda v: 255 if v > 26 else 0)
    def shrink(m, yards):
        return m.point(lambda v: 255 - v).filter(ImageFilter.GaussianBlur(yards * yd / k / 1.3)).point(lambda v: 0 if v > 26 else 255)
    m = shrink(grow(small.point(lambda v: 255 if v > 60 else 0), 14), 8)
    from PIL import ImageDraw
    hole = m.copy(); ImageDraw.floodfill(hole, (0, 0), 128)
    m = hole.point(lambda v: 0 if v == 128 else 255)          # what the outside cannot reach is inside
    size = (a.shape[1], a.shape[0])
    soft = m.filter(ImageFilter.GaussianBlur(3.0 * yd / k)).resize(size, Image.BICUBIC)
    shape = np.clip((np.asarray(soft).astype(np.float32) / 255 - 0.5) * 3.0 * yd + 0.5, 0, 1)
    drop = int(round(16 * yd))                                # the edge: the same outline, slid south, in a darker rock
    low, deep = shape.copy(), np.zeros(shape.shape, np.float32)          # deep: how far down the side, 0 at the rim
    for s in range(1, drop + 1):
        moved = np.zeros_like(shape); moved[s:] = shape[:-s]
        new = moved > low; deep[new & (shape < 0.5) & (low < 0.5)] = s / drop; low = np.maximum(low, moved)
    rng = np.random.default_rng(5)
    def noise(sx, sy):
        g = Image.fromarray((rng.random((size[1] // sy + 2, size[0] // sx + 2)) * 255).astype(np.uint8)).resize(size, Image.BICUBIC)
        return np.asarray(g).astype(np.float32)[..., None] / 255
    grain = 0.55 * noise(16, 16) + 0.45 * noise(6, 6)          # stone, not a hole
    rock = np.array([50, 44, 40], np.float32) * (0.7 + 0.6 * grain)
    # the slab's side, hewn: streaks down it, darker to its foot; and light along its rim
    side = np.array([44, 37, 32], np.float32) * (0.6 + 0.8 * noise(7, 40)) * (1.0 - 0.75 * deep[..., None])
    blurred = lambda m, r: np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))).astype(np.float32) / 255
    rim = np.clip(shape - blurred(shape, 1.4 * yd), 0, 1)[..., None] * 2.0
    rock = rock + rim * np.array([88, 76, 64], np.float32)
    # the city's shade on the rock, thrown south-east as its key light comes from the north-west, and close round it
    cast = np.zeros_like(a); s = int(round(5 * yd)); cast[s:, s:] = a[:-s, :-s]
    shade = 1 - 0.55 * np.maximum(blurred(cast, 2.5 * yd), blurred(a, 3 * yd))[..., None]
    base = side * (1 - shape[..., None]) + rock * shade * shape[..., None]
    rgb = np.pad(np.asarray(im.convert("RGB")).astype(np.float32), ((pad, pad), (pad, pad), (0, 0)))
    al = a[..., None]
    out_a = np.maximum(low, a)
    # (the city's colour is kept apart from the clear ground round it: laid over the rock by its own cover)
    pic = np.dstack([rgb * al + base * (1 - al), out_a * 255])
    return Image.fromarray(np.clip(pic, 0, 255).astype(np.uint8), "RGBA"), pad


def as_mapped(size, x, y, px):
    """The map as it is now under a close-up of that size, its corner at x, y in the map's pixels and px of its own to a tile."""
    top = out / "sharp" / "9"; on = Image.new("RGB", (round(size[0] * 1024 / px), round(size[1] * 1024 / px))); X, Y = round(x * 1024 / map_px), round(y * 1024 / map_px)
    for i in range(X // 256, (X + on.width) // 256 + 1):
        for j in range(Y // 256, (Y + on.height) // 256 + 1):
            if (top / f"{i}_{j}.jpg").exists(): on.paste(Image.open(top / f"{i}_{j}.jpg"), (i * 256 - X, j * 256 - Y))
    return on.resize(size, Image.LANCZOS) if on.size != size else on


def ground_seen(at, size, v, px):
    """Which of the cut land shows at each spot of a picture, a quarter of its size: how far south it lies (yards), and its column."""
    P = at if isinstance(at, np.ndarray) else np.load(at); n = int(round(len(P) ** .5)); X, Y, Z = (P[:, k].reshape(n, n) for k in range(3))        # (rows go south)
    k_ = 4; W_, H_ = size[0] // k_, size[1] // k_; q = px / k_
    col = np.clip(((np.arange(W_) + .5) / q + v[0]) * T / (X[0, 1] - X[0, 0]), 0, n - 1.001); i = col.astype(int); f = (col - i)[None]
    at_y = -Y[:, :1]; z = Z[:, i] * (1 - f) + Z[:, i + 1] * f; s = ((at_y - z * tan_t) / T - v[1]) * q * cos_t         # (the row each spot of ground shows in)
    far = np.full((H_, W_), -1e9, np.float32); cols = np.arange(W_)
    for j in range(n - 1):                                   # from the north on: what is nearer goes over it
        a, b = np.minimum(s[j], s[j + 1]), np.maximum(s[j], s[j + 1]); lo, hi = np.ceil(a).astype(int), np.floor(b).astype(int)
        for r in range(int((hi - lo).max(initial=-1)) + 1):
            row = lo + r; ok = (row <= hi) & (row >= 0) & (row < H_); far[row[ok], cols[ok]] = at_y[j + 1, 0]
    return far, col


def behind(at, size, v, px, high, yard):
    """Where the cut land stands in front of what lies at a height (yards), 0 to 1, over a picture: the last ground to the south
    that shows at each spot is nearer than that is. Two pictures laid one on another say nothing of the rock between them."""
    far, _ = ground_seen(at, size, v, px)
    here = ((np.arange(len(far)) + .5) * 4 / px / cos_t + v[1])[:, None] * T + high * tan_t       # (where a spot at that height stands)
    out = Image.fromarray(((far > here + yard) * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(5)).resize(size, Image.BICUBIC)
    return out


def standing(c, size, corner, px):
    """Where some of a city's own model stands in a picture ("before": their groups, and over what height in its yards), 0 to 255: what is set in goes in under a gatehouse's roof, not over
    it. By its triangles, placed as locate() places its box; corner is the view's, in game tiles."""
    folder, name = adt.tiles.CONTINENTS[c["continent"]][0], c["model"].lower(); out = Image.new("L", size, 0); draw = ImageDraw.Draw(out)
    for f in glob.glob(str(export / "maps" / folder / "adt_*_ModelPlacementInformation.csv")):
        r = next((r for r in csv.DictReader(open(f, encoding="utf-8"), delimiter=";") if os.path.basename(r["ModelFile"]).lower() == name), None)
        if r: break
    a = math.radians(90 + float(r["RotationY"])); ca, sa = math.cos(a), math.sin(a); V, over = [], None
    for l in open(os.path.normpath(os.path.join(os.path.dirname(f), r["ModelFile"])), encoding="utf-8"):
        if l.startswith("v "):
            x, z, y = (float(q) for q in l.split()[1:4]); y = -y; up = (float(r["PositionY"]) + z) * R["exag"]
            V.append((((float(r["PositionX"]) - (x * ca - y * sa)) / T - corner[0]) * px, ((float(r["PositionZ"]) + (x * sa + y * ca) - up * tan_t) / T - corner[1]) * px * cos_t, z))
        elif l.startswith("g "): over = next((h for g, h in c["before"] if re.search(g, l.split()[1].lower())), None)
        elif over is not None and l.startswith("f ") and min((t := [V[int(q.split("/")[0]) - 1] for q in l.split()[1:4]]), key=lambda q: q[2])[2] > over: draw.polygon([q[:2] for q in t], fill=255)
    return out


def render(c):
    if quarter: c = dict(c, **c["apart"][quarter])
    if closed: c = {q: w for q, w in c.items() if q not in ("open", "shade_too", "variants", "set_in", "rooms", "under")}
    cid = c["continent"]
    folder_, _, DX, DY = adt.tiles.CONTINENTS[cid]
    (x, y, w, h), z = locate(c)
    px = PX or c.get("px") or (2048 if c.get("cut") else 640 if "--try" in sys.argv else 1024)      # one only to look at: quicker
    # tall cities stand north of their place in the tilted picture: the view reaches as far north as they rise
    rise = 0.0 if flat else max(0.0, z) * R["exag"] * tan_t / T
    # (and only a little of the way down to its foot: Darnassus' lies 1300 yards below it)
    north = c.get("north", 0)
    vx_, vy_, vw_, vh_ = x, y - rise - north - 0.1, w, h + north + min(rise, 0.3) + 0.1
    if c.get("cave"):                         # (from its highest floor in the north to its lowest in the south, which may lie under the sea)
        lean_ = R["exag"] * tan_t / T; top_ = y - z * lean_ - north; vy_, vh_ = top_, y + h - c["low"] * lean_ - top_
    # the ground prepared: the whole grid tiles under the view, and one round them, as continent.py's blocks
    g0x, g0y = math.floor(vx_) + DX, math.floor(vy_) + DY
    n = max(math.ceil(vx_ + vw_) + DX - g0x, math.ceil(vy_ + vh_) + DY - g0y)
    d = work / c["name"]
    env = dict(os.environ, WILD=json.dumps(preset["wild"]), RELIEF_CONTINENT=str(cid))
    ex = export.as_posix()
    stamp = d / "prepared.json"
    want = dict(gx=g0x, gy=g0y, n=n, cut=bool(c.get("cut")), v=3)
    had = json.loads(stamp.read_text()) if stamp.exists() else {}
    if had and all(had.get(k) == want[k] for k in ("cut", "v")) and had["gx"] <= g0x and had["gy"] <= g0y \
            and had["gx"] + had["n"] >= g0x + n and had["gy"] + had["n"] >= g0y + n:
        g0x, g0y, n = had["gx"], had["gy"], had["n"]; want = had           # ground prepared wider than this view does too
    if again or had != want:
        if d.exists():
            shutil.rmtree(d)
        d.mkdir(parents=True)
        t = time.time()
        a = [str(g0x), str(g0y), str(n)]
        run([sys.executable, "blend_prep.py", *a, str(d)], env)
        run([sys.executable, "wmowater.py", str(d), *a], env)            # the city's own liquids: canals, lava
        if not c.get("cut"):          # a city cut away shows none of the ground
            run([sys.executable, "fine.py", str(d), *a], env)
            run([sys.executable, "hires.py", str(d), *a, ex, str(look["hires"])], env)
            run([sys.executable, "glow.py", str(d), *a], env)
            run([sys.executable, "unfinished.py", str(d), *a, ex], env)
            run([sys.executable, "scatter.py", str(d), *a, ex], env)
        if c.get("cut"):
            run([sys.executable, "citylight.py", str(d), str(model_json(c))], env)      # the light the game bakes into it
        stamp.write_text(json.dumps(want))
        log(c["name"], "prepared in", round(time.time() - t), "s")
    # the view in tiles from the folder's corner (one tile before the first grid tile, as blend_prep lays it out)
    fx, fy = g0x - 1 - DX, g0y - 1 - DY
    v = (vx_ - fx, vy_ - fy, vw_, vh_)
    r = dict(R)
    r.update(px=px, name="city", wowexport=ex, block=[fx, fy], map=folder_, min_size=4.0 if "--try" in sys.argv and not c.get("cut") else 2.0, building_props=1,
             city=dict(model=c.get("model", ""), uid=str(c.get("uid", "")), models=sorted({z["model"].lower() for z in c.get("open", []) if z.get("model")}), cut=bool(c.get("cut")), **c.get("look", {}), **json.loads(os.environ.get("RELIEF_LOOK", "{}"))))
    if c.get("pit"):                          # (a cave's rooms and the rock round them in one: cavepit.py)
        r["city"]["pit"] = dict(picture=(export / CRAGS).as_posix(), hue=hue(dict(c, rect=c["pit"]), d), **json.loads(os.environ.get("RELIEF_PIT", "{}")))
    if c.get("cut"):
        r.update(colour="colour.png", lava_glow=c.get("lava_glow", 3.5), high=max(400.0, z + 200.0))      # (Teldrassil's dens, 1300 yards up, leaned out of view)
    else:
        r.update(colour="colour_hi.png", where=1, water_mask=1, wooded=look["wooded"], clearing=[x, y, x + w, y + h], high=max(400.0, z + c.get("high", 200.0)), game_trees="bushes")
        if (d / "fill_ModelPlacementInformation.csv").exists():
            r["extra_csv"] = [(d / "fill_ModelPlacementInformation.csv").as_posix()]
    r.update(c.get("render", {}))
    if c.get("cave"):
        r["city"]["rock"] = rock(c, d)
    if flat:
        r.update(tilt=0)
    if (c.get("open") or variant) and not c.get("cave"):                      # the buildings opened, as picked, or a variant to look at
        r["city"]["open"] = c["variants"][variant] if variant else c["open"]
    t = time.time()
    if "--finish" not in sys.argv:            # (--finish: the last render graded and laid again, without Blender)
        (d / "city.png").unlink(missing_ok=True); (d / "city_gone.png").unlink(missing_ok=True)
        with gpu.turn():                      # one Blender at a time
            log_ = run([blender, "-b", "-P", "blend_render.py", "--", d.as_posix(), *map(str, v), json.dumps(r)], env)
        (d / "blender.log").write_text(log_, encoding="utf-8")
    if not (d / "city.png").exists():
        raise RuntimeError("Blender wrote no picture: " + log_[-1500:])
    im = Image.open(d / "city.png")
    if c.get("cut"):
        if c.get("part"):
            log(c["name"], "drawn in", round(time.time() - t), "s, to be set into another")
            return None
        # on its dark rock, graded as the map is, then cut to what is there
        v = json.loads((d / "city_view.json").read_text())             # the view as blend_render.py drew it in
        pic, pad = backed(im.convert("RGBA"), px)
        a = pic.getchannel("A")
        if c.get("halo"):
            pic = glowing(pic, px, c["halo"])
        pic = finish.finish(pic.convert("RGB"), px).convert("RGBA"); pic.putalpha(a)
        box = a.getbbox() or (0, 0, *a.size)
        pic = pic.crop(box); box = (box[0] - pad, box[1] - pad)
        if flat:
            on = Image.new("RGB", pic.size, (30, 62, 82)); on.paste(pic, (0, 0), pic)
            on.save(d / "city_flat.png"); log(c["name"], "flat view in", round(time.time() - t), "s:", d / "city_flat.png")
            return None
    else:
        fin = dict(look["finish"], block=[g0x - 1, g0y - 1], water_mask=str(d / "city_water.png"),
                   span=float(n + 2))
        # a hole in the ground with nothing under it is shadow, not the pale sky below the world
        where_ = np.asarray(Image.open(d / "city_where.png").convert("RGB")); im_ = np.asarray(im.convert("RGB")).copy()
        if where_.shape == im_.shape:
            void = np.asarray(Image.fromarray(((where_.max(2) == 0) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0
            im_[void] = (16, 14, 12); im = Image.fromarray(im_)
        rgb = finish.fantasy(finish.finish(im.convert("RGB"), px), Image.open(d / "city_where.png"), px, **fin)
        # faded at its edges into the map round it
        W_, H_ = rgb.size
        fx_ = np.clip(np.minimum(np.arange(W_), W_ - 1 - np.arange(W_)) / (FADE * W_), 0, 1)
        fy_ = np.clip(np.minimum(np.arange(H_), H_ - 1 - np.arange(H_)) / (FADE * H_), 0, 1)
        alpha = (np.minimum(fy_[:, None], fx_[None, :]) ** 0.7 * 255).astype(np.uint8)
        if closed:
            # the whole city as the map has it, only sharper; not its water, which moves on the map under it
            whole = rgb.convert("RGBA"); whole.putalpha(Image.fromarray(alpha)); whole.save(d / "over_closed.png", compress_level=1)
            (d / "over_closed.json").write_text(json.dumps([(v[0] + fx + DX - gx0) * map_px, (v[1] + fy + DY - gy0) * map_px * cos_t, map_px / px]))
            if (d / "city_water.png").exists():
                wet = np.asarray(Image.open(d / "city_water.png").convert("L").resize(rgb.size)).astype(np.float32) / 255; alpha = (alpha * (1 - wet)).astype(np.uint8)
        # drawn only where something was taken off (blend_render's gone pass), so that nothing else changes as it comes in
        if (d / "city_gone.png").exists() and (c.get("open") or c.get("cave") or variant):
            off = np.asarray(Image.open(d / "city_gone.png").convert("RGB"))
            # a tree cleared for the view (blue) goes only where it hides an opened building: the rest stay as on the map
            built, tree = off[..., 0] > 40, (off[..., 2] > 40) & (off[..., 0] <= 40); mouth = Image.fromarray(((off[..., 1] > 90) & (off[..., 0] < 90)).astype(np.uint8) * 255)
            near = built
            for _ in range(24 * px // 1024):
                grown = np.asarray(Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0
                near = built | grown & tree
            gone = Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.2))
            alpha = np.asarray(gone).astype(np.uint8)
            if (d / "city_water.png").exists() and c.get("wet", True):      # and on the water round it, where its reflection lies
                wet = np.asarray(Image.open(d / "city_water.png").convert("L").resize(gone.size)).astype(np.float32) / 255
                k = px / 1024
                wide = gone.filter(ImageFilter.MaxFilter(2 * int(30 * k) + 1)).filter(ImageFilter.GaussianBlur(10 * k))
                alpha = np.maximum(alpha, np.asarray(wide) * wet).astype(np.uint8)
        if c.get("shade_too"):
            # a great crown's shadow goes with it, and lies far past what the crown itself hid: the picture covers all the ground that is
            # lighter for it, or the shadow ended at the cut-away's edge (Jordan's note on the Elwynn tree)
            was = as_mapped(rgb.size, (v[0] + fx + DX - gx0) * map_px, (v[1] + fy + DY - gy0) * map_px * cos_t, px)
            soft = lambda im_, r: np.asarray(im_.convert("L").filter(ImageFilter.GaussianBlur(r * px / 1024))).astype(np.float32)
            lit = Image.fromarray(((soft(rgb, 5) - soft(was, 5) > 5) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6 * px / 1024)).point(lambda q: 255 if q > 110 else 0)
            k_ = 4; near = np.asarray(Image.fromarray(alpha).resize((W_ // k_, H_ // k_))) > 40; over_ = (np.asarray(lit.resize((W_ // k_, H_ // k_))) > 0) | near
            while True:
                grown = (np.asarray(Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9))) > 0) & over_
                if (grown == near).all(): break
                near = grown
            wide = Image.fromarray((near * 255).astype(np.uint8)).resize((W_, H_), Image.BILINEAR).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(9 * px / 1024))
            alpha = np.maximum(alpha, np.asarray(wide))
        if c.get("set_in"):
            # a city cut away by itself, seen by the same camera, laid in its place in the mountain, with a little shade round it
            # (several, one over another: Gnomeregan's way down over its halls)
            layers, ca = [], Image.new("L", rgb.size, 0); clear_ = ImageChops.invert(standing(c, rgb.size, (vx_, vy_), px)).filter(ImageFilter.GaussianBlur(px / 4096)) if c.get("before") else None
            for name_ in [c["set_in"]] if isinstance(c["set_in"], str) else c["set_in"]:
                e = work / name_; there, had_e = json.loads((e / "city_view.json").read_text()), json.loads((e / "prepared.json").read_text())
                ci = Image.open(e / "city.png").convert("RGBA"); ci = ci.resize((round(there[2] * px), round(ci.height * there[2] * px / ci.width)), Image.LANCZOS)
                if c.get("cave"):               # (a few have no lamps at all, and floors near black)
                    a_ = np.asarray(ci).astype(np.float32); a_ = np.dstack([lifted(a_[..., :3], a_[..., 3] > 200, 64, 0.42), a_[..., 3]]); ci = Image.fromarray(np.clip(a_, 0, 255).astype(np.uint8))
                on = Image.new("RGBA", ci.size, (44, 40, 37, 255)); on.alpha_composite(ci)
                halo = c.get("halo") or next(q for q in CITIES + CAVES if q["name"] == name_).get("halo")
                if halo: on = glowing(on, px, halo)
                at = (round((there[0] + had_e["gx"] - v[0] - g0x) * px), round((there[1] + had_e["gy"] - v[1] - g0y) * px * cos_t))
                if c.get("cave"):
                    # (a lamp by the way in, away from every room, had a pit of its own: only what hangs together with the rooms)
                    a_ = np.asarray(ci.getchannel("A")); k_ = 4; s_ = np.asarray(Image.fromarray(a_).resize((max(1, ci.width // k_), max(1, ci.height // k_)), Image.BOX)) > 60; left_ = s_.copy(); best_ = np.zeros_like(s_); all_a = s_.sum()
                    while left_.any():
                        here = np.zeros_like(s_); here[tuple(np.argwhere(left_)[0])] = True
                        while True:
                            grown = (np.asarray(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0) & s_
                            if (grown == here).all(): break
                            here = grown
                        left_ &= ~here
                        if here.sum() > .05 * all_a: best_ |= here
                    best_ = Image.fromarray((best_ * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).resize(ci.size, Image.BILINEAR); ci.putalpha(ImageChops.darker(ci.getchannel("A"), best_.point(lambda q: 255 if q > 40 else q * 6)))
                if name_ in c.get("under", {}):          # (and the rock that stands before it hides it: at what height it is cut)
                    hid = ImageChops.invert(behind(d / "city_ground.npy", rgb.size, v, px, c["under"][name_], 8.0)); seen_ = Image.new("L", ci.size, 0); seen_.paste(hid, (-at[0], -at[1])); was_ = np.asarray(ci.getchannel("A")) > 128
                    ci.putalpha(ImageChops.darker(ci.getchannel("A"), seen_)); log(name_, "seen past the rock:", round(100 * float((np.asarray(ci.getchannel("A")) > 128).sum() / max(1, was_.sum()))), "%")
                if clear_: ci.putalpha(ImageChops.darker(ci.getchannel("A"), clear_.crop((*at, at[0] + ci.width, at[1] + ci.height))))
                one = Image.new("L", rgb.size, 0); one.paste(ci.getchannel("A"), at); ca = ImageChops.lighter(ca, one); layers.append((ci, on, at, one))
            # (what stays as the map has it: a box the pit does not go into, and one that nothing set in goes into either)
            stands = []
            for x0, y0, x1, y1 in c.get("stands", []):
                one = Image.new("L", rgb.size, 0); stands.append(one)
                ImageDraw.Draw(one).rectangle([(x0 + gx0 - v[0] - fx - DX) * px, (y0 + (gy0 - v[1] - fy - DY) * cos_t) * px, (x1 + gx0 - v[0] - fx - DX) * px, (y1 + (gy0 - v[1] - fy - DY) * cos_t) * px], fill=255)
            if c.get("rooms"):              # (the ground that shows there was cut down; what only stood behind the mountain was not)
                far, col = ground_seen(d / "city_ground.npy", rgb.size, v, px); was_h, now_h = np.load(d / "heights_fine.npy") * R["exag"], np.load(d / "city_ground.npy")[:, 2]; n_ = was_h.shape[0]; now_h = now_h.reshape(n_, n_)
                rows = np.clip(far / (T * (had["n"] + 2) / (n_ - 1)), 0, n_ - 1).astype(int); low_ = (was_h - now_h)[rows, np.broadcast_to(col.astype(int), rows.shape)] > 3
                dug_ = Image.fromarray((low_ * 255).astype(np.uint8)).resize(rgb.size, Image.BILINEAR)
                old = np.load(d / "city_ground.npy"); old[:, 2] = was_h.reshape(-1); past_ = ~low_ & (far < ground_seen(old, rgb.size, v, px)[0] - 40)        # (and where a peak stood before land forty yards on or more)
            if c.get("clip"):               # ("edge": only its edge; "line": the same, with nothing standing north of it)
                # what runs on past the pit's walls is under the ground there (the Undercity's sewer lay over the hill)
                if c["clip"] not in ("edge", "line"):
                    r_ = 2 * int(16 * px / 1024) + 1
                    pit = Image.fromarray(alpha).point(lambda q: 255 if q > 128 else 0).filter(ImageFilter.MaxFilter(r_)).filter(ImageFilter.MinFilter(r_)).filter(ImageFilter.GaussianBlur(px / 1024))
                    ca = Image.fromarray(np.minimum(np.asarray(ca), np.asarray(pit)))
                    for ci, _, at, one in layers: ci.putalpha(ImageChops.darker(one, ca).crop((*at, at[0] + ci.width, at[1] + ci.height)))
                # the pit's edge in one line: it went by the ground's cells, in steps, with scraps of what stood by it. Only the
                # largest piece, evened over a few yards, soft at the very edge
                k_ = 8; whole = np.asarray(Image.fromarray(np.maximum(alpha, np.asarray(ca))).resize((W_ // k_, H_ // k_), Image.BOX)) > 100
                if stands: whole &= np.asarray(stands[0].resize((W_ // k_, H_ // k_), Image.BOX)) < 128
                here = np.zeros_like(whole); mid = np.argwhere(whole); mid = mid[np.abs(mid - mid.mean(0)).sum(1).argmin()]; here[tuple(mid)] = True
                while True:
                    grown = (np.asarray(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0) & whole
                    if (grown == here).all(): break
                    here = grown
                even = Image.fromarray((here * 255).astype(np.uint8)).resize((W_, H_), Image.BICUBIC).filter(ImageFilter.GaussianBlur(17 * px / 1024))
                even = np.clip((np.asarray(even).astype(np.float32) / 255 - (0.66 if c["clip"] == "line" else 0.46)) / 0.08, 0, 1)      # (a line is drawn inside the steps of the rock's own cells)
                even = (np.asarray(Image.fromarray((even * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5 * px / 1024)))).astype(np.uint8)
                # (north of the city stand the ruins, taken off tower by tower: there by their own outlines, or their tops were left behind)
                north = ca.getbbox()[1]; own = np.where(np.asarray(Image.fromarray((here * 255).astype(np.uint8)).resize((W_, H_), Image.NEAREST).filter(ImageFilter.MaxFilter(2 * k_ + 1))) > 0, alpha, 0)
                if c.get("rooms"):
                    # a mountain's peaks stood before land that is as it was: there it goes by its own outline and a little more, or their tips stayed on the map
                    # in a row of black teeth (the line is drawn inside them)
                    r_ = 2 * int(14 * px / 4096) + 1; tips = Image.fromarray(own).filter(ImageFilter.MaxFilter(r_)).filter(ImageFilter.GaussianBlur(3 * px / 4096))
                    seen_ = Image.fromarray((past_ * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.MaxFilter(2 * int(5 * px / 4096) + 1)).resize((W_, H_), Image.BILINEAR).filter(ImageFilter.GaussianBlur(3 * px / 4096))
                    even = np.maximum(even, np.asarray(ImageChops.darker(tips, seen_))).astype(np.uint8)
                alpha = even if c["clip"] == "line" else np.where(np.arange(H_)[:, None] < north, np.maximum(own, even), even).astype(np.uint8)
            if c.get("hug"):
                # a deep cave's hole kept close round it: from the leaning view the whole height of the wall behind it showed, more bare
                # rock than cave. Only so many yards of it, the hill itself again from there, its edge uneven and in the hole's shade
                k_ = 4; far_, yd_ = float(c["hug"]), px / T / k_; near = np.asarray(ca.resize((W_ // k_, H_ // k_), Image.BOX).filter(ImageFilter.GaussianBlur(2 * yd_))).astype(np.float32) / 255 > .5
                d_ = np.where(near, 0.0, 1e6)
                # (a den whose way in is over the hill, on the far side: past the wall behind it one looked out of its mouth, at the back of its rocks and
                # what stands before it. There the hill closes again right behind the room)
                rows = np.nonzero(np.asarray(mouth) > 128)[0]; top_, foot_ = np.nonzero(near.any(1))[0][[0, -1]] * k_ if near.any() else (0, 0)
                away = c["hug"] < 15 and (len(rows) < 30 or np.median(rows) < top_ + .2 * (foot_ - top_)); up_, slant_ = (3.0, 2.2) if away else (.5, 1.15)
                for _ in range(int(far_ * 2.2 * yd_)):          # (twice as far up, where its wall is seen, as to the sides)
                    p_ = np.pad(d_, 1, constant_values=1e6)
                    d_ = np.minimum.reduce([d_, p_[1:-1, :-2] + 1, p_[1:-1, 2:] + 1, p_[2:, 1:-1] + up_, p_[:-2, 1:-1] + 1, p_[2:, :-2] + slant_, p_[2:, 2:] + slant_, p_[:-2, :-2] + 1.41, p_[:-2, 2:] + 1.41])
                rng = np.random.default_rng(int(c.get("uid") or 1)); wave = sum(w * np.asarray(Image.fromarray((rng.random((int(H_ / px * T / s) + 2, int(W_ / px * T / s) + 2)) * 255).astype(np.uint8)).resize((d_.shape[1], d_.shape[0]), Image.BICUBIC)).astype(np.float32) / 255 for s, w in ((22, .6), (8, .4)))
                e_ = np.clip((far_ * yd_ * (.55 + .9 * wave) - d_) / 1.5 + .5, 0, 1); e_ = np.asarray(Image.fromarray((e_ * 255).astype(np.uint8)).resize((W_, H_), Image.BICUBIC).filter(ImageFilter.GaussianBlur(k_ * .8))).astype(np.float32) / 255
                full = alpha.astype(np.float32) / 255; alpha = (np.minimum(full, e_) * 255).astype(np.uint8)
                # (slivers of the far slope beyond the edge: gone, by drawing in and out again)
                r_ = 2 * int(1.6 * px / T) + 1; alpha = np.minimum(alpha, np.asarray(Image.fromarray(alpha).filter(ImageFilter.MinFilter(r_)).filter(ImageFilter.MaxFilter(r_)).filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(1))))
                lip = np.clip(np.asarray(Image.fromarray(255 - alpha).filter(ImageFilter.GaussianBlur(3.5 * px / T))).astype(np.float32) / 255 * 2.0, 0, 1) * (full > .02)       # (under the edge it is darkest)
                a_ = np.asarray(rgb).astype(np.float32); v_ = a_.max(2, keepdims=True); pit_ = (full > .5)[..., None]
                a_ = np.where(pit_, a_ * np.where(v_ > 105, (105 + (v_ - 105) * .4) / np.maximum(v_, 1), 1), a_)          # (sunlit rock beside lamplit rooms drew the eye from them)
                a_ = np.where(pit_, lifted(a_, pit_[..., 0], 52), a_)                                                    # (black rock was a hole with nothing in it)
                a_ *= (1 - .55 * lip)[..., None]
                # and a narrow band of rock round all of it, in shade: where the hillside ends at a room's wall, the room stood on the grass
                # (a cave deep inside a mountain, another slope before it: hardly any of its hole is seen, and its rooms lay on the grass. A wide rim of the rock there)
                ring_ = np.asarray(ca.resize((W_ // k_, H_ // k_), Image.BOX).filter(ImageFilter.GaussianBlur(5 * yd_))).astype(np.float32) / 255; ring_ = (ring_ > .12) & (np.asarray(ca.resize((W_ // k_, H_ // k_), Image.BOX)) < 60)
                lone = float((np.asarray(Image.fromarray((full * 255).astype(np.uint8)).resize((W_ // k_, H_ // k_), Image.BOX))[ring_] > 90).mean()) < .3 if ring_.any() else False
                if lone:
                    r_ = 11 * yd_ * (.6 + .8 * wave); rim = np.clip((r_ - d_) / 1.5 + .5, 0, 1)
                    rim = np.asarray(Image.fromarray((rim * 255).astype(np.uint8)).resize((W_, H_), Image.BICUBIC).filter(ImageFilter.GaussianBlur(k_ * .8))).astype(np.float32) / 255
                    tile = Image.open(rock(c, d)).convert("RGB"); n_ = max(8, int(52 * px / T)); tile = np.asarray(tile.resize((n_, n_), Image.LANCZOS)).astype(np.float32)
                    tile = np.tile(tile, (H_ // n_ + 1, W_ // n_ + 1, 1))[:H_, :W_] * .5
                    dark = np.clip(np.asarray(Image.fromarray(((1 - rim) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(3.5 * px / T))).astype(np.float32) / 255 * 2, 0, 1)
                    own_ = (alpha.astype(np.float32) / 255)[..., None]; a_ = a_ * own_ + (1 - own_) * np.where(rim[..., None] > 0, tile * (1 - .55 * dark)[..., None], a_); alpha = np.maximum(alpha, (rim * 255).astype(np.uint8)); full = np.maximum(full, rim)
                band = np.asarray(ca.filter(ImageFilter.MaxFilter(2 * int((3.2 if far_ > 15 else 1.8) * px / T) + 1)).filter(ImageFilter.GaussianBlur(1.1 * px / T))).astype(np.float32) / 255; band = np.clip(band * 1.6 - .3, 0, 1)
                stone = np.median(a_[full > .5], 0) if (full > .5).any() else np.array([60, 54, 48]); grain = np.asarray(Image.fromarray((rng.random((H_ // 5 + 2, W_ // 5 + 2)) * 255).astype(np.uint8)).resize((W_, H_), Image.BICUBIC)).astype(np.float32)[..., None] / 255
                own_ = (alpha.astype(np.float32) / 255)[..., None]; a_ = a_ * own_ + (1 - own_) * np.where(band[..., None] > 0, stone * (.62 + .34 * grain), a_)
                alpha = np.maximum(alpha, (band * 255).astype(np.uint8)); rgb = Image.fromarray(np.clip(a_, 0, 255).astype(np.uint8))
            for ci, on, at, ca in layers:
                shade = np.maximum(np.asarray(ca.filter(ImageFilter.GaussianBlur(5 * px / T))), np.asarray(ca.filter(ImageFilter.GaussianBlur(14 * px / T))) * 0.7).astype(np.float32) / 255
                warm = Image.new("RGB", rgb.size); warm.paste(ci.convert("RGB"), at, ci.getchannel("A"))          # and the halls' own light on the rock beside them
                warm = np.asarray(warm.filter(ImageFilter.GaussianBlur(9 * px / T))).astype(np.float32)
                rgb = Image.fromarray(np.clip(np.asarray(rgb).astype(np.float32) * (1 - 0.5 * shade)[..., None] + warm * 0.4, 0, 255).astype(np.uint8))
                rgb.paste(finish.finish(on.convert("RGB"), px), at, ci.getchannel("A")); alpha = np.maximum(alpha, np.asarray(ca))
            if c.get("rooms"):
                # which of it is the rooms and which is dug out, small: a picture of a whole mountain is solid over rock and road too. And which of what is
                # set in lies uppermost there, by its number: a lamp in a room under another is not to shine through that (lights.py)
                rooms_, upper = Image.new("L", rgb.size, 0), Image.new("L", rgb.size, 0)
                for k_, (*_, one) in enumerate(layers, 1): rooms_ = ImageChops.lighter(rooms_, one); upper.paste(k_, (0, 0), one.point(lambda q: 255 if q > 128 else 0))
                dug_ = ImageChops.lighter(dug_, rooms_)
            if c.get("cave"):
                # (a mouth that faces the view stands before most of a den behind it: there the room is cut into it, and only its arch is left)
                a_ = np.asarray(ca) > 128; over_ = float((np.asarray(mouth) > 128)[a_].mean()) if a_.any() else 0
                if over_ > .1: log(c["name"], "its mouth is before", round(100 * over_), "% of it")
                if over_ > .45 or c.get("whole"): mouth = ImageChops.darker(mouth, Image.fromarray(255 - np.clip(np.asarray(ca.filter(ImageFilter.GaussianBlur(1.6 * px / T))).astype(np.float32) * 5, 0, 255).astype(np.uint8)))
                alpha = np.minimum(alpha, 255 - np.asarray(mouth.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(1))))      # (the mouth is on the map, and stands over the way in)
            if stands: alpha = np.where(np.asarray(stands[1]) > 0, 0, alpha).astype(np.uint8)
        pic = rgb.convert("RGBA"); pic.putalpha(Image.fromarray(alpha))
        for n_ in c.get("pits", []) if c.get("open") else []:          # taverns with rooms under the ground, each dug open in a pit of its own (taverns.py)
            at = work / n_ / "over_plain.json"
            if not at.exists(): log("no pit yet for", n_, ": run taverns.py"); continue
            x_, y_ = json.loads(at.read_text())[:2]; pit = Image.open(at.with_suffix(".png")).convert("RGBA"); pit = pit.resize((pit.width * px // 2048, pit.height * px // 2048), Image.BOX) if px != 2048 else pit; pic.alpha_composite(pit, (round((x_ - (v[0] + fx + DX - gx0) * map_px) * px / map_px), round((y_ - (v[1] + fy + DY - gy0) * map_px * cos_t) * px / map_px)))
        # (one drawn inside a line of its own is no larger than that: it opens under the pointer)
        box = pic.getchannel("A").getbbox() if c.get("clip") == "line" else (0, 0, W_, H_)
        pic = pic.crop(box)
        if c.get("rooms"):
            small = (max(1, pic.width // 8), max(1, pic.height // 8)); spots = Image.merge("RGB", [q.crop(box).resize(small, how) for q, how in ((rooms_, Image.BOX), (dug_, Image.BOX), (upper, Image.NEAREST))]); spots.save(d / "spots.png")
            if "--try" not in sys.argv: spots.save(out / "cities" / f"{c['name']}.rooms.png")
        if c.get("cave"):                       # (which of it is the rooms: they are lit from within, night or day. cavepack.py)
            Image.fromarray(np.minimum(np.asarray(ca), alpha)).crop(box).save(d / "rooms.png")
    if "--try" in sys.argv:                 # only to look at: into the work folder, nothing on the map changes
        on = Image.new("RGB", pic.size, (30, 62, 82)); on.paste(pic, (0, 0), pic); on.save(d / f"try_{variant or 'plain'}.png"); pic.save(d / f"over_{variant or 'plain'}.png")
        (d / f"over_{variant or 'plain'}.json").write_text(json.dumps([(v[0] + fx + DX - gx0) * map_px + box[0] * map_px / px, (v[1] + fy + DY - gy0) * map_px * cos_t + box[1] * map_px / px]))
        log(c["name"], variant or "plain", "tried in", round(time.time() - t), "s,", pic.size, "px")
        return None
    (out / "cities").mkdir(exist_ok=True)
    # (whole before it takes the old one's place: one cut short was live for a while. Optimised, a big one took minutes for a tenth less)
    file = c["name"] + (".closed" if closed else "")
    if not quarter: new = out / "cities" / f"{file}.new.png"; pic.save(new, compress_level=6); new.replace(out / "cities" / f"{file}.png")
    # its place on the map picture: the view's corner at sea level, in map pixels, plus the crop
    k = map_px / px
    gx_, gy_ = v[0] + fx + DX, v[1] + fy + DY          # the view's corner in grid tiles
    place = dict(name=c["name"], cut=bool(c.get("cut")), file=f"cities/{file}.png",
                 x=round((gx_ - gx0) * map_px + box[0] * k, 1), y=round((gy_ - gy0) * map_px * cos_t + box[1] * k, 1),
                 w=round(pic.width * k, 1), h=round(pic.height * k, 1), px=px, updated=time.strftime("%Y-%m-%d %H:%M"))
    # in its quarters too, if it has any: each opens on its own (quarters.py)
    if c["name"] in quarters.QUARTERS and not closed and not variant:
        import taverns
        to = lambda X, Z, h: (((X / T + DX - gx0) * map_px - (gx_ - gx0) * map_px) * px / map_px - box[0], (((Z / T + DY - gy0) - h * R["exag"] * tan_t / T) * map_px * cos_t - (gy_ - gy0) * map_px * cos_t) * px / map_px - box[1]); place["parts"] = []
        for n_, p_, (i, j), line in quarters.parts(c["name"], pic, export, [taverns.TAVERNS[q]["box"] for q in c.get("pits", [])], to, px, quarter, () if quarter else c.get("apart", ())):
            f_ = out / "cities" / f"{c['name']}-{n_}.png"; p_.save(f_.with_suffix(".new.png"), compress_level=6); f_.with_suffix(".new.png").replace(f_)
            place["parts"].append(dict(name=n_, file=f"cities/{f_.name}", x=round(place["x"] + i * k, 1), y=round(place["y"] + j * k, 1), w=round(p_.width * k, 1), h=round(p_.height * k, 1), outline=[[round(place["x"] + a_ * k, 1), round(place["y"] + b_ * k, 1)] for a_, b_ in line], updated=place["updated"]))
        log(c["name"], "in", len(place["parts"]), "quarters")
    log(c["name"], "rendered in", round(time.time() - t), "s,", pic.size, "px")
    return place


def main():
    if os.name == "nt":
        import ctypes
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)
    work.mkdir(parents=True, exist_ok=True)
    js = out / "cities.js"
    def placed(place=None):
        """The cities placed, with one more: read again each time, as another city may have been rendered meanwhile."""
        with gpu.turn(name="cities", poll=1) if place else contextlib.nullcontext():      # (not the join's: a join holds the map for half an hour)
            have = {p["name"]: p for p in json.loads(js.read_text().split("=", 1)[1].rstrip().rstrip(";"))} if js.exists() else {}
            if place:
                # (its closed picture, if it has one, goes with the opened: either is drawn again without the other)
                if closed and place["name"] in have: have[place["name"]]["closed"] = {k: place[k] for k in ("file", "updated")}
                elif quarter: old = have[place["name"]]; old["parts"] = [p for p in old.get("parts", []) if p["name"] != quarter] + place["parts"]
                elif not closed:
                    apart = [p for p in have.get(place["name"], {}).get("parts", []) if p["name"] in c.get("apart", ())]
                    if "parts" in place: place["parts"] += apart
                    have[place["name"]] = {**place, **{k: v for k, v in have.get(place["name"], {}).items() if k == "closed"}}
                js.write_text("window.RELIEF_CITIES = " + json.dumps(list(have.values())) + ";\n")
        return have
    for c in CITIES + CAVES:
        if names and c["name"] not in names:
            continue
        if c.get("trial") and "--try" not in sys.argv:          # (not chosen yet: never onto the map)
            log(c["name"], "is a trial: only with --try"); continue
        try:
            place = render(c)
            placed(place)
        except Exception as e:
            log(c["name"], "FAILED", e)
    log("cities:", ", ".join(placed()))


if __name__ == "__main__":
    main()
