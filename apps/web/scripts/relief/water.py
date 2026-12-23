"""Where the picture's water is, for the viewer's moving water (water.js): small tiles, 128 pixels a game tile, of how far
each spot is from the shore, how deep it is and what liquid. From each block's where picture (what the camera saw at each
pixel, so bridges and hills in front stay dry) and the game's own water and ground.
    python water.py <out: relief_world/water> <blocks' folders, the best first>... 
R: how far inside the water in view, 128 on its edge, 8 a yard; G: yards from the nearest ground standing out of the
water, 2 a yard (boats, docks and rocks are edges of the view and no shore: nothing breaks on them); B: the liquid times 32,
and in what is left over how much land lies about, 0 to 31, so surf rolls in on a coast and not round every rock
(1 lake or river, 2 sea, 3 lava, 4 slime, 5 fel, 6 tainted by fel, 7 tar). Blocks and game tiles are kept beside the
blocks (../water), so a run after more have finished only takes the new ones."""
import collections, hashlib, itertools, json, math, os, re, sys, time
from pathlib import Path
import numpy as np
from PIL import Image
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
import adt, islesea
T = adt.tiles
PX, FINE, YARDS, BLOCK, OVER = 128, 256, 533.3333, 4, 0.125
GX0, GY0, COS, SIN = -17, -6, math.cos(math.radians(35)), math.sin(math.radians(35))
W, H = 91 * PX, round(57 * PX * COS)
LAVA = [(0, 57.5, 29.0, 67.5, 36.5), (1, 11.0, 34.0, 17.0, 40.0)]      # continent, then grid tiles x0, y0, x1, y1: Blackrock and the lands round it; Un'Goro's volcano
OCEANS = {2, 6, 10, 14, 1250, 1287, 1296}

def lattice():
    """Each block's continent, and each continent's game tiles (their file ids), as continent.py lays them."""
    votes, ids = collections.defaultdict(collections.Counter), {}
    for cid, (folder, _, dx, dy) in T.CONTINENTS.items():
        here = 0
        for f in (Path(os.environ["RELIEF_EXPORT"]) / "maps" / folder).glob("adt_*_*.obj"):
            m = re.match(r"adt_(\d+)_(\d+)\.obj$", f.name)
            if m: votes[(int(m[1]) + dx - GX0) // BLOCK * BLOCK + GX0, (int(m[2]) + dy - GY0) // BLOCK * BLOCK + GY0][cid] += 1; here = 1
        if here: ids[cid] = {at: f[0] for at, f in adt.wdt_ids(folder).items()}
    return {b: v.most_common(1)[0][0] for b, v in votes.items()}, ids

def nearest(on, reach=64):
    """For every pixel the row and column of the nearest one that is on, and how far, by jump flooding (within twice reach)."""
    n, m = on.shape; jj, ii = np.mgrid[0:n, 0:m].astype(np.int32)
    J, I = np.where(on, jj, -9999), np.where(on, ii, -9999); D = (J - jj) ** 2 + (I - ii) ** 2
    step = reach * 2
    while step > 1:
        step //= 2
        for a in (-step, 0, step):
            for b in (-step, 0, step):
                if not (a or b): continue
                to, fr = np.s_[max(0, a):n + min(0, a), max(0, b):m + min(0, b)], np.s_[max(0, -a):n + min(0, -a), max(0, -b):m + min(0, -b)]
                nJ, nI = J[fr], I[fr]; d = (nJ - jj[to]) ** 2 + (nI - ii[to]) ** 2; hit = d < D[to]
                D[to] = np.where(hit, d, D[to]); J[to] = np.where(hit, nJ, J[to]); I[to] = np.where(hit, nI, I[to])
    return J, I, np.sqrt(D.astype(np.float32))

def soft(a):
    for ax in (0, 1):
        for _ in range(3): a = (np.roll(a, 1, ax) + a * 2 + np.roll(a, -1, ax)) / 4
    return a

def blur(a, r):
    """A soft blur of r cells (three boxes)."""
    for ax in (0, 1):
        for _ in range(3):
            c = np.cumsum(np.concatenate([np.repeat(np.take(a, [0], ax), r + 1, ax), a, np.repeat(np.take(a, [-1], ax), r, ax)], ax), ax, dtype=np.float64)
            a = ((np.take(c, range(2 * r + 1, c.shape[ax]), ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), ax)) / (2 * r + 1)).astype(np.float32)
    return a

