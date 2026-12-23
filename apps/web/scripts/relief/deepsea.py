"""The open sea made deeper as finished blocks go into the picture (continent.py's lay, with RELIEF_SEA set to its
colour), so nothing is rendered again. Only the deep darkens: how deep the sea looks is read from its finished colour,
smoothed over the whole picture so the shallows slope away gently and two blocks agree where they meet, and land and
raised lakes are left out by the where pass's heights. Blocks rendered before the sea had its present water have a flat
grey one (GREYS): that is brought to the present sea's colour first."""
import io
import numpy as np
from PIL import Image
import look

SEA = np.array([30, 63, 82], np.float32)                  # the deep sea as rendered and finished
GREYS = np.array([[57.5, 73, 86], [52, 67, 79.5]], np.float32)     # and as it was in older blocks
STEP = 16                                                 # pixels of the picture a pixel of the depth map
# where the game's sea floor is a shelf that ends in a drop along a line, far from land, in tiles from the picture's corner (across,
# down): Azshara's. Elsewhere the wide shallows are the coast's own (this eaten into Westfall's, tried everywhere)
SHELVES = [(44.7, 50.0, 17.8, 27.0)]
SHELF = 0.5                                                  # and how gently a shelf's drop far from land
SLOPE = 0.16                                              # tiles: how gently the shallows go down
s = look.smooth


def parts(a, high, level):
    """Of a finished picture (floats) with its where pass's heights: how much each spot is sea, how grey the old sea is
    there with the change that takes the grey away, and how deep it looks (0 to 1)."""
    wet = (np.abs(high - level) <= 1.5) * s(a[..., 2] - a[..., 0], -8, 4)     # a sandy bottom shows through as nearly grey; a beach is far redder
    d = np.sqrt(((a[..., None, :] - GREYS) ** 2).sum(-1))
    i = d.argmin(-1)
    # only in a block with that water, where much of its sea is exactly that grey: elsewhere a sandy shallow is as grey
    old = (d.min(-1)[wet > 0.5] < 4).mean() > 0.15 if (wet > 0.5).any() else False
    grey = (1 - s(d.min(-1), 4, 24)) * old
    light = a @ np.array([0.3, 0.59, 0.11], np.float32)
    blue = s(a[..., 1] - a[..., 0], 22, 30)                 # the present sea is greener than it is red; the old grey isn't
    # deep sea in a shadow (Teldrassil's lies over miles of it) loses its green, and passed for shallows: it is far bluer than
    # any shallow, in the light or not
    shaded = s(a[..., 2] / np.maximum(a[..., 1], 1), 1.33, 1.40) * s(a[..., 2] - a[..., 0], 32, 40)
    return wet, grey, SEA - GREYS[i], np.maximum(grey, (1 - s(light, 56, 74)) * np.maximum(blue, shaded))


