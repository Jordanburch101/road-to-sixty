"""A small terrain engine for the holes in the game's map: it grows land of its own where the game has placeholder,
then paints it the way a game's terrain shader would.

Heights: ridged fractal noise (sharp crests, soft valleys) of the world's position, so neighbouring tiles agree, its
level and roughness taken from the real land around the hole; then erosion: thermal (slopes steeper than rock holds
slide down) and a cheap hydraulic pass (water gathers downhill and cuts where it runs), which gives the smooth gullies
real terrain has. Colours: the real ground round the hole is sampled by slope (flat ground, slopes, rock faces) and
the new land is painted from its own slope, with a little variation, as terrain textures blend in a game."""
import numpy as np
from PIL import Image
import look, bounds

def ridged(x, y, octaves, seed):
    """Ridged fractal noise, 0 to 1: crests where plain noise crosses zero, sharper at each octave. Each octave is
    turned by its own fixed angle, so the value noise's square grid never lines up and shows."""
    total, amp, norm, weight = 0.0, 1.0, 0.0, 1.0
    for o in range(octaves):
        th = 0.61 + o * 1.17
        u = x * np.cos(th) - y * np.sin(th); v = x * np.sin(th) + y * np.cos(th)
        n = 1 - np.abs(bounds.value_noise(u * 2 ** o, v * 2 ** o, seed + o))
        n = n * n * weight
        weight = np.clip(n * 2, 0, 1)
        total = total + n * amp; norm += amp; amp *= 0.5
    return total / norm

def rolling(x, y, octaves, seed):
    """Smooth fractal noise, -1 to 1, its octaves turned as ridged's are: rounded hills."""
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        th = 0.37 + o * 1.29
        u = x * np.cos(th) - y * np.sin(th); v = x * np.sin(th) + y * np.cos(th)
        total = total + bounds.value_noise(u * 2 ** o, v * 2 ** o, seed + o) * amp; norm += amp; amp *= 0.5
    return total / norm

def thermal(h, talus, rounds, rate=0.25):
    """Material on slopes steeper than talus (height per cell) slides to the lower neighbours."""
    for _ in range(rounds):
        moved = np.zeros_like(h)
        for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            nb = np.roll(np.roll(h, dy, 0), dx, 1)
            d = h - nb - talus
            flow = np.where(d > 0, d * rate / 4, 0)
            moved -= flow
            moved += np.roll(np.roll(flow, -dy, 0), -dx, 1)
        h = h + moved
    return h

def hydraulic(h, rounds, cut, smooth=1.0):
    """A cheap stand-in for water erosion: where many cells drain through a place (the flow gathered downhill),
    the ground is cut, more where it is steep, then softened, so valleys deepen into gullies and crests stay sharp."""
    for _ in range(rounds):
        gy, gx = np.gradient(h)
        slope = np.hypot(gx, gy)
        # flow: each cell's water passed down the slope, gathered over a few steps
        water = np.ones_like(h)
        acc = np.zeros_like(h)
        for _ in range(12):
            sx = np.clip(np.round(-gx / (slope + 1e-6)), -1, 1).astype(int)
            sy = np.clip(np.round(-gy / (slope + 1e-6)), -1, 1).astype(int)
            nxt = np.zeros_like(water)
            ys, xs = np.indices(h.shape)
            np.add.at(nxt, (np.clip(ys + sy, 0, h.shape[0] - 1), np.clip(xs + sx, 0, h.shape[1] - 1)), water)
            water = nxt
            acc += water
        h = h - cut * np.sqrt(acc) * np.minimum(slope, 2.0)
        h = look.blur(h, smooth) * 0.35 + h * 0.65
    return h


