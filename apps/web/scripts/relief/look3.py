"""Our relief as a model under a lamp: the game's heights, with the minimap's small bright shapes raised as bumps, lit
from the north-west with cast shadows, soft hollows and a little gloss; colours smoothed and rich; water by depth."""
import numpy as np
from look import blur, up, smooth
import look

def cast(height, yd, az, alt, steps, reach):
    """1 where the lamp reaches, 0 in a hill's shadow: each pixel looks back towards the light for ground above the line
    to it. height in yards on a grid of yd yards a pixel."""
    dx, dy = np.sin(az), -np.cos(az)        # towards the light, in pixels (y down)
    lit = np.zeros_like(height)
    rise = np.tan(alt) * yd
    for k in range(1, steps + 1):
        d = k * reach / steps
        sx, sy = int(round(dx * d)), int(round(dy * d))
        shifted = np.roll(np.roll(height, -sy, 0), -sx, 1)
        lit = np.maximum(lit, (shifted - height - d * rise) / (d * yd) )
    return 1 - smooth(lit, 0, 0.08)

def oblique(image, lift):
    """Plan oblique relief: each pixel drawn lift pixels up the page (north), as if the land were seen from a little to
    the south. Rows are laid from the north down, so nearer (southern) ground covers what lies behind it, and each row
    fills down to where the row before it landed, so a steep slope leaves no gaps."""
    h, w = lift.shape
    out = np.zeros_like(image)
    top = np.full(w, h, np.float32)          # in each column, the highest point (smallest y) painted so far, from below
    cols = np.arange(w)
    for y in range(h - 1, -1, -1):           # from the south up: the first to land on a spot is the nearest
        to = y - lift[y]
        lo = np.clip(np.floor(to).astype(int), 0, h - 1)
        hi = np.clip(np.ceil(top).astype(int) - 1, 0, h - 1)
        ok = lo <= hi
        span = np.where(ok, hi - lo + 1, 0)
        if span.max() > 0:
            for k in range(int(span.max())):
                sel = ok & (k < span)
                out[lo[sel] + k, cols[sel]] = image[y, cols[sel]]
        top = np.minimum(top, np.where(ok, lo, top))
    return out

def paint(height, water, kinds, mini, P):
    S = mini.shape[0] // water.shape[0]
    yd = 533.333 / (S * 128)
    m = mini.astype(np.float32)
    lum = m.mean(2)
    H = up(height[:-1, :-1], S)[: mini.shape[0], : mini.shape[1]]
    H = blur(H, P["soften"])
    ripple = blur(lum, P["bump_fine"]) - blur(lum, P["bump_wide"])
    bumps = np.sign(ripple) * np.maximum(np.abs(ripple) - P["bump_floor"], 0) * P["bump"]   # bright shapes stand up; faint texture stays flat
    bumps = blur(bumps, 1.0)
    Hs = H * P["exaggerate"] + bumps
    gy, gx = np.gradient(Hs, yd)
    n = np.sqrt(gx * gx + gy * gy + 1)
    nx, ny, nz = -gx / n, -gy / n, 1 / n
    az, alt = np.radians(P["azimuth"]), np.radians(P["altitude"])
    L = np.array([np.sin(az) * np.cos(alt), -np.cos(az) * np.cos(alt), np.sin(alt)])
    ndl = nx * L[0] + ny * L[1] + nz * L[2]
    wrap = P["wrap"]
    diffuse = np.clip((ndl + wrap) / (1 + wrap), 0, None) / ((np.sin(alt) + wrap) / (1 + wrap))
    half = L + np.array([0, 0, 1.0]); half /= np.linalg.norm(half)
    spec = np.clip(nx * half[0] + ny * half[1] + nz * half[2], 0, 1) ** P["gloss"]
    shadow = cast(blur(H * P["exaggerate"], 2), yd, az, alt, P["shadow_steps"], P["shadow_reach"])
    shadow = blur(shadow, P["shadow_soft"])
    ao = 1 + sum(w * np.clip(Hs - blur(Hs, s), -40, 40) for s, w in P["hollows"])
    ao = np.clip(ao, 0.55, 1.15)
    def grade(c):
        grey = c.mean(2, keepdims=True); chroma = c - grey
        c = grey + chroma * P["saturate"] / (1 + np.linalg.norm(chroma, axis=2, keepdims=True) / P["chroma_cap"])
        return c * np.array(P["warm"])
    sharp = grade(np.stack([blur(m[..., i], P["sharp_blur"]) for i in range(3)], 2))     # the game's own texture
    soft = grade(np.stack([blur(m[..., i], P["colour_blur"]) for i in range(3)], 2))     # smoothed
    sun = diffuse * (P["shadow_floor"] + (1 - P["shadow_floor"]) * shadow)
    light = (P["ambient"] + (1 - P["ambient"]) * sun) * ao
    # Like a model under a lamp: where the light falls the ground keeps its fine texture; in shade it goes soft.
    focus = smooth(light, P["focus"][0], P["focus"][1])[..., None]
    base = soft * (1 - focus) + sharp * focus
    light = np.where(light > 1, 1 + np.tanh((light - 1) * 1.4) * 0.38, light)
    sky = np.array(P["shadowc"]) * (1 - np.clip(sun, 0, 1))[..., None] * P["sky"]
    land = base * light[..., None] + sky + spec[..., None] * shadow[..., None] * P["shine"] * np.array([255, 240, 215])
    # The game's own buildings, farms and roads, where the minimap differs sharply from what is around it: kept crisp, lit.
    edge = lum - blur(lum, 2.5)
    objects = smooth(np.abs(edge), P["object_low"], P["object_high"])[..., None] * P["keep"]
    land = land * (1 - objects) + m * (light[..., None] * 0.85 + 0.15) * objects
    land = land * P["exposure"]
    # water as before, from look.py, over the new land
    P2 = dict(look.P); P2.update(P)
    rgb0, a0 = look.paint(height, water, kinds, mini, P2)
    wet = blur(((a0 < 250) | (np.abs(rgb0.astype(np.float32) - 0).sum(2) < 0)).astype(np.float32), 0)
    sea_mask = _water_mask(height, water, kinds, mini, P2)
    out = land * (1 - sea_mask[..., None]) + rgb0.astype(np.float32) * sea_mask[..., None]
    out = np.stack([blur(out[..., i], P["finish_blur"]) for i in range(3)], 2)
    rgba = np.dstack([np.clip(out, 0, 255), a0.astype(np.float32)])
    if P["lean"]:
        Hl = blur(H, 2)
        # The land around each place, which a mountain is lifted above. Given from a wider block when there is one
        # (lean_around, in height cells), so tiles side by side lift a place alike and no line shows between them.
        around = P.get("lean_around")
        base = up(around, S)[: Hl.shape[0], : Hl.shape[1]] if around is not None else blur(Hl, P["lean_base"])
        lift = np.clip(Hl - base, 0, None) * P["lean"]
        rgba = oblique(rgba, lift)
    return rgba[..., :3].astype(np.uint8), rgba[..., 3].astype(np.uint8)