def depths(pictures, size, px=512):
    """How deep the sea is over the whole picture, a pixel every STEP. pictures: (image, heights, sea's level, x, y), each
    a finished block with its corner in the picture's pixels; size: the picture's, px its pixels a tile. Beyond them it is open sea."""
    w_, h = size[0] // STEP + 1, size[1] // STEP + 1
    deep, wet = np.ones((h, w_), np.float32), np.ones((h, w_), np.float32)
    for im, high, level, x, y in pictures:
        k = (im.width // STEP, im.height // STEP)
        m, _, _, d = parts(np.asarray(im.resize(k, Image.BOX)).astype(np.float32), np.asarray(high.resize(k, Image.NEAREST)).astype(np.float32), level)
        i, j = round(x / STEP), round(y / STEP)
        i0, j0, i1, j1 = max(0, i), max(0, j), min(w_, i + k[0]), min(h, j + k[1])
        if i1 > i0 and j1 > j0:
            deep[j0:j1, i0:i1] = (d * m)[j0 - j:j1 - j, i0 - i:i1 - i]; wet[j0:j1, i0:i1] = m[j0 - j:j1 - j, i0 - i:i1 - i]
    b = px * SLOPE / STEP
    near = np.clip(look.blur(deep.astype(np.float64), b) / (look.blur(wet.astype(np.float64), b) + 1e-3), 0, 1)
    # A shelf of the game's sea floor that ends in a drop, straight and far from land (Azshara's, 400 yards down along a line),
    # is no coast: it goes down over a wider stretch, from well inside its edge. By a shore the shallows keep their own
    w = px * SHELF / STEP
    wide = look.blur(deep.astype(np.float64), w) / (look.blur(wet.astype(np.float64), w) + 1e-3); land = look.blur(1.0 - wet.astype(np.float64), px * 0.12 / STEP)
    # (its edge wandering, in bays a third of a tile and a tenth across: a drop along a line stays a line however soft)
    rng = np.random.default_rng(11); wander = sum(k * n / n.std() for k, n in ((0.7, look.blur(rng.standard_normal(deep.shape), px * 0.30 / STEP)), (0.4, look.blur(rng.standard_normal(deep.shape), px * 0.09 / STEP))))
    wide = wide + 0.13 * wander * np.clip(4 * wide * (1 - wide), 0, 1)
    return Image.fromarray(np.maximum(near, s(wide, 0.06, 0.5) * (1 - s(land, 0.02, 0.2)) * on_shelf(np.arange(w_)[None, :] * STEP / px, np.arange(h)[:, None] * STEP / px)).astype(np.float32))


def on_shelf(across, down):
    """How far each spot (in tiles from the picture's corner; two arrays that broadcast) is one of the SHELVES: 0 to 1."""
    w = 0.0
    for x0, x1, y0, y1 in SHELVES:
        w = np.maximum(w, s(across, x0 - 0.5, x0 + 0.5) * (1 - s(across, x1 - 0.5, x1 + 0.5)) * s(down, y0 - 0.5, y0 + 0.5) * (1 - s(down, y1 - 0.5, y1 + 0.5)))
    return w


def kept(colour):
    """The colour as a JPEG gives it back: the open sea is exactly this in every tile and on the page round them."""
    b = io.BytesIO(); Image.new("RGB", (16, 16), tuple(int(v) for v in colour)).save(b, "JPEG", quality=88)
    return tuple(int(v) for v in np.asarray(Image.open(b).convert("RGB"))[8, 8])


def settle(a, sea):
    """Colours within three shades of the open sea's put exactly on it, those a little further eased towards it: tiles a shade apart
    showed as faint squares, one level against the next while they came in."""
    off = a - np.array(sea, np.float32); far = np.abs(off).max(-1, keepdims=True)
    t = np.clip((far - 3.4) / 4.0, 0, 1)
    return np.array(sea, np.float32) + off * t * t * (3 - 2 * t)


def deepen(im, high, level, depth, x, y, to, k=1.0, px=1024):
    """A finished block, its corner at x, y in the picture and k of the picture's pixels to one of its own, with its deep
    sea turned to the colour to."""
    a = np.asarray(im).astype(np.float32)
    wet, grey, change, _ = parts(a, np.asarray(high.resize(im.size, Image.NEAREST)).astype(np.float32), level)
    # (carried on past its end: it stops a few pixels short of the picture's, and a pale line was left along the foot of it)
    depth = Image.fromarray(np.pad(np.asarray(depth), 4, mode="edge")); shelf = on_shelf((x + np.arange(im.width) * k)[None, :] / px, (y + np.arange(im.height) * k)[:, None] / px)
    x, y = x + 4 * STEP, y + 4 * STEP
    d = np.asarray(depth.transform(im.size, Image.AFFINE, (k / STEP, 0, x / STEP, 0, k / STEP, y / STEP), Image.BILINEAR))
    a = a + change * (grey * wet)[..., None]
    a = a * (1 + (np.array(to, np.float32) / SEA - 1) * (d * wet)[..., None])
    # nowhere on its way down darker than the open sea: water in a shadow, darkened again, drew a dark ribbon along the shallows
    a = a + np.maximum(np.array(to, np.float32) - a, 0) * (s(d, 0.15, 0.6) * wet)[..., None]
    # far from any shore the sea is the open sea's colour whatever fell on it: Teldrassil's shadow lay across it for miles, with
    # an edge like a seam (what stands in it, ships and rocks, is not the sea and stays)
    a = a + (np.array(to, np.float32) - a) * (s(d, 0.9 - 0.55 * shelf, 1.0) * wet)[..., None]
    return Image.fromarray(np.clip(settle(a, kept(to)) + 0.5, 0, 255).astype(np.uint8))