def droplets(h, where, count, steps, seed, P, world=None):
    """Water erosion by droplets, thousands at once: each starts somewhere in where, runs downhill with some
    momentum, picks up ground while it speeds up and has room to carry it, and drops it where it slows. Gullies
    are cut and crests left sharp, as rain shapes real land. h in yards on a grid of cells (yd yards a cell)."""
    rng = np.random.default_rng(seed)
    H, Wd = h.shape
    if world is not None:
        # Droplets start on a lattice fixed to the world, jittered by its position, so any block holding a place
        # rains on it alike and neighbouring tiles agree.
        (ax, ay), cell = world
        gy, gx = np.mgrid[0:H:cell, 0:Wd:cell]
        wxl = np.floor(ax * 128 / cell) + gx / cell; wyl = np.floor(ay * 128 / cell) + gy / cell
        jy = bounds._hash(wxl.astype(np.int64), wyl.astype(np.int64), 71) * cell
        jx = bounds._hash(wxl.astype(np.int64), wyl.astype(np.int64), 73) * cell
        py0 = (gy + jy).ravel(); px0 = (gx + jx).ravel()
        keep = (py0 < H - 1) & (px0 < Wd - 1)
        py0, px0 = py0[keep], px0[keep]
        keep = where[py0.astype(int), px0.astype(int)]
        starts = (py0[keep], px0[keep])
        count = len(starts[0])
    ys, xs = np.nonzero(where)
    if len(ys) == 0: return h
    h = np.nan_to_num(h.astype(np.float64), nan=float(np.nanmean(h))).copy()
    inertia, capacity, deposit, erode, evap, gravity, radius = P["inertia"], P["capacity"], P["deposit"], P["erode"], 0.02, 4.0, 1
    batch = 4096
    for start in range(0, count, batch):
        n = min(batch, count - start)
        if world is not None:
            py, px = starts[0][start:start + n].astype(np.float64), starts[1][start:start + n].astype(np.float64)
        else:
            k = rng.integers(0, len(ys), n)
            py = ys[k] + rng.random(n); px = xs[k] + rng.random(n)
        dy = np.zeros(n); dx = np.zeros(n); speed = np.ones(n); water = np.ones(n); sed = np.zeros(n)
        alive = np.ones(n, bool)
        for _ in range(steps):
            iy = np.clip(py.astype(int), 0, H - 2); ix = np.clip(px.astype(int), 0, Wd - 2)
            fy, fx = py - iy, px - ix
            a, b, c, d = h[iy, ix], h[iy, ix + 1], h[iy + 1, ix], h[iy + 1, ix + 1]
            gx = (b - a) * (1 - fy) + (d - c) * fy
            gy = (c - a) * (1 - fx) + (d - b) * fx
            here = a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy
            dx = dx * inertia - gx * (1 - inertia); dy = dy * inertia - gy * (1 - inertia)
            ln = np.hypot(dx, dy) + 1e-9
            dx /= ln; dy /= ln
            ny, nx = py + dy, px + dx
            bad = ~(np.isfinite(ny) & np.isfinite(nx))                # (a droplet on dead flat ground stops)
            ny = np.where(bad, py, ny); nx = np.where(bad, px, nx)
            out = (ny < 0) | (ny >= H - 1) | (nx < 0) | (nx >= Wd - 1)
            alive &= ~out & ~bad
            ny = np.clip(ny, 0, H - 1.001); nx = np.clip(nx, 0, Wd - 1.001)
            jy, jx = ny.astype(int), nx.astype(int); gy2, gx2 = ny - jy, nx - jx
            there = (h[jy, jx] * (1 - gx2) * (1 - gy2) + h[jy, np.minimum(jx + 1, Wd - 1)] * gx2 * (1 - gy2)
                     + h[np.minimum(jy + 1, H - 1), jx] * (1 - gx2) * gy2 + h[np.minimum(jy + 1, H - 1), np.minimum(jx + 1, Wd - 1)] * gx2 * gy2)
            drop = there - here                                  # negative going downhill
            cap = np.maximum(-drop, 0.01) * speed * water * capacity
            give = np.where((sed > cap) | (drop > 0), np.where(drop > 0, np.minimum(drop, sed), (sed - cap) * deposit), 0)
            take = np.where((sed <= cap) & (drop <= 0), np.minimum((cap - sed) * erode, -drop), 0)
            change = np.clip(np.nan_to_num(give - take), -2.0, 2.0) * alive
            # spread the change over the four corners of the cell the droplet is in
            for oy, ox, wgt in ((0, 0, (1 - fx) * (1 - fy)), (0, 1, fx * (1 - fy)), (1, 0, (1 - fx) * fy), (1, 1, fx * fy)):
                np.add.at(h, (iy + oy, ix + ox), change * wgt)
            sed = sed - change
            speed = np.sqrt(np.maximum(speed * speed + np.maximum(-drop, 0) * gravity, 0)) * alive + 1e-6
            water *= (1 - evap)
            py, px = ny, nx
            if not alive.any(): break
    return h