def _water_mask(height, water, kinds, mini, P):
    """The share of each pixel that is water, as look.paint works it out."""
    import look as L
    S = mini.shape[0] // water.shape[0]
    H = np.nan_to_num(height, nan=np.nanmin(height))
    H = L.up(H[:-1, :-1], S)[: mini.shape[0], : mini.shape[1]]
    H = L.blur(H, P["soften"] if P["soften"] < 2 else 1.2)
    level = water.copy()
    for _ in range(P["reach"]):
        stack = np.stack([np.roll(np.roll(level, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1)])
        grown = np.where(np.isnan(level), np.nanmax(np.where(np.isnan(stack), -1e9, stack), 0), level)
        level = np.where(grown < -1e8, np.nan, grown)
    has = ~np.isnan(level)
    lv = L.up(np.where(has, level, 0), S)[: mini.shape[0], : mini.shape[1]]
    near = L.up(has.astype(np.float32), S)[: mini.shape[0], : mini.shape[1]]
    depth = np.where(near > 0.5, lv / np.maximum(near, 1e-3) - H, -99)
    kind = np.repeat(np.repeat(kinds, S, 0), S, 1)
    lava = (kind == 3) | (kind == 7) | (kind == 4)
    sea_kind = L.blur((kind == 2).astype(np.float32), 8) > 0.05
    dim = L.blur(mini.astype(np.float32).max(2), 6) < P["lake_dark"]
    return L.blur(L.smooth(depth, -0.3, 0.6) * ~lava * (sea_kind | dim), P["shore_blur"])

P = dict(lean=0.4, lean_base=150, sharp_blur=0.6, focus=(0.55, 1.05), object_low=10, object_high=26, keep=0.7, bump_floor=6, soften=1.5, exaggerate=2.6, bump_fine=1.4, bump_wide=10, bump=0.22, azimuth=315, altitude=40, wrap=0.25,
         gloss=24, shine=0.16, shadow_steps=28, shadow_reach=90, shadow_soft=2.5, shadow_floor=0.45,
         hollows=[(10, 0.008), (40, 0.004)], colour_blur=7, saturate=1.5, chroma_cap=200, warm=(1.08, 1.0, 0.86),
         ambient=0.38, shadowc=(70, 80, 130), sky=0.22, exposure=1.08, finish_blur=0.7)
