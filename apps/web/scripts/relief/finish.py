"""The render's finish, after Blender: a light soft focus (shadowed ground a touch blurred, lit crests kept sharp),
scaled to the render's pixels a tile, and a warm grade. Usage: python finish.py in.png out.png [px a tile] [where.png [fantasy options json]]"""
import sys
import numpy as np
from PIL import Image, ImageFilter
Image.MAX_IMAGE_PIXELS = None


def finish(im, px=512, soft=0.35, warm=(1.05, 1.0, 0.9), rich=1.03):
    a = np.asarray(im.convert("RGB")).astype(np.float32)
    b = np.asarray(im.convert("RGB").filter(ImageFilter.GaussianBlur(1.2 * px / 512))).astype(np.float32)
    lum = a.mean(2, keepdims=True) / 255
    k = np.clip((0.6 - lum) / 0.45, 0, 1) * soft
    c = (a * (1 - k) + b * k) * np.array(warm)
    g = c.mean(2, keepdims=True)
    return Image.fromarray(np.clip(g + (c - g) * rich, 0, 255).astype(np.uint8))


def reflect(a, water, px=512, strength=0.45, fade=0.18, dark=0.6, ripple=1.5):
    """The shores mirrored in the water, as a painted map shows them: seen from nearly straight above, real water mirrors
    only the sky, so the reflections are laid on here. Each water pixel takes the land as far above the shore over it
    (its column's last land pixel) as it lies below it, softened, darkened and broken by a faint ripple, fading over
    fade tiles from the shore. a: the picture (float RGB); water: True where the water pass is white."""
    h, w = water.shape
    rows = np.arange(h)[:, None]
    last = np.maximum.accumulate(np.where(~water, rows, -1), axis=0)      # the shore above each pixel, per column
    d = rows - last
    rng = np.random.default_rng(7)
    wob = np.asarray(Image.fromarray((rng.random((max(2, h // 6), max(2, w // 40))) * 255).astype(np.uint8))
                     .resize((w, h), Image.BICUBIC)).astype(np.float32) / 255 - 0.5
    cols = np.clip(np.arange(w)[None, :] + np.round(wob * 2 * ripple * px / 512).astype(int), 0, w - 1)
    src = last - d
    ok = water & (last >= 0) & (src >= 0)
    src_c = np.clip(src, 0, h - 1)
    ok &= ~water[src_c, cols]                                              # only land is mirrored
    soft = np.asarray(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5 * px / 512))).astype(np.float32)
    mirror = soft[src_c, cols] * dark
    s = (strength * np.exp(-d / max(1.0, fade * px)) * ok).astype(np.float32)
    # each column finds its own shore, so the mirror came in hard vertical streaks: the layer and its weight are
    # softened together, kept to the water
    r_ = 2.0 * px / 512
    import look
    sm = lambda x: look.blur(x.astype(np.float64), r_)
    s_soft = sm(s) * water
    lay = np.dstack([sm(mirror[..., k] * s) for k in range(3)])
    return a * (1 - s_soft[..., None]) + lay * water[..., None]


def fantasy(im, where, px=512, mist=0.55, mist_colour=(196, 206, 214), mist_low=0.18, mist_high=0.42,
            clouds=0.22, split=0.08, glow=0.35, vignette=0.0, block=(0, 0), span=6.0, sea_cut=65 / 255, lava_glow=0.55,
            water_mask=None, reflections=0.45, reflect_fade=0.18):
    """The fantasy finish over finish(): mist that settles in low ground (by the where pass's height), soft shadows of
    clouds fixed to the world (by its east and north), warm highlights and cool shadows, a glow on the brightest
    spots, and a vignette for single views. where: the where pass (RGB: east, north, height across the block, read at
    8 bits, plenty for mist and clouds); block: the block's first tile, span: its size in tiles, so clouds are the world's."""
    import bounds
    a = np.asarray(im.convert("RGB")).astype(np.float32)
    w = np.asarray(where.convert("RGB")).astype(np.float32) / 255.0
    if w.shape[:2] != a.shape[:2]:
        w = np.stack([np.asarray(Image.fromarray(w[..., k]).resize(a.shape[1::-1], Image.BILINEAR)) for k in range(3)], 2)
    blank = w.sum(2) <= 0
    height = w[..., 2]
    # the shores mirrored in the water (blend_render.py's water pass), before the clouds and mist go over both
    import os
    if water_mask and reflections and os.path.exists(water_mask):
        wm_ = Image.open(water_mask).convert("L")
        if wm_.size != (a.shape[1], a.shape[0]):
            wm_ = wm_.resize((a.shape[1], a.shape[0]), Image.NEAREST)
        a = reflect(a, np.asarray(wm_) > 127, px, reflections, reflect_fade)
    # cloud shadows: world-fixed soft noise, a few tiles across each
    ex = w[..., 0]; ny = w[..., 1]
    small = (max(8, a.shape[1] // 16), max(8, a.shape[0] // 16))
    exs = np.asarray(Image.fromarray(ex).resize(small, Image.BILINEAR)); nys = np.asarray(Image.fromarray(ny).resize(small, Image.BILINEAR))
    cl = bounds.fbm(block[0] + exs * span * 0.8, block[1] + (1 - nys) * span * 0.8, 4, 913)
    cl = np.asarray(Image.fromarray(np.clip(cl * 0.5 + 0.5, 0, 1).astype(np.float32)).resize(a.shape[1::-1], Image.BICUBIC))
    shade = 1 - clouds * np.clip((cl - 0.48) / 0.18, 0, 1) * (height >= sea_cut)   # none over the sea
    a = a * shade[..., None]
    # mist in the low ground
    wisp = bounds.fbm(block[0] + exs * span * 2.2 + 17.3, block[1] + (1 - nys) * span * 2.2, 4, 431)
    wisp = np.asarray(Image.fromarray(np.clip(wisp * 0.5 + 0.5, 0, 1).astype(np.float32)).resize(a.shape[1::-1], Image.BICUBIC))
    m = np.clip((mist_high - height) / (mist_high - mist_low), 0, 1) ** 1.5 * mist * np.clip((wisp - 0.35) / 0.3, 0, 1)
    # none over the sea: it lies at sea level, the lowest of all, and would be one grey sheet (sea_cut: the where pass's
    # height just above sea level)
    m = np.where(blank | (height < sea_cut), 0, m)
    a = a * (1 - m[..., None]) + np.array(mist_colour, np.float32) * m[..., None]
    # warm highlights, cool shadows
    lum = a.mean(2, keepdims=True) / 255
    a = a * (1 + split * (lum - 0.5) * np.array([1.0, 0.1, -1.0]))
    # lava's glow: a warm halo over the rock round anything lava red (deep red-orange, little blue), as its light
    # would throw. Lava renders a deep red, its green under a quarter of its red; red earth (Durotar, the Blasted
    # Lands) has a third or more, and was taken for lava, the whole zone haloed orange
    if lava_glow:
        lv = np.clip((a[..., 0] - 120) / 80, 0, 1) * np.clip((140 - a[..., 1]) / 60, 0, 1) * np.clip((90 - a[..., 2]) / 50, 0, 1)
        lv = lv * np.clip((0.28 - a[..., 1] / np.maximum(a[..., 0], 1)) / 0.08, 0, 1)
        halo = np.asarray(Image.fromarray((lv * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(px / 24))).astype(np.float32) / 255
        a = a + halo[..., None] * np.array([255.0, 95.0, 25.0]) * lava_glow
    # glow on the brightest spots
    if glow:
        bright = np.clip(a - 200, 0, None)
        g = np.asarray(Image.fromarray(np.clip(bright, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(px / 64))).astype(np.float32)
        a = a + g * glow
    if vignette:
        yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
        r = np.hypot((xx / a.shape[1] - 0.5) * 2, (yy / a.shape[0] - 0.5) * 2)
        a = a * (1 - vignette * np.clip(r - 0.6, 0, 1)[..., None])
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


if __name__ == "__main__":
    out = finish(Image.open(sys.argv[1]), int(sys.argv[3]) if len(sys.argv) > 3 else 512)
    if len(sys.argv) > 4:
        import json
        opts = json.loads(sys.argv[5]) if len(sys.argv) > 5 else {}
        out = fantasy(out, Image.open(sys.argv[4]), int(sys.argv[3]), **opts)
    out.save(sys.argv[2])
