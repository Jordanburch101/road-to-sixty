"""Renders a whole continent, block by block, into a zoomable picture for the browser (viewer.html): each block of
BLOCK x BLOCK tiles runs the whole pipeline (blend_prep, fine, hires, unfinished, scatter, Blender, finish) with
preset.json's look, a little wider than its own tiles so the soft focus and the denoiser have no edge, then is cut to
its own tiles and laid into a tile pyramid (256 px tiles, level 0 the whole continent in one). Blocks already done are
skipped, so a stopped run carries on where it was; the viewer fills in as blocks finish. Only blocks with land in the
export are rendered; the rest is sea, the viewer's background.

The picture is the tilted view (preset's tilt): a tile is px wide and px * cos(tilt) tall, each placed from the
continent's corner at sea level, so blocks meet whichever one rendered a spot; the where images (each pixel's world
spot) are kept beside the renders, to place journeys on the picture later.

Both continents share the map-tiles grid and one picture: the lattice is every continent's exported tiles
(maps/<map>/adt_X_Y.obj, grid = X + DX, Y + DY, as map-tiles.py places them), anchored on the Eastern Kingdoms' blocks
so their names stay as they were, and each block is rendered as its own continent (RELIEF_CONTINENT for its steps). The
sea between them is the background.

Usage: python continent.py work_folder out_folder [px a tile] [only gx,gy ...] [--relay] [--cities city_work_folder] [--share 1-0]
  RELIEF_EXPORT names the wow.export export (required), RELIEF_CACHE the download cache. --relay lays the blocks
  already rendered (their zone_f.png) into the picture again without rendering, as when the picture's size changes."""
import functools, json, math, os, re, shutil, subprocess, sys, time, ctypes
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

Image.MAX_IMAGE_PIXELS = None
HERE = Path(__file__).resolve().parent
import adt
import gpu
import deepsea, islemist, islesea
import cont               # (gives Zephras Isle its place on the grid)
# Eastern Kingdoms, Kalimdor, Zephras Isle (in the sea between them, where the addon draws it): (map, uiMap, dx, dy)
CONTINENTS = {cid: adt.tiles.CONTINENTS[cid] for cid in (0, 1, cont.ISLE)}
ANCHOR = (51, 6)          # the Eastern Kingdoms' first block, as the lattice had it before Kalimdor joined
BLOCK = 4                 # tiles a side, rendered as one Blender scene
OVER = 0.125              # tiles rendered beyond each side, cut away after the finish
TILE_PX = 256             # the pyramid's tiles
SEA = (30, 62, 82)        # the open sea as rendered and finished (the real water, deep): the background of tiles, and of blocks not rendered
DEEP = tuple(int(v) for v in os.environ.get("RELIEF_SEA", "").split(",") if v)   # a deeper colour for it (deepsea.py): r,g,b
DEEP = DEEP and deepsea.kept(DEEP)                # (as a tile gives it back, so the page round the tiles matches them)
OPEN = DEEP or SEA
DETAIL = os.environ.get("RELIEF_DETAIL") == "1"    # what stands in buildings and on ships (sails, crates, lamps) and things from 2
                          # yards across drawn too, as in the cities' close-ups
ISLE_SOUTH = 1            # tiles prepared further south for Zephras Isle: its ground stands up to 1460 yards high, and the
                          # tilt lifts it nearly two tiles up the picture, into the block north of its own
ISLE_WHERE = math.ceil((islesea.LEVEL + 200) / 800 * 255)   # the where pass's height (blue) of the isle's sea
ISLE_LOW = ISLE_WHERE + 3 # and from which the isle stands out of it
ISLE_FADE = 0.6           # tiles from the isle's shore where its own sea has faded into SEA
ISLE_EDGE = 1.0           # tiles in from the isle's outermost blocks' edges over which its mist thins to nothing
ISLE_STEP = 16            # pixels: how coarsely that fade is worked out

