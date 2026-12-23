"""Blender test, step 1: a block's heights, water and colour, with unplayable land filled (our grown mountains and
calm palette), written for blend_render.py. Usage: python blend_prep.py x y n [out]  (tiles x-1..x+n, y-1..y+n)"""
import sys
ARGS = sys.argv[1:]
import os
import numpy as np
from PIL import Image
import tilesrc, engine, synth, json
synth.WILD.update(json.loads(os.environ.get("WILD", "{}")))

x, y, n = (int(a) for a in ARGS[:3])
out = ARGS[3] if len(ARGS) > 3 else "blend"
os.makedirs(out, exist_ok=True)
H, W, K, M = tilesrc.block(x, y, n)
tiles = n + 2
mask, inside = engine.wild_mask(H, W, M, x - 1, y - 1, tiles)
if mask.any() and os.environ.get("FILL", "1") == "1":
    cells = np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).resize((H.shape[1] - 1, H.shape[0] - 1), Image.BOX)) > 127
    cells = np.pad(cells, ((0, 1), (0, 1)), mode="edge")
    origin = (x - 1, y - 1)
    H = synth.grow(H, cells, origin, synth.WILD)
    M = synth.paint_unified(M, H, mask, dict(synth.WILD, origin=origin, inside=inside))
import look
# Hard zone edges painted on the map (RELIEF_RESHAPE: notes.py's reshape.json, circles on the ground in grid tiles):
# the height step there smoothed out, with a gentle roll so it isn't flat, and the broad colour evened out while
# the texture's own detail stays (a plain blur smeared the art). scatter.py grows a forest over them too.
rp = os.environ.get("RELIEF_RESHAPE")
if rp and os.path.exists(rp):
    from PIL import ImageDraw
    hs = H.shape[0] - 1                                       # height cells across the block
    # two masks: the colour evened out under every circle, the heights smoothed only under reshape notes' ("blend"
    # notes keep their hills)
    soft, shape = Image.new("F", (hs + 1, hs + 1), 0.0), Image.new("F", (hs + 1, hs + 1), 0.0)
    pits = []                                                 # spots to be evened out more broadly ("soft", in cells)
    d, ds = ImageDraw.Draw(soft), ImageDraw.Draw(shape)
    for c in json.load(open(rp)):
        if c.get("erase"):
            continue
        cx, cy, r = (c["x"] - (x - 1)) * 128, (c["y"] - (y - 1)) * 128, c["r"] * 128
        if -r < cx < hs + r and -r < cy < hs + r:
            d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=1.0)
            if c.get("soft", 8) != 8:
                pits.append((cx, cy, r, c["soft"]))
            elif c.get("heights", True):
                ds.ellipse((cx - r, cy - r, cx + r, cy + r), fill=1.0)
    for k in sorted({p[3] for p in pits}):
        pit = Image.new("F", (hs + 1, hs + 1), 0.0); dp = ImageDraw.Draw(pit)
        for cx, cy, r, _ in [p for p in pits if p[3] == k]:
            dp.ellipse((cx - r, cy - r, cx + r, cy + r), fill=1.0)
        pit = look.smooth(look.blur(np.asarray(pit), 7), 0.02, 0.7)
        H = (H + pit * (look.blur(H.astype(np.float64), k) - H)).astype(np.float32)
    soft = look.smooth(look.blur(np.asarray(soft), 6), 0.05, 0.6)
    shape = look.smooth(look.blur(np.asarray(shape), 6), 0.05, 0.6)
    if soft.max() > 0:
        if shape.max() > 0:
            gy, gx = np.mgrid[0:hs + 1, 0:hs + 1]
            roll = synth.rolling((x - 1 + gx / 128) * 3.2, (y - 1 + gy / 128) * 3.2, 5, 97) * 8
            H = (H + shape * (look.blur(H.astype(np.float64), 8) + roll - H)).astype(np.float32)
        sp = np.asarray(Image.fromarray((soft * 255).astype(np.uint8)).resize((M.shape[1], M.shape[0]), Image.BILINEAR)).astype(np.float32)[..., None] / 255
        # over land only (blurred with the land as weight, applied on land), so the shore's colour stays out of the sea
        Mf = M.astype(np.float32)
        lw = np.isnan(W[:M.shape[0] // 4, :M.shape[1] // 4]).astype(np.float32)
        lw = np.asarray(Image.fromarray(lw).resize((M.shape[1], M.shape[0]), Image.BILINEAR))
        wb, wl = look.blur(lw, 160) + 1e-4, look.blur(lw, 24) + 1e-4
        broad = np.dstack([look.blur(Mf[..., k] * lw, 160) / wb for k in range(3)])
        local = np.dstack([look.blur(Mf[..., k] * lw, 24) / wl for k in range(3)])
        M = np.clip(Mf + sp * lw[..., None] * (broad - local), 0, 255).astype(np.uint8)
        print("reshape:", round(float((soft > 0.5).mean()), 3), "of the block")
# how much of each pixel is our own filled land (1) rather than the game's (0), for hires.py
weight = look.smooth(look.blur(mask.astype(np.float32), synth.WILD.get("join", 48)), 0.1, 0.9) if mask.any() else np.zeros(mask.shape, np.float32)
Image.fromarray((np.clip(weight, 0, 1) * 255).astype(np.uint8)).save(f"{out}/weight.png")
np.save(f"{out}/heights.npy", H.astype(np.float32))
# where the game cuts the ground away (under buildings that reach below it), a height cell each, for blend_render.py
import adt
holes = np.zeros((tiles * 128, tiles * 128), bool)
for j in range(tiles):
    for i in range(tiles):
        f = tilesrc.ids.get((x - 1 + i - tilesrc.DX, y - 1 + j - tilesrc.DY))
        if f:
            holes[j * 128:(j + 1) * 128, i * 128:(i + 1) * 128] = adt.holes(f[0])
np.save(f"{out}/holes.npy", holes)
np.save(f"{out}/water.npy", W.astype(np.float32))
# each water cell's liquid, for blend_render.py (adt.liquid_kinds: 0 water, 1 lava, 2 slime, 3 fel...); our own sea (kinds 2 and 9, bounds.py and tilesrc.py) is water
bank = adt.liquid_kinds()
look_up = np.zeros(int(K.max()) + 1, np.uint8)
for k_ in np.unique(K):
    look_up[k_] = bank.get(int(k_), 0) if k_ not in (2, 9) else 0
np.save(f"{out}/liquid.npy", look_up[K])
Image.fromarray(M).save(f"{out}/colour.png")
print("block", (x - 1, y - 1), tiles, "tiles", H.shape, "heights", float(H.min()), float(H.max()),
      "water cells", int((~np.isnan(W)).sum()))
