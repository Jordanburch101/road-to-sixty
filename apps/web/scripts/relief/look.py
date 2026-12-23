"""Our own painted relief: the game's heights lit from the north-west, the minimap's colours smoothed under it, its
roads and buildings laid back on top, and water coloured by its depth."""
import numpy as np
from PIL import Image

def blur(a, s):
    """Gaussian blur of a 2D float array, sigma s pixels, by FFT; edges reflect."""
    if s <= 0: return a
    p = int(3 * s) + 1
    b = np.pad(a, p, mode="reflect")
    fy, fx = np.fft.fftfreq(b.shape[0])[:, None], np.fft.rfftfreq(b.shape[1])[None, :]
    k = np.exp(-2 * (np.pi * s) ** 2 * (fx ** 2 + fy ** 2))
    return np.fft.irfft2(np.fft.rfft2(b) * k, s=b.shape)[p:-p, p:-p]

def up(a, n):
    """A float array n times bigger, smoothly."""
    im = Image.fromarray(a.astype(np.float32), "F")
    return np.asarray(im.resize((round(im.width * n), round(im.height * n)), Image.BICUBIC))

smooth = lambda v, a, b: np.clip((v - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((v - a) / (b - a), 0, 1))

def paint(height, water, kinds, mini, P):
    S = mini.shape[0] // water.shape[0]                 # minimap pixels per height cell
    H = np.nan_to_num(height, nan=np.nanmin(height))
    H = up(H[:-1, :-1], S)[: mini.shape[0], : mini.shape[1]]
    H = blur(H, P["soften"])
    yd = 533.333 / 512 * (512 / (S * 128))              # yards per pixel
    gy, gx = np.gradient(H * P["exaggerate"], yd)
    az, alt = np.radians(P["azimuth"]), np.radians(P["altitude"])
    lx, ly, lz = np.sin(az) * np.cos(alt), -np.cos(az) * np.cos(alt), np.sin(alt)
    n = np.sqrt(gx * gx + gy * gy + 1)
    shade = (-gx * lx - gy * ly + lz) / n                # 0..1, flat ground = sin(alt)
    shade = shade / np.sin(alt)                          # flat ground = 1
    soft = blur(shade, P["shade_blur"])
    relief = H - blur(H, P["hollow"])                    # above or below the land around: ridges and hollows
    hollow = np.clip(1 + relief * P["hollow_strength"], 0.75, 1.12)
    m = mini.astype(np.float32)
    base = np.stack([blur(m[..., i], P["colour_blur"]) for i in range(3)], 2)
    grey = base.mean(2, keepdims=True)
    chroma = base - grey
    size = np.linalg.norm(chroma, axis=2, keepdims=True)
    base = grey + chroma * P["saturate"] / (1 + size / P["chroma_cap"])
    base = base * np.array(P["warm"])
    lum = m.mean(2)
    detail = lum - blur(lum, P["detail_blur"])
    light = P["ambient"] + (1 - P["ambient"]) * soft
    light = np.where(light > 1, 1 + np.tanh((light - 1) * 1.6) * 0.32, light) * hollow   # bright slopes roll off, never white
    dark = np.clip(1 - light, 0, 1)[..., None]
    lit = base * light[..., None] + dark * np.array(P["shadowc"]) * 0.35                 # shadows lean blue, not black
    objects = smooth(np.abs(detail), 6, 22)[..., None]                                 # buildings, roads, trees: the game's own
    land = (lit * (1 - objects * P["keep"]) + (m * light[..., None]) * objects * P["keep"]) * P["exposure"] + detail[..., None] * P["detail"]
    # water: where the game has liquid, cut where the ground rises above its surface, for a smooth shore
    # The game leaves out liquid where the shore meets it: its level is carried out a few cells (each from its
    # highest neighbour), and the ground's height decides where the water really ends.
    level = water.copy()
    for _ in range(P["reach"]):
        grown = np.full_like(level, np.nan)
        stack = np.stack([np.roll(np.roll(level, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1)])
        grown = np.where(np.isnan(level), np.nanmax(np.where(np.isnan(stack), -1e9, stack), 0), level)
        level = np.where(grown < -1e8, np.nan, grown)
    has = ~np.isnan(level)
    lv = up(np.where(has, level, 0), S)[: mini.shape[0], : mini.shape[1]]
    near = up(has.astype(np.float32), S)[: mini.shape[0], : mini.shape[1]]
    depth = np.where(near > 0.5, lv / np.maximum(near, 1e-3) - H, -99)
    kind = np.repeat(np.repeat(kinds, S, 0), S, 1)
    lava = (kind == 3) | (kind == 7) | (kind == 4)
    # Lakes and rivers only where the game's own picture is dark enough to be water too: the files hold a few specks
    # of liquid it never draws. The sea is always water.
    sea_kind = blur((kind == 2).astype(np.float32), 8) > 0.05
    dim = blur(m.max(2), 6) < P["lake_dark"]
    wet = smooth(depth, -0.3, 0.6) * ~lava * (sea_kind | dim)
    mask = blur(wet, P["shore_blur"])
    d = smooth(blur(np.clip(depth, 0, 60), 4), 0, P["deep"])
    shallow, deepc = np.array(P["shallow"]), np.array(P["deepc"])
    sea = shallow + (deepc - shallow) * d[..., None]
    rim = smooth(1 - d, 0.75, 1)[..., None] * mask[..., None] * P["rim"]
    sea = sea * (0.9 + 0.12 * soft[..., None]) + rim * (np.array(P["rimc"]) - sea)
    out = land * (1 - mask[..., None]) + sea * mask[..., None]
    alpha = 1 - mask * smooth(blur(np.clip(depth, 0, 99), 6), P["open"][0], P["open"][1])   # far out, the page's own sea shows
    return np.clip(out, 0, 255).astype(np.uint8), np.clip(alpha * 255, 0, 255).astype(np.uint8)

P = dict(lake_dark=120, reach=4, shadowc=(40, 60, 110), keep=0.55, chroma_cap=90, exaggerate=2.2, soften=1.2, azimuth=315, altitude=38, shade_blur=1.0, hollow=60, hollow_strength=0.004,
         colour_blur=5, saturate=1.25, warm=(1.06, 1.0, 0.9), detail_blur=2.5, detail=0.45, ambient=0.42, exposure=1.0,
         shore_blur=2.5, deep=18, shallow=(70, 160, 158), deepc=(14, 64, 82), rim=0.9, rimc=(120, 200, 190), open=(22, 60))