ART = {0: ("1269", 0), 1: ("1269", 1), 2: ("1177", 1), 3: ("1177", 0)}       # LiquidType, and which of its textures
def art(out):
    """The game's own lava and fel for seaflow.js (Forever's): fel, the scum on it, lava's bright threads and its body."""
    (out / "liquid").mkdir(exist_ok=True); rows = T.table("LiquidTypeXTexture")
    for n, (kind, order) in ART.items():
        f = next(int(r["FileDataID"]) for r in rows if r["LiquidTypeID"] == kind and int(r["OrderIndex"]) == order)
        tmp = out / "liquid" / "art.blp"; tmp.write_bytes(T.casc(f)); im = T.blp(tmp).convert("RGB"); tmp.unlink()
        im.resize((512, 512), Image.LANCZOS).save(out / "liquid" / f"{n}.jpg", quality=93)

def shine(kind, out):
    """The light lava, fel and slime (red, green, blue) throw over the land round them, a pixel every 8 of kind's: glow.png.
    Bloom as games make it, blurs of several widths added up (tight and bright to very wide and faint); its root is kept, so
    that the faint far end is smooth."""
    q = 8; h, w = kind.shape[0] // q, kind.shape[1] // q; k = kind[:h * q, :w * q].reshape(h, q, w, q); lit = []
    for n in (3, 5, 4):
        a = (k == n).mean((1, 3)).astype(np.float32); lit.append(0.40 * blur(a, 1) + 0.34 * blur(a, 3) + 0.26 * blur(a, 8) if a.any() else a)
    Image.fromarray((np.sqrt(np.clip(np.dstack(lit), 0, 1)) * 255 + 0.5).astype(np.uint8)).save(out / "glow.png")

