"""A block's colour at high resolution, for blend_render.py ("colour": "colour_hi.png"): the game's own ground
textures, as wow.export bakes them per tile (tex_<col>_<row>.png, the same way round as the minimap), where the land
is the game's; blend_prep.py's colour (our filled land, the minimap elsewhere) where it is ours, joined by its
weight.png. Tiles wow.export has no texture for keep blend_prep's colour, enlarged.
Our filled land takes the neighbouring zone's own ground textures (filltex.py) unless RELIEF_FILL is "palette".
Usage: python hires.py folder x y n export_folder [px a tile]   (the block blend_prep.py made for x y n)"""
import os, sys
ARGS = sys.argv[1:]
from pathlib import Path
import numpy as np
from PIL import Image
Image.MAX_IMAGE_PIXELS = None
import cont
DX, DY = cont.DX, cont.DY   # the grid's tile = the game's tile + (DX, DY), as map-tiles.py has it (cont.py)

folder, x, y, n, export = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3]), Path(ARGS[4])
px = int(ARGS[5]) if len(ARGS) > 5 else 2048
tiles = n + 2
colour = Image.open(folder / "colour.png").convert("RGB")
weight = Image.open(folder / "weight.png").convert("L")
out = Image.new("RGB", (tiles * px, tiles * px))
picks, H = {}, None
if os.environ.get("RELIEF_FILL", "zone") == "zone":
    import filltex
    H = np.load(folder / "heights.npy")
    wc = np.asarray(weight.resize((tiles * 128,) * 2, Image.BILINEAR)).astype(np.float32) / 255
    picks = filltex.choices(H, wc, x, y, tiles)
found = 0
for j in range(tiles):
    for i in range(tiles):
        box = (i * 512, j * 512, (i + 1) * 512, (j + 1) * 512)
        base = colour.crop(box).resize((px, px), Image.BICUBIC)       # the minimap's colour, or our palette
        game = export / "maps" / cont.MAP / f"tex_{x - 1 + i - DX}_{y - 1 + j - DY}.png"
        if game.exists():
            found += 1
            base = Image.open(game).convert("RGB").resize((px, px), Image.LANCZOS)
        zone = filltex.tile_fill(picks, H, i, j, px, (x - 1, y - 1)) if picks else None
        ours = np.clip(zone, 0, 255) if zone is not None else np.asarray(colour.crop(box).resize((px, px), Image.BICUBIC)).astype(np.float32)
        w = np.asarray(weight.crop(box).resize((px, px), Image.BILINEAR)).astype(np.float32)[..., None] / 255
        ours = Image.fromarray((np.asarray(base).astype(np.float32) * (1 - w) + ours * w).astype(np.uint8))
        out.paste(ours, (i * px, j * px))
import redress
redress.redress(out, H if H is not None else np.load(folder / "heights.npy"), x, y, tiles, px, int(os.environ.get("RELIEF_CONTINENT", "0")), str(export))
# Rough painting the game left at a zone's edge: whole chunks given one texture each, nothing blended between them,
# so the ground changes in hard steps along the chunk grid. Where two such chunks with different textures meet, the
# colour is blended softly across the line (over about a chunk), from a blurred copy of the block.
import filltex
from PIL import ImageFilter
plain = np.zeros((tiles * 16, tiles * 16), np.int64)          # each chunk's only texture, 0 where it blends several
for j in range(tiles):
    for i in range(tiles):
        f = filltex.tilesrc.ids.get((x - 1 + i - DX, y - 1 + j - DY))
        if f and f[3]:
            for k, ls in enumerate(filltex.layers(f[3])):
                if len(ls) == 1:
                    plain[j * 16 + k // 16, i * 16 + k % 16] = ls[0]
edge = np.zeros_like(plain, bool)
a, b = plain[:, :-1], plain[:, 1:]; hard = (a > 0) & (b > 0) & (a != b); edge[:, :-1] |= hard; edge[:, 1:] |= hard
a, b = plain[:-1], plain[1:]; hard = (a > 0) & (b > 0) & (a != b); edge[:-1] |= hard; edge[1:] |= hard
if edge.any():
    small = (tiles * 64,) * 2                                   # four pixels a chunk
    mask = Image.fromarray((edge * 255).astype(np.uint8)).resize(small, Image.NEAREST).filter(ImageFilter.GaussianBlur(3))
    mask = mask.point(lambda v: min(255, v * 2)).resize(out.size, Image.BILINEAR)
    soft = out.resize(small, Image.BOX).filter(ImageFilter.GaussianBlur(2.5)).resize(out.size, Image.BICUBIC)
    out = Image.composite(soft, out, mask)
    print("softened", int(edge.sum()), "chunks on hard texture steps")
# Painted blends (RELIEF_RESHAPE, blend_prep.py's: notes.py's reshape.json) even out the broad colour here too: this
# is the picture the render uses, and on the game's own land blend_prep's colour does not reach it (map note 35's hard
# colour edge stayed). The broad and local colour are worked out at an eighth of the size, over land only, and their
# difference laid on, so the texture's own detail stays.
rp = os.environ.get("RELIEF_RESHAPE")
if rp and os.path.exists(rp):
    import json, look
    from PIL import ImageDraw
    k8 = px // 8                                                # pixels a tile at an eighth
    side = tiles * k8
    m = Image.new("F", (side, side), 0.0); d_ = ImageDraw.Draw(m)
    for c in json.load(open(rp)):
        if c.get("erase"):
            continue
        cx, cy, r = (c["x"] - (x - 1)) * k8, (c["y"] - (y - 1)) * k8, c["r"] * k8
        if -r < cx < side + r and -r < cy < side + r:
            d_.ellipse((cx - r, cy - r, cx + r, cy + r), fill=1.0)
    m = look.smooth(look.blur(np.asarray(m), k8 / 20), 0.05, 0.6)
    if m.max() > 0:
        W_ = np.load(folder / "water.npy")
        land = np.asarray(Image.fromarray(np.isnan(W_).astype(np.float32)).resize((side, side), Image.BILINEAR))
        small_ = np.asarray(out.resize((side, side), Image.BOX)).astype(np.float32)
        wb, wl = look.blur(land, k8 * 160 / 512) + 1e-4, look.blur(land, k8 * 10 / 512) + 1e-4
        diff = np.dstack([look.blur(small_[..., i] * land, k8 * 160 / 512) / wb - look.blur(small_[..., i] * land, k8 * 10 / 512) / wl
                          for i in range(3)]) * (m * land)[..., None]
        big = np.dstack([np.asarray(Image.fromarray(diff[..., i].astype(np.float32)).resize(out.size, Image.BILINEAR)) for i in range(3)])
        out = Image.fromarray(np.clip(np.asarray(out).astype(np.float32) + big, 0, 255).astype(np.uint8))
        print("painted blend over", round(float((m > 0.5).mean()), 3), "of the block")
out.save(folder / "colour_hi.png")
print("colour_hi.png:", found, "of", tiles * tiles, "tiles from the game's textures,", px, "px a tile")