work, out = Path(sys.argv[1]), Path(sys.argv[2])
px = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 512
only = {tuple(int(v) for v in a.split(",")) for a in sys.argv[4:] if "," in a}
relay = "--relay" in sys.argv
export = Path(os.environ["RELIEF_EXPORT"])
preset = json.loads((HERE / "preset.json").read_text())
blender = os.environ.get("BLENDER") or next(
    (str(p) for p in sorted(Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe"))[::-1]), "blender")
look = preset["continent"]
TILT = dict(preset["render"], **look["render"])["tilt"]
cos_t = math.cos(math.radians(TILT))

# the lattice: every continent's exported tiles, as grid tiles, and which continent each is
have = {}
for cid, (folder, _, cdx, cdy) in CONTINENTS.items():
    for f in (export / "maps" / folder).glob("adt_*_*.obj"):
        m = re.match(r"adt_(\d+)_(\d+)\.obj$", f.name)
        if m:
            have[(int(m[1]) + cdx, int(m[2]) + cdy)] = cid
lo_x, gx1 = min(x for x, _ in have), max(x for x, _ in have)
lo_y, gy1 = min(y for _, y in have), max(y for _, y in have)
gx0 = ANCHOR[0] - BLOCK * math.ceil(max(0, ANCHOR[0] - lo_x) / BLOCK)     # whole blocks out from the anchor
gy0 = ANCHOR[1] - BLOCK * math.ceil(max(0, ANCHOR[1] - lo_y) / BLOCK)
owner = {}
for y in range(gy0, gy1 + 1, BLOCK):
    for x in range(gx0, gx1 + 1, BLOCK):
        ids = [have[(x + i, y + j)] for i in range(BLOCK) for j in range(BLOCK) if (x + i, y + j) in have]
        if ids:
            owner[(x, y)] = max(set(ids), key=ids.count)              # the continents never share a block
blocks = list(owner)
cols, rows = gx1 - gx0 + 1, gy1 - gy0 + 1
W, H = cols * px, int(round(rows * px * cos_t))
levels = max(0, math.ceil(math.log2(max(W, H) / TILE_PX)))
out.mkdir(parents=True, exist_ok=True)
work.mkdir(parents=True, exist_ok=True)


def log(*a):
    line = time.strftime("%H:%M:%S ") + " ".join(str(v) for v in a)
    print(line, flush=True)
    with open(work / "continent.log", "a", encoding="utf-8") as f:
        f.write(line + "\n")


def manifest(done):
    # blocks on the map: every block laid, counted from the disk (a run of only some blocks knows only its own)
    on_map = sum((work / f"{b[0]}_{b[1]}" / "laid").exists() for b in blocks)
    m = dict(width=W, height=H, tile=TILE_PX, levels=levels, px=px, tilt=TILT,
             sea=list(OPEN), grid=[gx0, gy0], blocks=len(blocks), done=on_map, updated=time.strftime("%Y-%m-%d %H:%M"))
    (out / "manifest.js").write_text("window.RELIEF = " + json.dumps(m) + ";\n")


def run(args, **kw):
    r = subprocess.run(args, cwd=HERE, capture_output=True, text=True, **kw)
    if r.returncode:
        raise RuntimeError(f"{Path(args[1]).name if len(args) > 1 else args[0]} failed:\n{r.stdout[-2000:]}\n{r.stderr[-2000:]}")
    return r.stdout


def render_block(gx, gy):
    """The block whose own tiles start at grid (gx, gy): its finished, uncut picture (and where image) in its folder."""
    d = work / f"{gx}_{gy}"
    if d.exists():
        shutil.rmtree(d)                  # unfinished.py changes the block's files in place: start again from prep
    d.mkdir(parents=True)
    t = time.time()
    cid = owner[(gx, gy)]
    folder_, _, DX, DY = CONTINENTS[cid]
    env = dict(os.environ, WILD=json.dumps(preset["wild"]), RELIEF_CONTINENT=str(cid))
    # land so high that it stands in the picture well north of its place (preset's wooded, with high: Teldrassil): the block
    # must know what lies further south, as for the isle
    tall = [w for w in look["wooded"] if w["continent"] == cid and gx < w["x"][1] + DX and gx + BLOCK > w["x"][0] + DX
            and gy < w["y"][1] + DY and gy + BLOCK > w["y"][0] + DY - w["high"] * math.tan(math.radians(TILT)) / 533.33]
    # other land too high for a block's one tile of margin (preset's south: the block it stands into, and how high it is):
    # left out, bare background showed where Hyjal's slopes should be
    south = look.get("south", {}).get(f"{gx}_{gy}", 0)
    more = ISLE_SOUTH if cid == cont.ISLE or tall else 0
    more = max(more, math.ceil(south * math.tan(math.radians(TILT)) / 533.33) - 1)
    n, ex = str(BLOCK + more), export.as_posix()
    run([sys.executable, "blend_prep.py", str(gx), str(gy), n, str(d)], env=env)
    run([sys.executable, "wmowater.py", str(d), str(gx), str(gy), n], env=env)          # water inside buildings: canals, moats
    run([sys.executable, "fine.py", str(d), str(gx), str(gy), n], env=env)
    run([sys.executable, "hires.py", str(d), str(gx), str(gy), n, ex, str(look["hires"])], env=env)
    if cid == cont.ISLE:
        run([sys.executable, "islesea.py", str(d), str(gx), str(gy), n], env=env)       # the sea its game files lack
    run([sys.executable, "glow.py", str(d), str(gx), str(gy), n], env=env)               # ground that gives out light
    run([sys.executable, "unfinished.py", str(d), str(gx), str(gy), n, ex, (export / look["paving"]).as_posix()], env=env)
    run([sys.executable, "scatter.py", str(d), str(gx), str(gy), n, ex], env=env)
    run([sys.executable, "far.py", str(d), str(gx), str(gy), n], env=env)                # high land whose shadow reaches in from beyond
    log(gx, gy, "prepared in", round(time.time() - t), "s")
    r = dict(preset["render"], **look["render"])
    r.update(px=px, name="zone", colour="colour_hi.png", wowexport=ex, block=[gx - 1 - DX, gy - 1 - DY], where=1, water_mask=1, map=folder_)
    r["wooded"] = look["wooded"]
    if tall:
        r["high"] = max(w["high"] for w in tall)
    if south:
        r["high"] = max(south, r.get("high", 400))
    if DETAIL:
        r.update(building_props=1, min_size=2.0)
    trees = os.environ.get("RELIEF_TREES")           # 1: the game's own trees and bushes, where it has them; bare:
    if trees:                                        # without their leaves (leafless.py); bushes: only the small plants
        r["game_trees"] = 1 if trees == "1" else trees
    if (d / "fill_ModelPlacementInformation.csv").exists():    # scatter.py writes none where no game trees are near
        r["extra_csv"] = [(d / "fill_ModelPlacementInformation.csv").as_posix()]
    wall, pave = (export / look["wall"]).as_posix(), (export / look["paving"]).as_posix()
    r["restyle_groups"] = {"21138_set0.obj": {"prefix": ["mountains"], "wall": wall, "top": pave, "top_size": 5.0,
                                              "stone_above": 300}}
    if (d / "stone_mask.png").exists():
        r.update(stone_mask=(d / "stone_mask.png").as_posix(), stone_wall=wall)
    if (d / "towers.json").exists() and json.loads((d / "towers.json").read_text()):
        r.update(towers=(d / "towers.json").as_posix(),
                 tower_top={"model": (export / look["tower_top"]).as_posix(), "groups": ["towerexterior15", "towerexterior7"],
                            "floor": "towerexterior7", "floor_tex": pave})
    v = 1 - OVER, BLOCK + 2 * OVER
    # a block too much for the graphics card's memory is drawn again with less standing on it, rather than not at all
    for less in ([{}, dict(min_size=5.0), dict(min_size=5.0, building_props=0)] if DETAIL else [{}]):
        r.update(less)
        try:
            with gpu.turn():              # one Blender at a time
                run([blender, "-b", "-P", "blend_render.py", "--", d.as_posix(), str(v[0]), str(v[0]), str(v[1]), str(v[1]), json.dumps(r)], env=env, timeout=5400)
        except (RuntimeError, subprocess.TimeoutExpired) as e:
            log(gx, gy, "Blender failed", less, str(e)[-300:])
        if (d / "zone.png").exists():     # Blender ends well even when the script fails
            break
        log(gx, gy, "no picture with", less or "everything")
    else:
        raise RuntimeError("Blender wrote no picture")
    if more:
        # the where image measured across the block's usual tiles, as notes.py and finish.py read it
        w = np.asarray(Image.open(d / "zone_where.png").convert("RGB")).astype(np.float32)
        k = (BLOCK + 2 + more) / (BLOCK + 2)
        spot = np.dstack([w[..., 0] * k, 255 - (255 - w[..., 1]) * k, w[..., 2]])
        spot[w.sum(2) == 0] = 0
        Image.fromarray(np.clip(spot + 0.5, 0, 255).astype(np.uint8)).save(d / "zone_where.png")
    fin = dict(look["finish"], block=[gx - 1, gy - 1], water_mask=str(d / "zone_water.png"))   # the shores mirrored in it
    if cid == cont.ISLE:
        fin["sea_cut"] = (ISLE_WHERE + 1.5) / 255       # no clouds' shadows or mist over its sea, which lies higher
    run([sys.executable, "finish.py", str(d / "zone.png"), str(d / "zone_f.png"), str(px), str(d / "zone_where.png"), json.dumps(fin)], env=env)
    # keep only the pictures: the block's ground files are hundreds of megabytes
    for f in d.iterdir():
        if f.name not in ("zone_f.png", "zone_where.png", "zone_water.png", "zone.png", "effects.json"):
            shutil.rmtree(f) if f.is_dir() else f.unlink()
    log(gx, gy, "rendered in", round(time.time() - t), "s")


def isle_near():
    """How near each spot of the picture is to Zephras Isle, 1 on it and by its shore, falling to 0 out at sea, as a
    small image (a pixel every ISLE_STEP) over all of the isle's blocks, from those rendered so far. One for all of
    them, so two blocks fade alike where they meet. Returns it with its corner, in blocks' pixels from the picture's."""
    isle = [b for b in blocks if owner[b] == cont.ISLE]
    x0, y0 = min(b[0] for b in isle) - 1, min(b[1] for b in isle) - 1
    x1, y1 = max(b[0] for b in isle) + BLOCK + 1, max(b[1] for b in isle) + BLOCK + 1
    ox, oy = round((x0 - gx0) * px), round((y0 - gy0) * px * cos_t)
    land = np.zeros((round((y1 - y0) * px * cos_t / ISLE_STEP), round((x1 - x0) * px / ISLE_STEP)), bool)
    for bx, by in isle:
        p = work / f"{bx}_{by}" / "zone_where.png"
        if not p.exists():
            continue
        w = np.asarray(Image.open(p).convert("RGB"))[..., 2] >= ISLE_LOW
        h, k = w.shape[0] // ISLE_STEP, w.shape[1] // ISLE_STEP
        w = w[:h * ISLE_STEP, :k * ISLE_STEP].reshape(h, ISLE_STEP, k, ISLE_STEP).any((1, 3))
        r = round(((by - OVER - gy0) * px * cos_t - oy) / ISLE_STEP)
        q = round(((bx - OVER - gx0) * px - ox) / ISLE_STEP)
        land[r:r + h, q:q + k] |= w
    reach = round(ISLE_FADE * px / ISLE_STEP)
    m = Image.fromarray(land.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(2 * (reach // 2) + 1))
    m = m.filter(ImageFilter.GaussianBlur(reach / 5))
    return m, ox, oy


def isle_sea(im, gx, gy):
    """A block of Zephras Isle with its own sea (islesea.py) kept by the shore and fading out into SEA, the flat open sea
    round it, so there is no edge where its blocks end."""
    m, ox, oy = isle_near()
    x, y = (round((gx - OVER - gx0) * px) - ox) / ISLE_STEP, (round((gy - OVER - gy0) * px * cos_t) - oy) / ISLE_STEP
    m = m.transform(im.size, Image.AFFINE, (1 / ISLE_STEP, 0, x, 0, 1 / ISLE_STEP, y), Image.BILINEAR)
    return Image.composite(im, Image.new("RGB", im.size, SEA), m)


def isle_mist(im, gx, gy):
    """A block of Zephras Isle with the mist round the isle over it (islemist.py), thinning out before the outermost
    blocks end, as the plain sea beyond them has none. Laid here only, so zone_f.png stays clear of it."""
    isle = [b for b in blocks if owner[b] == cont.ISLE]
    where = Image.open(work / f"{gx}_{gy}" / "zone_where.png")
    misty = islemist.veil(im, where, gx, gy, px, cos_t, islesea.LEVEL, islemist.outline(work, isle, islesea.LEVEL, cos_t))
    def thin(n, a, step, before, after):
        """1 along a side's n pixels (step a tile, the first at a tiles), falling to 0 at the isle's outer edges."""
        at = a + np.arange(n) / step
        d = np.minimum(at if before else np.inf, BLOCK - at if after else np.inf)
        t = np.clip(d / ISLE_EDGE, 0, 1)
        return np.broadcast_to(t * t * (3 - 2 * t), n)
    mx = thin(im.width, -OVER, px, (gx - BLOCK, gy) not in isle, (gx + BLOCK, gy) not in isle)
    my = thin(im.height, -OVER, px * cos_t, (gx, gy - BLOCK) not in isle, (gx, gy + BLOCK) not in isle)
    return Image.composite(misty, im, Image.fromarray((my[:, None] * mx[None, :] * 255 + 0.5).astype(np.uint8)))


def finished(gx, gy):
    """A finished block as it goes into the picture, but for the isle's mist and a deeper sea."""
    im = Image.open(work / f"{gx}_{gy}" / "zone_f.png").convert("RGB")
    return isle_sea(im, gx, gy) if owner[(gx, gy)] == cont.ISLE else im


def sea_at(gx, gy):
    """What deepsea.py needs with a block's picture: its heights, the sea's level in them, and the block's corner."""
    high = Image.open(work / f"{gx}_{gy}" / "zone_where.png").convert("RGB").getchannel("B")
    return high, ISLE_WHERE if owner[(gx, gy)] == cont.ISLE else 64, (gx - OVER - gx0) * px, (gy - OVER - gy0) * px * cos_t


@functools.lru_cache(1)
def sea_depths(near=None):
    """deepsea.py's map of the sea's depth, from every block rendered, or from those round the block near."""
    take = [b for b in blocks if (work / f"{b[0]}_{b[1]}" / "zone_f.png").exists() and (work / f"{b[0]}_{b[1]}" / "zone_where.png").exists()
            and (not near or max(abs(b[0] - near[0]), abs(b[1] - near[1])) <= BLOCK)]
    return deepsea.depths(((finished(*b), *sea_at(*b)) for b in take), (W, H), px)


def cities(folder, main):
    """The close-ups of the cities under the open sky (city.py's, in the map's folder main, their heights in its work
    folder) with the deeper sea, beside the map that has it: or a harbour's water changes as its close-up comes in."""
    (out / "cities").mkdir(exist_ok=True)
    for c in json.loads((main / "cities.js").read_text().split("=", 1)[1].rstrip().rstrip(";")):
        p = Path(folder) / c["name"] / "city_where.png"
        if c["cut"] or not p.exists():
            continue
        im = Image.open(main / c["file"]).convert("RGBA")
        high = Image.open(p).convert("RGB").getchannel("B")
        sea = deepsea.deepen(im.convert("RGB"), high, 64, sea_depths(), c["x"], c["y"], DEEP, c["w"] / im.width, px)
        sea.putalpha(im.getchannel("A"))
        sea.save(out / c["file"])
        log(c["name"], "given the deeper sea")


def under(lv, tx, ty):
    """A tile not laid yet, as the coarser level has that spot: a map laid over an older, coarser one keeps it round the
    blocks done so far. Open sea where there is none."""
    p = out / str(lv - 1) / f"{tx // 2}_{ty // 2}.jpg"
    if lv < 1 or not p.exists():
        return Image.new("RGB", (TILE_PX, TILE_PX), OPEN)
    h = TILE_PX // 2; x, y = tx % 2 * h, ty % 2 * h
    return Image.open(p).convert("RGB").crop((x, y, x + h, y + h)).resize((TILE_PX, TILE_PX), Image.BICUBIC)


def lay(gx, gy, done):
    """Lay a finished block into the pyramid's finest level, its edges faded into the neighbours laid already, then remake
    the coarser levels' tiles over it."""
    d = work / f"{gx}_{gy}"
    im = finished(gx, gy)
    if DEEP:
        high, level, x, y = sea_at(gx, gy)
        im = deepsea.deepen(im, high, level, sea_depths((gx, gy) if "--share" in sys.argv or only else None), x, y, DEEP, px=px)
    if owner[(gx, gy)] == cont.ISLE:
        im = isle_mist(im, gx, gy)
    # the picture's corner and the block's own corners, in continent pixels, from the continent's corner at sea level
    ox, oy = (gx - OVER - gx0) * px, (gy - OVER - gy0) * px * cos_t
    x0, x1 = round((gx - gx0) * px), min(W, round((gx + BLOCK - gx0) * px))
    y0, y1 = round((gy - gy0) * px * cos_t), min(H, round((gy + BLOCK - gy0) * px * cos_t))
    # the whole picture, its own tiles at full strength and the strip beyond them fading out over a neighbour already
    # laid (one not laid yet gets the strip at full strength, and fades its own over this when it comes): two blocks'
    # light differs a little, and a hard cut would show it as a line
    px0, py0 = round(ox), round(oy)
    def ramp(n, a, b, fade_lo, fade_hi):
        r = np.ones(n, np.float32)
        if fade_lo and a > 0:
            r[:a] = np.linspace(0, 1, a, endpoint=False)
        if fade_hi and b < n:
            r[b:] = np.linspace(1, 0, n - b, endpoint=False)
        return r
    mx = ramp(im.width, x0 - px0, x1 - px0, (gx - BLOCK, gy) in done, (gx + BLOCK, gy) in done)
    my = ramp(im.height, y0 - py0, y1 - py0, (gx, gy - BLOCK) in done, (gx, gy + BLOCK) in done)
    mask = Image.fromarray((np.minimum(my[:, None], mx[None, :]) * 255).astype(np.uint8))
    X0, Y0 = max(0, px0), max(0, py0)
    X1, Y1 = min(W, px0 + im.width), min(H, py0 + im.height)
    top = levels
    touched = set()
    for ty in range(Y0 // TILE_PX, (Y1 - 1) // TILE_PX + 1):
        for tx in range(X0 // TILE_PX, (X1 - 1) // TILE_PX + 1):
            p = out / str(top) / f"{tx}_{ty}.jpg"
            p.parent.mkdir(parents=True, exist_ok=True)
            tile = Image.open(p).convert("RGB") if p.exists() else under(top, tx, ty)
            tile.paste(im, (px0 - tx * TILE_PX, py0 - ty * TILE_PX), mask)
            tile.save(p, quality=88)
            touched.add((tx, ty))
    for lv in range(top - 1, -1, -1):
        touched = {(tx // 2, ty // 2) for tx, ty in touched}
        for tx, ty in touched:
            p = out / str(lv) / f"{tx}_{ty}.jpg"
            t = Image.open(p).convert("RGB").resize((TILE_PX * 2, TILE_PX * 2), Image.BICUBIC) if p.exists() else Image.new("RGB", (TILE_PX * 2, TILE_PX * 2), OPEN)
            for i in (0, 1):
                for j in (0, 1):
                    c = out / str(lv + 1) / f"{tx * 2 + i}_{ty * 2 + j}.jpg"
                    if c.exists():
                        t.paste(Image.open(c), (i * TILE_PX, j * TILE_PX))
            p.parent.mkdir(parents=True, exist_ok=True)
            t.resize((TILE_PX, TILE_PX), Image.LANCZOS).save(p, quality=88)


def alive(pid):
    h = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)
    if not h:
        return False
    # a process that has ended can still be opened while its parent keeps hold of it: its exit code tells (259: running)
    code = ctypes.c_ulong()
    ctypes.windll.kernel32.GetExitCodeProcess(h, ctypes.byref(code)); ctypes.windll.kernel32.CloseHandle(h)
    return code.value == 259


def share(todo):
    """The blocks shared among several of these runs at once, so one gets its next ready while another renders and the
    graphics card never waits. A block is taken by a file with the run's process in it; one left by a run that has died
    is free again."""
    for gx, gy in todo:
        d, claim = work / f"{gx}_{gy}", work / f"{gx}_{gy}.claim"
        if (d / "laid").exists():
            continue
        if claim.exists() and not alive(int(claim.read_text() or 0)):
            claim.unlink(missing_ok=True)
        try:
            with open(claim, "x") as f:
                f.write(str(os.getpid()))
        except FileExistsError:
            continue
        try:
            render_block(gx, gy)
            with gpu.turn(name="lay", poll=2):
                done = {b for b in blocks if (work / f"{b[0]}_{b[1]}" / "laid").exists()}
                lay(gx, gy, done)
                (d / "laid").write_text("")
                manifest(done)
        except Exception as e:
            log(gx, gy, "FAILED", str(e)[-600:])
        finally:
            claim.unlink(missing_ok=True)
    log("nothing left to take")


def main():
    # keep the PC awake while this runs (and only then): ES_CONTINUOUS | ES_SYSTEM_REQUIRED
    if os.name == "nt":
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)
    shutil.copy(HERE / "viewer.html", out / "index.html")
    if "--cities" in sys.argv:           # with RELIEF_SEA, out the deeper map's folder inside the map's: only its close-ups
        return cities(sys.argv[sys.argv.index("--cities") + 1], out.parent)
    todo = [b for b in blocks if not only or b in only]
    if "--share" in sys.argv:             # its continents in the order given, each from its middle out to the sea
        order = [int(v) for v in sys.argv[sys.argv.index("--share") + 1].split("-")]
        mid = {c: np.mean([b for b in blocks if owner[b] == c], axis=0) for c in order}
        todo = sorted((b for b in todo if owner[b] in order), key=lambda b: (order.index(owner[b]), math.dist(b, mid[owner[b]])))
        return share(todo)
    if relay:
        # the picture anew from the blocks rendered already: each laid where the lattice now puts it
        # (blocks laid before and not laid again now count as there, so an edge fades into them, not over them)
        laid = {b for b in blocks if b not in todo and (work / f"{b[0]}_{b[1]}" / "laid").exists()}
        count = 0
        for b in todo:
            if (work / f"{b[0]}_{b[1]}" / "zone_f.png").exists():
                with gpu.turn(name="lay", poll=2):
                    lay(b[0], b[1], laid)
                (work / f"{b[0]}_{b[1]}" / "laid").write_text("")
                laid.add(b)
                count += 1
        manifest(laid)
        log("relaid", count, "blocks;", W, "x", H, "px,", levels + 1, "levels")
        return
    done = {b for b in blocks if (work / f"{b[0]}_{b[1]}" / "laid").exists()}
    log(len(blocks), "blocks of land,", len(done), "done;", W, "x", H, "px,", levels + 1, "levels")
    manifest(done)
    for gx, gy in todo:
        if (gx, gy) in done:
            continue
        try:
            render_block(gx, gy)
            lay(gx, gy, done)
            (work / f"{gx}_{gy}" / "laid").write_text("")
            done.add((gx, gy))
            manifest(done)
        except Exception as e:
            log(gx, gy, "FAILED", e)
    log("finished:", len(done), "of", len(blocks), "blocks")


if __name__ == "__main__":
    main()