WIND = (0.80, 0.60)                                               # the way the open sea runs, east and south
def currents(kind, shore, out):
    """Which way the water goes, a pixel every 8 of kind's (17 yards): flow.png, red and green its way east and south, blue
    how much the sea is held between two shores, or how much fresh water runs. Rivers run the shortest way to the sea; straits and canals along themselves,
    whichever way is nearer the wind's; by a coast it bends in to the shore; the open sea goes with the wind."""
    q = 8; h, w = kind.shape[0] // q, kind.shape[1] // q; k = kind[:h * q, :w * q].reshape(h, q, w, q)
    wet, sea = 1 - shore[:h * q, :w * q].reshape(h, q, w, q).mean((1, 3)).astype(np.float32), (k == 2).mean((1, 3)).astype(np.float32)
    land = 1 - wet; wet = np.minimum(wet, np.maximum((k > 0).mean((1, 3)), 0.02)).astype(np.float32); vx, vy = np.full((h, w), WIND[0], np.float32), np.full((h, w), WIND[1], np.float32); held = np.zeros((h, w), np.float32)
    grad = lambda a: ((np.roll(a, -1, 1) - np.roll(a, 1, 1)) / 2, (np.roll(a, -1, 0) - np.roll(a, 1, 0)) / 2 * COS)  # (south is drawn shorter)
    # the narrower the look, the later, so a canal beats the strait it opens on
    for r in (22, 10, 4, 2):
        gx, gy = grad(blur(land, r)); size = blur(gx * gx + gy * gy, r) + 1e-9
        mx, my = blur(gx, r), blur(gy, r); one = np.clip((mx * mx + my * my) / size, 0, 1)                    # 1: a single shore, 0: one on each side
        xx, yy, xy = blur(gx * gx, r), blur(gy * gy, r), blur(gx * gy, r); a = 0.5 * np.arctan2(2 * xy, xx - yy) + math.pi / 2
        ax, ay = np.cos(a), np.sin(a); s = np.where(ax * WIND[0] + ay * WIND[1] < 0, -1, 1); ax, ay = ax * s, ay * s
        near = np.clip((np.sqrt(size) * r - 0.10) / 0.16, 0, 1); sided = np.sqrt((xx - yy) ** 2 + 4 * xy * xy) / size
        canal = near * np.clip((0.55 - one) / 0.35, 0, 1) * np.clip((sided - 0.25) / 0.3, 0, 1)
        n = np.sqrt(mx * mx + my * my) + 1e-9; to = near * np.clip((one - 0.45) / 0.3, 0, 1) * np.clip(0.55 + (mx * WIND[0] + my * WIND[1]) / n * 0.6, 0, 0.85) * (r <= 10)
        vx, vy = vx * (1 - to) + mx / n * to, vy * (1 - to) + my / n * to
        vx, vy = vx * (1 - canal) + ax * canal, vy * (1 - canal) + ay * canal; held = np.maximum(held * (1 - to), canal)
    # rivers: how far each spot of fresh water is from the sea, by water (over gaps of a few cells, where a bridge or a fall is)
    fresh = (wet > 0.12) & (sea < 0.12); go = blur(((wet > 0.12)).astype(np.float32), 1) > 0.02
    far = np.full((h, w), np.inf, np.float32); line = collections.deque()
    for y, x in zip(*np.nonzero(go & (sea >= 0.12) & (blur(fresh.astype(np.float32), 2) > 0))): far[y, x] = 0; line.append((y, x))
    inland = go & (sea < 0.12)
    while line:
        y, x = line.popleft(); d = far[y, x] + 1
        for j, i in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if 0 <= j < h and 0 <= i < w and inland[j, i] and d < far[j, i]: far[j, i] = d; line.append((j, i))
    known = np.isfinite(far) & inland; f0 = np.where(known, far, 0); kn = known.astype(np.float32)
    level = lambda a: blur(a * kn, 1) / np.maximum(blur(kn, 1), 1e-3)
    f1 = np.where(known, level(f0), 0); dx = np.zeros((h, w), np.float32); dy = dx.copy()
    for ax_, d_ in ((1, dx), (0, dy)):
        for step in (1, -1):
            ok = known & np.roll(known, -step, ax_); d_ -= np.where(ok, (np.roll(f1, -step, ax_) - f1) * step, 0)
    dy *= 1 / COS; dx, dy = blur(dx, 2), blur(dy, 2); n = np.hypot(dx, dy); strong = np.clip(n / 0.25, 0, 1) * known
    n = np.maximum(n, 1e-6); vx = vx * (1 - strong) + dx / n * strong; vy = vy * (1 - strong) + dy / n * strong; 
    # fresh water stands still but for its rivers: not a pond or lake with no way to the sea, nor where a river opens out
    # into a lake. Blue says so there (0 still, 1 running), as it says how held the sea is
    lake = blur((blur(wet, 3) > 0.80).astype(np.float32), 5) > 0.02
    held = np.where(sea < 0.12, strong * ~lake, held).astype(np.float32)
    # lava runs down its mountain, which as we look at it is mostly down the picture
    hot = (k == 3).mean((1, 3)) > 0.05; vx = np.where(hot, 0.15, vx); vy = np.where(hot, 0.99, vy)
    # smoothed over the water, and carried on under the shores
    wt = wet + 1e-4; b = blur(wt, 2); vx, vy, held = blur(vx * wt, 2) / b, blur(vy * wt, 2) / b, blur(held * wt, 2) / b
    n = np.maximum(np.hypot(vx, vy), 1e-3)
    Image.fromarray(np.dstack([vx / n * 127 + 128, vy / n * 127 + 128, np.clip(held, 0, 1) * 255]).astype(np.uint8)).save(out / "flow.png")
    return w, h

def ground(job):
    """A game tile's heights and water, 128 a side: heights at the cells' corners (129), level (nan: dry) and liquid."""
    fid, keep = job
    if keep.exists(): return
    h, w, k = adt.read(fid)
    kinds = adt.liquid_kinds(); v = np.zeros(k.shape, np.uint8)
    for q in np.unique(k[np.isfinite(w)]): v[k == q] = kinds[int(q)] + 2 if int(q) in kinds else 2 if int(q) in OCEANS else 1
    np.savez_compressed(keep, h=h.astype(np.float32), w=w.astype(np.float32), k=v)

