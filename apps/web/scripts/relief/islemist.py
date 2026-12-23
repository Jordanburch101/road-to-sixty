"""Mist on the sea all round Zephras Isle: thickest at the foot of its cliffs, thinning out to sea in wisps, with the
lowest part of the cliffs fading into it. Laid over the finished blocks as they go into the picture (continent.py's
lay), from their where passes, so nothing is rendered again: the isle's outline is put together from all its blocks, and
the wisps are fixed to the picture, so the mist runs on across the blocks' edges.
Usage, to look at it: python islemist.py work_folder out.png [px of a tile, default 128]"""
import math, sys
from pathlib import Path
import numpy as np
from PIL import Image
import bounds, look

COLOUR = np.array([206, 217, 224], np.float32)
THICK = 0.95              # how much of what lies under it the mist hides at its thickest
NEAR, FAR = 0.42, 1.35    # tiles: the bank at the cliffs' foot, and the thin mist out to sea
UP = 230.0                # yards: how far up the cliffs it reaches
STEP = 16                 # pixels of a tile the isle's outline is worked out at
WHERE = (-200.0, 600.0)   # the where pass's heights (blend_render.py's where_z)
OVER, BLOCK = 0.125, 4    # as continent.py renders a block


def outline(work, blocks, level, cos_t):
    """The isle standing out of the sea, on the whole picture at STEP a tile: its corner (grid tiles), and the mask."""
    m = 5
    x0, y0 = min(x for x, _ in blocks) - m, min(y for _, y in blocks) - m
    w, h = max(x for x, _ in blocks) + BLOCK + m - x0, max(y for _, y in blocks) + BLOCK + m - y0
    land = np.zeros((int(round(h * STEP * cos_t)), w * STEP), np.float32)
    for gx, gy in blocks:
        p = Path(work) / f"{gx}_{gy}" / "zone_where.png"
        if not p.exists():
            continue
        im = np.asarray(Image.open(p).convert("RGB")).astype(np.float32)
        up = im[..., 2] / 255 * (WHERE[1] - WHERE[0]) + WHERE[0] > level + 6
        size = (int(round((BLOCK + 2 * OVER) * STEP)), int(round((BLOCK + 2 * OVER) * STEP * cos_t)))
        s = np.asarray(Image.fromarray((up * 255).astype(np.uint8)).resize(size, Image.BOX)).astype(np.float32) / 255
        i, j = int(round((gx - OVER - x0) * STEP)), int(round((gy - OVER - y0) * STEP * cos_t))
        land[j:j + s.shape[0], i:i + s.shape[1]] = np.maximum(land[j:j + s.shape[0], i:i + s.shape[1]], s)
    # a chain or a floating stone is no shore: only what is wide counts
    b = look.blur(land.astype(np.float64), STEP * 0.12)
    return x0, y0, np.clip((b - 0.45) / 0.2, 0, 1)


def veil(im, where, gx, gy, px, cos_t, level, land):
    """A block's picture with the mist over it. land: outline()'s."""
    x0, y0, mask = land
    a = np.asarray(im.convert("RGB")).astype(np.float32)
    H, W = a.shape[:2]
    near, far = look.blur(mask.astype(np.float64), NEAR * STEP), look.blur(mask.astype(np.float64), FAR * STEP)
    # half the blur's height at the shore itself, falling away outwards: made to start full there
    d = 1.0 * np.clip(near * 2.2, 0, 1) + 0.75 * np.clip(far * 2.4, 0, 1)
    # this block's part of it, at the picture's size
    k = 4
    u = gx - OVER + (np.arange(W // k) + 0.5) * k / px; v = gy - OVER + (np.arange(H // k) + 0.5) * k / (px * cos_t)
    fx, fy = (u - x0) * STEP - 0.5, (v - y0) * STEP * cos_t - 0.5
    i, j = np.clip(fx.astype(int), 0, d.shape[1] - 2), np.clip(fy.astype(int), 0, d.shape[0] - 2)
    tx, ty = (fx - i)[None], (fy - j)[:, None]
    D = d[j][:, i] * (1 - tx) * (1 - ty) + d[j][:, i + 1] * tx * (1 - ty) + d[j + 1][:, i] * (1 - tx) * ty + d[j + 1][:, i + 1] * tx * ty
    U, V = np.meshgrid(u, v)
    # the banks' shapes bent by another noise, so they billow and curl rather than lie in streaks
    bx, by = bounds.fbm(U * 0.8 + 40, V * 0.9 + 7, 3, 311), bounds.fbm(U * 0.8 + 9, V * 0.9 + 60, 3, 733)
    n1 = bounds.fbm(U * 1.1 + 0.55 * bx + 3.1, V * 1.6 + 0.55 * by + 8.7, 5, 611) * 0.5 + 0.5
    n2 = bounds.fbm(U * 3.6 + 1.2 * bx + 11.0, V * 5.0 + 1.2 * by + 2.0, 4, 977) * 0.5 + 0.5
    wisp = np.clip((0.62 * n1 + 0.38 * n2 - 0.30) / 0.30, 0, 1)
    full = np.clip((D - 0.35) / 1.0, 0, 1)                                           # by the shore the banks close up
    m = np.clip(D / 1.15, 0, 1) ** 0.8 * (wisp * (1 - full) + (0.62 + 0.38 * wisp) * full) * THICK
    m = np.asarray(Image.fromarray(m.astype(np.float32)).resize((W, H), Image.BICUBIC))
    w = np.asarray(where.convert("RGB").resize((W, H), Image.BILINEAR)).astype(np.float32)[..., 2] / 255 * (WHERE[1] - WHERE[0]) + WHERE[0]
    m = np.clip(m, 0, 1) * np.exp(-np.clip(w - level, 0, None) / UP * 1.6) * (w - level < UP * 3)
    # light on it from the north-west: the billows' near sides pale, their far sides a cooler grey
    g = np.asarray(Image.fromarray((0.6 * n1 + 0.4 * n2).astype(np.float32)).resize((W, H), Image.BICUBIC))
    s = max(2, px // 20); side = np.clip((g - np.pad(g, ((s, 0), (s, 0)), mode="edge")[:H, :W]) * 2.2, -1, 1)[..., None]
    lit = COLOUR * (0.88 + 0.10 * np.clip(m, 0, 1)[..., None]) + side * np.array([22, 18, 13], np.float32)
    return Image.fromarray(np.clip(a * (1 - m[..., None]) + lit * m[..., None] + 0.5, 0, 255).astype(np.uint8))


if __name__ == "__main__":
    import islesea
    work, px = Path(sys.argv[1]), int(sys.argv[3]) if len(sys.argv) > 3 else 128
    cos_t = math.cos(math.radians(35))
    blocks = [(x, y) for x in (35, 39, 43) for y in (10, 14, 18) if (work / f"{x}_{y}" / "zone_f.png").exists()]
    land = outline(work, blocks, islesea.LEVEL, cos_t)
    only = [tuple(int(v) for v in a.split(",")) for a in sys.argv[4:]] or blocks
    for gx, gy in only:
        d = work / f"{gx}_{gy}"
        im = Image.open(d / "zone_f.png").convert("RGB")
        k = px / 512
        im = im.resize((int(im.width * k), int(im.height * k)), Image.LANCZOS)
        veil(im, Image.open(d / "zone_where.png"), gx, gy, px, cos_t, islesea.LEVEL, land).save(sys.argv[2].replace(".png", f"_{gx}_{gy}.png"))