def ridge_field(H, real, blur=40):
    """The way the real land's ridges run, everywhere: the structure tensor of its slopes, gathered from the real
    ground around each place (blur cells) and carried smoothly into holes, so neighbouring tiles agree."""
    gy, gx = np.gradient(look.blur(H, 2))
    w = real.astype(np.float64)
    jxx, jyy, jxy, n = (look.blur(a, blur) for a in (gx * gx * w, gy * gy * w, gx * gy * w, w))
    jxx, jyy, jxy = jxx / np.maximum(n, 1e-6), jyy / np.maximum(n, 1e-6), jxy / np.maximum(n, 1e-6)
    angle = 0.5 * np.arctan2(2 * jxy, jxx - jyy) + np.pi / 2
    strength = np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-9)
    return angle, strength

def ridge_direction(H, real):
    """The way the real land's ridges run near a hole, as an angle: from its slopes (the structure tensor), so new
    ridges can carry on the same way."""
    gy, gx = np.gradient(look.blur(H, 2))
    w = real.astype(np.float64)
    jxx, jyy, jxy = (gx * gx * w).sum(), (gy * gy * w).sum(), (gx * gy * w).sum()
    slope_dir = 0.5 * np.arctan2(2 * jxy, jxx - jyy)       # the way the ground most often slopes
    strength = np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-9)
    return slope_dir + np.pi / 2, strength                 # ridges run across their slopes

def terrace(h, step, sharp):
    """Soft steps: each band of step yards flattens toward its floor, rising quickly at its edge."""
    t = h / step
    f = t - np.floor(t)
    return (np.floor(t) + f ** sharp) * step

def grow(H, mask_cells, at, P):
    """Heights for the masked cells of a block of height cells (H, (n+1) square, its top left tile at): engine-made
    land blended into the real heights at the mask's edge."""
    n = H.shape[0]
    gy, gx = np.mgrid[0:n, 0:n]
    wx, wy = at[0] + gx / 128, at[1] + gy / 128
    if P.get("keep_shape"):
        base = look.blur(H.astype(np.float64), P["keep_shape"])              # the game's own landforms, smoothed
    else:
        base = bounds.smooth_over(H.astype(np.float64), mask_cells, 64)      # the level the land around sets
    real = ~mask_cells & (look.blur(mask_cells.astype(np.float64), 40) > 0.01)
    around = look.blur(np.where(~mask_cells, np.abs(H - look.blur(H, 12)), 0), 24) / np.maximum(look.blur((~mask_cells).astype(np.float64), 24), 1e-3)
    rough = np.clip(around * P["rough_gain"], P["rough_min"], P["rough_max"])
    # ridges that run the way the real ones beside the hole do: the noise stretched along that way
    # Ridges that run the way the real ones beside the hole do: the same noise made at four fixed angles, stretched
    # along each, and mixed by how well each angle matches the local way of the ridges. (Turning the world's own
    # coordinates by an angle that varies from place to place twists them into whorls, far from the origin.)
    if P["stretch"] > 1:
        angle, strength = ridge_field(H, ~mask_cells, P["field_blur"])
        land = np.zeros_like(wx); total = np.zeros_like(wx)
        for k in range(4):
            th = k * np.pi / 4
            u = (wx * np.cos(th) + wy * np.sin(th)) / P["stretch"]; v = -wx * np.sin(th) + wy * np.cos(th)
            w = np.cos(angle - th) ** 8 * np.minimum(1, strength * 2) + 0.05
            land += (ridged(u * P["scale"], v * P["scale"], P["octaves"], 41 + k) - 0.45) * w; total += w
        land /= total
    else:
        land = ridged(wx * P["scale"], wy * P["scale"], P["octaves"], 41) - 0.45
    round_ = P.get("round", 0)
    if P.get("billow"):                          # rounded mounds: the folded noise, round on top, creased between
        b = np.abs(rolling(wx * P["scale"], wy * P["scale"], P["octaves"], 49))
        land = (b - np.mean(b)) * P["billow"] + land * (1 - P["billow"])
        round_ = 0
    if round_:                                   # rounder hills: the ridges mixed with smooth rolling ground
        land = land * (1 - round_) + rolling(wx * P["scale"] * 1.3, wy * P["scale"] * 1.3, P["octaves"], 47) * 0.5 * round_
    land = land * rough * 2.2 + bounds.fbm(wx * P["scale"] * 0.5, wy * P["scale"] * 0.5, 3, 43) * rough
    h = base + land
    # steep ground steps softly, as the real cliffs here do
    steep = look.smooth(np.hypot(*np.gradient(h)) / 4.17, 0.3, 0.9)
    h = h * (1 - steep * P["terraces"]) + terrace(h, P["step"], 3.0) * steep * P["terraces"]
    h = thermal(h, P["talus"], P["thermal"])
    grow_where = look.blur(mask_cells.astype(np.float64), 2) > 0.5
    if P["drops"]:
        h = droplets(h, grow_where, P["drops"], 40, 7, P, world=(at, P["drop_cell"]))
    rocks = (ridged(wx * P["scale"] * 6, wy * P["scale"] * 6, 3, 61) - 0.4) * rough * P["rocks"]
    h = look.blur(h, P["soften"]) + rocks
    soft = look.smooth(look.blur(mask_cells.astype(np.float64), 6), 0.1, 0.9)        # a wide, gentle join with the real land
    return (H * (1 - soft) + h * soft).astype(np.float32)