def block(job):
    """One block's water as the camera sees it, FINE pixels a game tile: liquid (0 dry) and depth."""
    where, gx, gy, cid, tiles, keep = job
    n, m = BLOCK + 2, BLOCK * FINE                                # the block's tiles and one round it, with two more south
    hh = np.full(((n + 2) * 128 + 1, n * 128 + 1), np.nan, np.float32); ww = np.full(((n + 2) * 128, n * 128), np.nan, np.float32); kk = np.zeros(ww.shape, np.uint8)
    for j in range(n + 2):
        for i in range(n):
            f = tiles.get((gx - 1 + i, gy - 1 + j))
            if f is None or not Path(f).exists(): continue
            z = np.load(f); a, b = j * 128, i * 128
            hh[a:a + 129, b:b + 129] = z["h"]; ww[a:a + 128, b:b + 128] = z["w"]; kk[a:a + 128, b:b + 128] = z["k"]
    pic = Image.open(where).convert("RGB")
    s = pic.width / (BLOCK + 2 * OVER)                            # its pixels a tile
    rows = round((gy + BLOCK - GY0) * FINE * COS) - round((gy - GY0) * FINE * COS)
    x0, y0 = OVER * s, OVER * s * COS
    # nearest: a height between two others is neither
    p = np.asarray(pic.transform((m, rows), Image.AFFINE, (BLOCK * s / m, 0, x0, 0, BLOCK * s * COS / rows, y0), Image.NEAREST))
    seen = p[..., 2].astype(np.float32) / 255 * 800 - 200
    jj, ii = np.mgrid[0:rows, 0:m].astype(np.float32)
    e = (ii + 0.5) / FINE + 1; base = (jj + 0.5) / rows * BLOCK + 1  # grid tiles from the margin's corner, were it at sea level
    def at(level):
        nn = base + level / YARDS * SIN / COS                     # what stands higher is drawn further north
        c, r = e * 128, nn * 128
        ci, ri = np.clip(c.astype(int), 0, ww.shape[1] - 1), np.clip(r.astype(int), 0, ww.shape[0] - 1)
        fx, fy = np.clip(c - ci, 0, 1), np.clip(r - ri, 0, 1)
        g = (hh[ri, ci] * (1 - fx) + hh[ri, ci + 1] * fx) * (1 - fy) + (hh[ri + 1, ci] * (1 - fx) + hh[ri + 1, ci + 1] * fx) * fy
        return ww[ri, ci], g, kk[ri, ci]
    lv, g, k = at(seen)
    # ground out of the water: where what is seen is the ground itself, and no water lies over it. The rest of what is dry
    # stands in or over water: a hull, a deck, a rock
    shore = (np.abs(seen - g) < 9) & ~(np.isfinite(lv) & (g < lv - 0.1)) & np.isfinite(g)
    ground_seen = g; lv = np.where(np.isfinite(lv), lv, seen); lv, g, k = at(lv)
    wet = np.isfinite(lv) & (np.abs(seen - lv) < 3.5) & (g < lv)
    kind = np.where(wet, k, 0); depth = np.where(wet, lv - g, 0)
    # the sea past the game's own (bounds.py's floor, and no game tile at all) lies at its level
    isle = cid == 2991; z0 = islesea.LEVEL if isle else 0
    sea = ~wet & (np.abs(seen - z0) < 2.2) & (~np.isfinite(g) | (g < z0 - 1) | isle)
    kind = np.where(sea, 2, kind); depth = np.where(sea, np.where(np.isfinite(g) & (g < z0), z0 - g, 100), depth)
    # The where picture's heights stop at 600 yards, and Zephras Isle stands to 1460, Teldrassil and Hyjal nearly as high: up there the lakes (and Hyjal's fel) are found by the
    # game's ground alone, the first of it or of its water that the slanting view meets, from the south
    high = p[..., 2] == 255
    if high.any():
        met = ~high
        for off in range(int(1500 / YARDS * SIN / COS * FINE), 0, -1):
            nn = base + off / FINE; tall = off / FINE * YARDS * COS / SIN
            ri, ci = np.clip((nn * 128).astype(int), 0, ww.shape[0] - 1), np.clip((e * 128).astype(int), 0, ww.shape[1] - 1)
            w_, g_ = np.nan_to_num(ww[ri, ci], nan=-9e9), hh[ri, ci]; hit = ~met & (np.maximum(w_, np.nan_to_num(g_, nan=-9e9)) >= tall)
            lake = hit & (w_ > g_); kind = np.where(lake, kk[ri, ci], kind); depth = np.where(lake, w_ - g_, depth); met |= hit
            if met.all(): break
    # A dock's deck or a boat's side near the water's own height passes for water by height alone. The renderer's own water
    # picture settles it where a block has kept one (canals and pools inside buildings with it); else its colour does:
    # planks are redder than water, more allowed the shallower it is, where a red floor shows through
    fit = lambda name, how: np.asarray(Image.open(where.with_name(name)).convert("RGB").transform((m, rows), Image.AFFINE, (BLOCK * s / m, 0, x0, 0, BLOCK * s * COS / rows, y0), how)).astype(np.float32)
    if where.with_name("zone_water.png").exists():
        real = fit("zone_water.png", Image.BILINEAR)[..., 0] > 127; melt = np.isin(kind, (3, 4, 5, 7))
        kind = np.where(real & (kind == 0), 1, np.where(real | melt, kind, 0)); depth = np.where(real & (depth == 0), 4, depth)
    elif where.with_name("zone_f.png").exists():
        c = fit("zone_f.png", Image.BILINEAR); red = c[..., 0] - c[..., 2]
        wood = np.isin(kind, (1, 2)) & (red > np.interp(depth, (0, 1, 2, 5, 9), (90, 60, 45, 30, 15)))
        for _ in range(2):                                        # specks are the picture's grain, not planks
            f = np.pad(wood.astype(np.uint8), 1); wood = sum(np.roll(f, (a, b), (0, 1)) for a in (-1, 0, 1) for b in (-1, 0, 1))[1:-1, 1:-1] >= 5
        kind = np.where(wood, 0, kind)
        # and scraps of reddish water left shut in between planks and sand are more of the same
        kind = np.where(np.isin(kind, (1, 2)) & (red > 18) & (depth < 4) & (blur((kind > 0).astype(np.float32), 5) < 0.45), 0, kind)
    # Lava painted into the ground, with no liquid there in the game (Blackrock Mountain's streams, the Burning Steppes'
    # pools), known by its colour where such ground is (LAVA); and scraps of fel or lava at the edge of the game's own
    if where.with_name("zone_f.png").exists():
        if "c" not in locals(): c = fit("zone_f.png", Image.BILINEAR)
        R, G, B = c[..., 0], c[..., 1], c[..., 2]
        def spread(seed, over, times):
            for _ in range(times): seed = over & (blur(seed.astype(np.float32), 1) > 0.02)
            return seed
        if any(x0_ < gx + BLOCK and x1_ > gx and y0_ < gy + BLOCK and y1_ > gy for ci, x0_, y0_, x1_, y1_ in LAVA if ci == cid):
            core = (kind == 0) & (R > 120) & (G < R * 0.33) & (B < R * 0.20) & (np.abs(seen - ground_seen) < 12)
            core &= blur(core.astype(np.float32), 2) > 0.45
            kind = np.where(spread(core, (kind == 0) & (R > 95) & (G < R * 0.70) & (B < R * 0.38) & (np.abs(seen - ground_seen) < 20), 9), 3, kind)
        # up where only the ground tells where fel lies, a bridge over it is told by its colour: planks are not green (Hyjal's)
        kind = np.where((kind == 5) & (p[..., 2] == 255) & (G < R * 1.25), 0, kind)
        for q, like in ((5, (G > 80) & (G > R * 1.6) & (B < G * 0.5)), (3, (R > 110) & (G < R * 0.42) & (B < R * 0.25))):
            if (kind == q).any(): kind = np.where(spread(kind == q, ((kind == 0) & like) | (kind == q), 10), q, kind)
    # an islet of forty yards or so is no coast either: only land joined to something broad is
    shore &= kind == 0; broad = blur(shore.astype(np.float32), 7) > 0.62; shore &= blur(broad.astype(np.float32), 9) > 0.004
    np.savez_compressed(keep, kind=kind.astype(np.uint8), shore=shore)

def tile(job):
    x, y, k, land, out = job                                      # with a margin of 128 round the tile, FINE
    wet = k > 0
    if not wet.any(): return None
    if wet.all(): sd = np.full(k.shape, 99, np.float32)
    else:
        dry = nearest(~wet, 16)[2]; J, I, far = nearest(wet, 16)
        sd = soft(soft(soft(np.where(wet, np.minimum(dry, 32) - 0.5, 0.5 - np.minimum(far, 32))))) * YARDS / FINE      # the cells' stairs rounded off
        # (but nothing narrow lost with them: a footbridge over a pool stays above it)
        sd = np.minimum(sd, soft(np.where(wet, np.minimum(dry, 32) - 0.5, 0.5 - np.minimum(far, 32))) * YARDS / FINE + 1.0)
        k = np.where(far < 30, k[np.clip(J, 0, k.shape[0] - 1), np.clip(I, 0, k.shape[1] - 1)], k)   # the liquid runs on under its edge, so no two are mixed there
    c = slice(128, 128 + 512)
    if not (sd[c, c] > -8).any(): return None
    half = lambda a: a[c, c].reshape(256, 2, 256, 2).mean((1, 3))
    if land.any():                                                # (at half the size: it is smooth)
        g = nearest(land.reshape(land.shape[0] // 2, 2, -1, 2).any((1, 3)), 32)[2]; off = soft(np.minimum(g, 64))[64:320, 64:320] * 2 * YARDS / FINE
    else: off = np.full((256, 256), 127.5)
    rgb = np.dstack([np.clip(128 + half(sd) * 8, 0, 255), np.clip(off * 2, 0, 255), k[c, c][::2, ::2] * 32.0])
    p = out / f"{x}_{y}.png"; Image.fromarray((rgb + 0.5).astype(np.uint8)).save(p)
    return x, y

def main():
    out, dirs = Path(sys.argv[1]), [Path(a) for a in sys.argv[2:]]
    keep = dirs[0].parent / "water"; (keep / "tiles").mkdir(parents=True, exist_ok=True); t0 = time.time()
    owner, ids = lattice()
    jobs, need = [], {}
    for (gx, gy), cid in owner.items():
        src = next((d / f"{gx}_{gy}" / "zone_where.png" for d in dirs if (d / f"{gx}_{gy}" / "zone_where.png").exists()), None)
        if not src: continue
        _, _, dx, dy = T.CONTINENTS[cid]; tl = {}
        for j in range(-1, BLOCK + 3):
            for i in range(-1, BLOCK + 1):
                f = ids[cid].get((gx + i - dx, gy + j - dy))
                if f: p = keep / "tiles" / f"{f}.npz"; tl[gx + i, gy + j] = str(p); need[f] = p
        k = keep / f"{gx}_{gy}.npz"
        if not k.exists() or k.stat().st_mtime < src.stat().st_mtime: jobs.append((src, gx, gy, cid, tl, k))
    todo = [(f, p) for f, p in need.items() if not p.exists()]
    print(len(jobs), "blocks and", len(todo), "game tiles to read", flush=True)
    with ProcessPoolExecutor(int(os.environ.get("WATER_CORES", 4))) as ex:
        list(ex.map(ground, todo, chunksize=4)); print("tiles", round(time.time() - t0), "s", flush=True)
        list(ex.map(block, jobs)); print("blocks", round(time.time() - t0), "s", flush=True)
        FW, FH = 91 * FINE, math.ceil(57 * FINE * COS / 512) * 512
        kind, shore = np.zeros((FH + 512, FW + 512), np.uint8), np.zeros((FH + 512, FW + 512), bool)
        # no block there: open sea, unless it is only not rendered yet (left still)
        kind[:] = 2
        for (gx, gy) in owner:
            r0, r1, c0 = round((gy - GY0) * FINE * COS), round((gy + BLOCK - GY0) * FINE * COS), (gx - GX0) * FINE
            k = keep / f"{gx}_{gy}.npz"; s = np.s_[r0 + 256:r1 + 256, c0 + 256:c0 + 256 + BLOCK * FINE]
            if k.exists():
                z = np.load(k); q = kind[s].shape[0]                  # (the last row runs on below the picture)
                kind[s], shore[s] = z["kind"][:q], z["shore"][:q]
            else: kind[s] = 0
        lv = 6; (out / str(lv)).mkdir(parents=True, exist_ok=True)
        def cuts():
            for y in range(FH // 512):
                for x in range(math.ceil(FW / 512)):
                    a = np.s_[y * 512:y * 512 + 1024, x * 512:x * 512 + 1024]; k, d = kind[a], shore[a]
                    if k.shape != (1024, 1024):
                        g = 1024 - k.shape[1]; k, d = np.pad(k, ((0, 0), (0, g)), constant_values=2), np.pad(d, ((0, 0), (0, g)), constant_values=False)
                    yield x, y, k[128:-128, 128:-128].copy(), d[128:-128, 128:-128].copy(), out / str(lv)
        # a few at a time, not to fill the memory; and only those that changed since the last run (sums.json)
        sums_at, got, it = keep / "sums.json", [], cuts(); sums = json.loads(sums_at.read_text()) if sums_at.exists() else {}
        while lot := list(itertools.islice(it, 48)):
            new = []
            for q in lot:
                name = f"{q[0]}_{q[1]}"; h = hashlib.md5(q[2].tobytes() + q[3].tobytes()).hexdigest(); old = sums.get(name)
                if old and old[0] == h and (not old[1] or (out / str(lv) / f"{name}.png").exists()):
                    if old[1]: got.append((q[0], q[1]))
                else: new.append((q, name, h))
            for (q, name, h), t in zip(new, ex.map(tile, [n[0] for n in new])):
                sums[name] = [h, bool(t)]
                if t: got.append(t)
                else: (out / str(lv) / f"{name}.png").unlink(missing_ok=True)
            sums_at.write_text(json.dumps(sums))
        has = {lv: sorted(got)}
        # how much land lies within some 130 yards of each spot
        q = 8; land = shore[:FH + 512, :(FW + 512) // q * q]; land = land.reshape(land.shape[0] // q, q, -1, q).mean((1, 3)).astype(np.float32)
        for _ in range(3):
            for ax in (0, 1):
                c = np.cumsum(np.concatenate([np.repeat(np.take(land, [0], ax), 5, ax), land, np.repeat(np.take(land, [-1], ax), 4, ax)], ax), ax)
                land = (np.take(c, range(8, c.shape[ax]), ax) - np.concatenate([np.zeros_like(np.take(c, [0], ax)), np.take(c, range(0, c.shape[ax] - 9), ax)], ax)) / 9
        fw, fh = currents(kind[256:256 + FH, 256:256 + FW // 8 * 8], shore[256:256 + FH, 256:256 + FW // 8 * 8], out)
        shine(kind[256:256 + FH, 256:256 + FW // 8 * 8], out); art(out)
        share = Image.fromarray(np.clip(land * 1.5, 0, 1))
        def about(at):
            x, y = at; p = out / str(lv) / f"{x}_{y}.png"; a = np.asarray(Image.open(p)).copy(); o = 256 / q
            s = np.asarray(share.transform((256, 256), Image.AFFINE, (2 / q, 0, o + x * 512 / q, 0, 2 / q, o + y * 512 / q), Image.BILINEAR))
            b = a[..., 2] // 32 * 32 + np.round(s * 31).astype(np.uint8)
            if (b != a[..., 2]).any(): a[..., 2] = b; Image.fromarray(a).save(p)
        with ThreadPoolExecutor(6) as tx: list(tx.map(about, has[lv]))
    print("shores", round(time.time() - t0), "s", flush=True)
    while lv > 0:
        up = {(x // 2, y // 2) for x, y in has[lv]}; (out / str(lv - 1)).mkdir(exist_ok=True)
        for x, y in up:
            im = np.zeros((512, 512, 3), np.uint8)
            for i in (0, 1):
                for j in (0, 1):
                    p = out / str(lv) / f"{2 * x + i}_{2 * y + j}.png"
                    if (2 * x + i, 2 * y + j) in set(has[lv]): im[j * 256:j * 256 + 256, i * 256:i * 256 + 256] = np.asarray(Image.open(p))
            q = im.reshape(256, 2, 256, 2, 3).astype(np.float32); m = q.mean((1, 3)); b = q[..., 2]; k = (b // 32).max((1, 3)); m[..., 2] = np.minimum(k * 32 + (b % 32).mean((1, 3)), k * 32 + 31)
            Image.fromarray((m + 0.5).astype(np.uint8)).save(out / str(lv - 1) / f"{x}_{y}.png")
        has[lv - 1] = sorted(up); lv -= 1
    (out / "water.js").write_text("window.RELIEF_WATER = " + json.dumps({"tile": 256, "levels": 6, "px": PX, "updated": time.strftime("%Y-%m-%d %H:%M"),
        "flow": [fw, fh], "glow": 1, "liquid": 1, "has": {str(l): [f"{x}_{y}" for x, y in v] for l, v in has.items()}}) + ";\n")
    print("done", round(time.time() - t0), "s;", sum(map(len, has.values())), "tiles", round(sum(f.stat().st_size for f in out.rglob("*.png")) / 1e6, 1), "MB")

if __name__ == "__main__":
    main()