def paint(M, Hc, mask_px, P):
    """Colours for the masked pixels: the land around spread in smoothly, steep slopes tinted toward the rock nearby,
    with a little variation."""
    S = M.shape[0]
    Hp = look.up(Hc[:-1, :-1], S / (Hc.shape[0] - 1))[:S, :S]
    gy, gx = np.gradient(look.blur(Hp, 2), 533.333 / 512 * (512 * (Hc.shape[0] - 1) / 128 / S))
    slope = np.hypot(gx, gy)
    m = M.astype(np.float32)
    small = np.asarray(Image.fromarray(M).resize((S // 8, S // 8), Image.BOX)).astype(np.float64)
    # Colour only from real ground: textured, not the game's plain placeholder paint, which lies round the patches too.
    lum0 = m.mean(2)
    textured = look.blur(np.abs(lum0 - look.blur(lum0, 2)), 16) > 1.6
    source = ~mask_px & textured
    smask = np.asarray(Image.fromarray(source.astype(np.uint8) * 255).resize((S // 8, S // 8), Image.BOX)) < 200
    filled, _ = bounds._fill(small, ~smask, S)
    base = np.asarray(Image.fromarray(np.clip(filled, 0, 255).astype(np.uint8)).resize((S, S), Image.BICUBIC)).astype(np.float32)
    base = np.stack([look.blur(base[..., i], 8) for i in range(3)], 2)
    real = ~mask_px & (look.blur(mask_px.astype(np.float32), 30) > 0.01)
    if real.sum() < 500: real = ~mask_px
    steep = real & (slope > 0.6)
    rock = np.median(m[steep], axis=0) if steep.sum() > 200 else base.reshape(-1, 3).mean(0)
    grey = base.mean(2, keepdims=True)
    t = look.smooth(slope, 0.4, 1.2)[..., None] * P["tint"]
    colour = base * (1 - t) + (rock * 0.6 + grey * 0.4) * t
    gyy, gxx = np.mgrid[0:S, 0:S]
    ox, oy = P.get("origin", (0, 0))
    vary = bounds.fbm(ox * 3.5 + gxx / 512 * 3.5, oy * 3.5 + gyy / 512 * 3.5, 4, 51)[..., None]
    colour = colour * (1 + vary * 0.08)
    # The new land's small shapes in light and dark too, as real ground's minimap has them: the crisp bumps come from here.
    detail = Hp - look.blur(Hp, 6)
    colour = colour * (1 + np.clip(detail / (np.std(detail[mask_px]) + 1e-3), -2.5, 2.5)[..., None] * P["grain_light"])
    # The real art's own surface: the fine light and dark of the minimap nearby, quilted over the new ground.
    if P["grain_art"]:
        lum = m.mean(2)
        fine = lum - look.blur(lum, 3)
        near = ~mask_px & (look.blur(mask_px.astype(np.float32), 30) > 0.01)
        amount = np.std(fine[near]) if near.sum() > 500 else 6.0
        gyy, gxx = np.mgrid[0:S, 0:S]
        ox, oy = P.get("origin", (0, 0))
        g = bounds.fbm(ox * 512 / 2.2 + gxx / 2.2, oy * 512 / 2.2 + gyy / 2.2, 3, 81)     # (fixed to the world, as the rest)
        colour = colour * (1 + np.clip(g * amount * 2.2 / 60, -0.5, 0.5)[..., None] * P["grain_art"])
    soft = look.smooth(look.blur(mask_px.astype(np.float32), 24), 0.1, 0.9)[..., None]
    return np.clip(m * (1 - soft) + colour * soft, 0, 255).astype(np.uint8)

def quilt_field(field, mask, only=None, patch=48, overlap=14, tries=60, seed=3):
    """field with mask covered by overlapping squares of the rest of it (away from the mask), each chosen so its edges
    agree with what is laid already: image quilting of one channel."""
    rng = np.random.default_rng(seed)
    S = field.shape[0]
    source = ~mask & (look.blur(mask.astype(np.float32), 12) < 0.02)
    ok = look.blur(source.astype(np.float32), patch / 3) > 0.995
    ys, xs = np.nonzero(ok[patch:S - patch, patch:S - patch]); ys += patch; xs += patch
    out = np.where(mask, 0.0, field).astype(np.float64)
    if len(ys) == 0: return out
    laid = ~mask.copy()
    step = patch - overlap
    ramp = np.minimum(1, np.minimum(np.arange(patch), np.arange(patch)[::-1]) / overlap + 0.001)
    weight = np.minimum.outer(ramp, ramp)
    y_lo, y_hi, x_lo, x_hi = only or (0, S, 0, S)
    for y0 in range(max(0, y_lo - patch), min(S - patch, y_hi) + 1, step):
        for x0 in range(max(0, x_lo - patch), min(S - patch, x_hi) + 1, step):
            want = mask[y0:y0 + patch, x0:x0 + patch]
            if not want.any(): continue
            have = laid[y0:y0 + patch, x0:x0 + patch]; target = out[y0:y0 + patch, x0:x0 + patch]
            best, err_best = None, np.inf
            for k in rng.integers(0, len(ys), tries):
                cy, cx = ys[k] - patch // 2, xs[k] - patch // 2
                cand = field[cy:cy + patch, cx:cx + patch]
                err = ((cand - target) ** 2)[have].mean() if have.any() else rng.random()
                if err < err_best: best, err_best = cand, err
            w = np.where(have, weight, 1.0) * want
            out[y0:y0 + patch, x0:x0 + patch] = target * (1 - w) + best * w
            laid[y0:y0 + patch, x0:x0 + patch] |= want
    return out




P = dict(scale=1.8, rough_gain=3.0, rough_min=40, rough_max=120, talus=4.0, thermal=10, octaves=4, soften=1.6, tint=0.3,
         rocks=0.08, grain_light=0.05, stretch=2.2, terraces=0.35, step=16, drops=22000, inertia=0.45, capacity=4, deposit=0.3, erode=0.25,
         grain_art=1.0, field_blur=40, drop_cell=2)


def paint_unified(M, Hc, mask_px, P):
    """Our own colour for unplayable land: one khaki palette for all of it, darker brown on steep slopes and light on
    crests, snow where the playable land round it is snowy. The game's placeholder paint there is not used at all."""
    S = M.shape[0]
    Hp = look.up(Hc[:-1, :-1], S / (Hc.shape[0] - 1))[:S, :S]
    gy, gx = np.gradient(look.blur(Hp, 2), 533.333 / 512 * (512 * (Hc.shape[0] - 1) / 128 / S))
    slope = np.hypot(gx, gy)
    m = M.astype(np.float32)
    # the playable land round about, spread in, only to know where it is snowy
    small = np.asarray(Image.fromarray(M).resize((S // 8, S // 8), Image.BOX)).astype(np.float64)
    smask = np.asarray(Image.fromarray(mask_px.astype(np.uint8) * 255).resize((S // 8, S // 8), Image.BOX)) > 20
    # (only from real, textured ground: the game's even placeholder paint round about is no guide to the land's colour)
    lum0 = m.mean(2)
    real_px = ~mask_px & (look.blur(np.abs(lum0 - look.blur(lum0, 2)), 16) > 4.0)
    smask = np.asarray(Image.fromarray(real_px.astype(np.uint8) * 255).resize((S // 8, S // 8), Image.BOX)) < 128
    near, _ = bounds._fill(small, ~smask, S)
    near = np.asarray(Image.fromarray(np.clip(near, 0, 255).astype(np.uint8)).resize((S, S), Image.BICUBIC)).astype(np.float32)
    near = np.stack([look.blur(near[..., i], 24) for i in range(3)], 2)
    # snow: where the playable land round about is snowy, or where the game's own art here is snow (real snow beyond
    # the walls is still snow; it is the placeholder paint that goes)
    # (the art's snow only where it is textured: a flat white sheet is placeholder too)
    textured = look.smooth(look.blur(np.abs(lum0 - look.blur(lum0, 2)), 16), 3.2, 4.2)
    own = np.stack([look.blur(m[..., i], 6) for i in range(3)], 2).min(2) * textured
    if P.get("snow_by_height"):
        # Snow from the land itself: on the peaks (high above the ground round them) of country where the playable
        # land about is snowy, never a sheet laid by the game's paint.
        # (snow is bluish white: pale sand is as bright but warmer)
        white = look.smooth(near.min(2), P["snow_from"], P["snow_full"]) * look.smooth(near[..., 2] - near[..., 0], -10, 0)
        region = look.blur(white, 120)
        peak = look.smooth(Hp - look.blur(Hp, 96), P["snow_rise"][0], P["snow_rise"][1])
        snowy = np.clip(region * P.get("snow_region", 1.6), 0, 1) * np.maximum(peak, look.smooth(Hp, *P.get("snow_high", (1e9, 2e9))))
        snowy = snowy[..., None]
    else:
        snowy = np.maximum(look.smooth(near.min(2), P["snow_from"], P["snow_full"]), look.smooth(own, P["snow_from"], P["snow_full"]))[..., None]
    khaki, brown, crest = (np.array(P[k], np.float32) for k in ("khaki", "brown", "crest"))
    t = look.smooth(slope, 0.35, 1.1)[..., None]
    colour = khaki * (1 - t) + brown * t
    ridge = look.smooth(Hp - look.blur(Hp, 12), 1.5, 8)[..., None]           # crests a shade lighter
    colour = colour * (1 - ridge * 0.25) + crest * ridge * 0.25
    snow = np.array(P["snow"], np.float32)
    flatness = 1 - look.smooth(slope, 0.6, 1.4)[..., None]                     # snow lies on the gentler ground
    colour = colour * (1 - snowy * (0.35 + 0.6 * flatness)) + snow * snowy * (0.35 + 0.6 * flatness)
    ox, oy = P.get("origin", (0, 0))
    gyy, gxx = np.mgrid[0:S, 0:S]
    vary = bounds.fbm(ox * 3.5 + gxx / 512 * 3.5, oy * 3.5 + gyy / 512 * 3.5, 4, 51)[..., None]
    grain = bounds.fbm(ox * 512 / 2.2 + gxx / 2.2, oy * 512 / 2.2 + gyy / 2.2, 3, 81)[..., None]
    detail = Hp - look.blur(Hp, 6)
    colour = colour * (1 + vary * 0.07 + grain * 0.05)
    colour = colour * (1 + np.clip(detail / (np.std(detail[mask_px]) + 1e-3), -2.5, 2.5)[..., None] * P["grain_light"])
    # The edge band: near playable land the colour drifts toward that land's own, and its surface grain carries in,
    # both fading with the distance in (P["inside"], 0 at the edge, 1 deep in), so the palette grades into the
    # neighbouring zone instead of meeting it in a halo.
    inside = P.get("inside")
    if inside is not None:
        drift = (1 - look.smooth(inside, 0.0, 0.8))[..., None] * P["edge_drift"]
        colour = colour * (1 - drift) + near * drift
        art = (m.mean(2) - look.blur(m.mean(2), 3))[..., None]
        reach = look.blur(np.where(mask_px, 0, np.abs(art[..., 0])), 1)          # real grain, only from outside the mask
        grain_in = look.blur(np.where(mask_px, 0, art[..., 0]), 40) * 0          # (placeholder for a spread of the grain)
        colour = colour * (1 + drift * np.clip(art / 60, -0.4, 0.4) * P["edge_grain"])
    soft = look.smooth(look.blur(mask_px.astype(np.float32), P.get("join", 48)), 0.1, 0.9)[..., None]      # a wide, gentle join
    return np.clip(m * (1 - soft) + colour * soft, 0, 255).astype(np.uint8)

# The mountains of unplayable land: taller and denser than a patch's.
WILD = dict(P, scale=3.0, rough_min=55, rough_max=110, octaves=6, drops=40000, erode=0.3, soften=1.0, rocks=0.15,
            keep_shape=6, terraces=0, stretch=1.0,
            khaki=(150, 130, 84), brown=(112, 94, 62), crest=(196, 176, 122), round=0.5, snow=(222, 226, 230), snow_from=130, snow_full=190, edge_drift=0.85, edge_grain=1.0)
