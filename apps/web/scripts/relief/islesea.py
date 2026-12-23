"""The sea round Zephras Isle, which the game leaves out: its cliffs fall away to a void, painted black where they end,
and the tiles round it are holes. For a block of the isle this lays a real sea at LEVEL, the same in every block: the
void becomes a deep sea bed with water over it, so blend_render.py draws it as any coast. The black starts at a height
of its own all round the isle (100 yards in the south, 600 in the west): LEVEL hides most of it, and the rest of the
cliffs' black is painted with the rock above it. Run after fine.py and hires.py, whose files it changes.
Usage: python islesea.py folder x y n   (the block blend_prep.py made for x y n)"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter
import bounds, look, tilesrc

Image.MAX_IMAGE_PIXELS = None
LEVEL = 250.0             # yards: the sea round the isle
DEEP = 150.0              # yards under it: the sea bed, deep enough to look like the open sea
BLACK = 45                # colours (0 to 255) darker than this, joined to the void, are the cliffs' black


def spread(m, r):
    """A mask grown by r cells."""
    return np.asarray(Image.fromarray(m.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(2 * r + 1))) > 0


def reach(seed, room):
    """What of room joins seed."""
    seed = seed & room
    while True:
        grown = spread(seed, 1) & room
        if (grown == seed).all():
            return seed
        seed = grown


def main():
    folder, x, y, n = Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
    tiles = n + 2
    H, W = np.load(folder / "heights.npy"), np.load(folder / "water.npy")
    holes, LQ = np.load(folder / "holes.npy"), np.load(folder / "liquid.npy")
    # the void: the wide holes, and where the game has no tile (the small holes on the isle are its caves' mouths)
    none = np.zeros_like(holes)
    for j in range(tiles):
        for i in range(tiles):
            if (x - 1 + i - tilesrc.DX, y - 1 + j - tilesrc.DY) not in tilesrc.ids:
                none[j * 128:(j + 1) * 128, i * 128:(i + 1) * 128] = True
    void = holes | none
    void = reach(~spread(~void, 4), void)

    def bed(h):
        """The heights with the void as sea bed, and nothing under it. A vertex the isle's own ground uses is kept."""
        k = (h.shape[0] - 1) // void.shape[0]
        v = np.pad(np.repeat(np.repeat(void, k, 0), k, 1), 1, mode="edge")
        v = v[:-1, :-1] & v[1:, :-1] & v[:-1, 1:] & v[1:, 1:]
        return np.maximum(np.where(v, LEVEL - DEEP, h), LEVEL - DEEP).astype(h.dtype)
    H = bed(H)
    np.save(folder / "heights.npy", H)
    if (folder / "heights_fine.npy").exists():
        np.save(folder / "heights_fine.npy", bed(np.load(folder / "heights_fine.npy")))
    low = np.minimum(np.minimum(H[:-1, :-1], H[1:, :-1]), np.minimum(H[:-1, 1:], H[1:, 1:])) < LEVEL
    sea = void | low
    np.save(folder / "water.npy", np.where(sea, LEVEL, W).astype(np.float32))
    np.save(folder / "liquid.npy", np.where(sea, 0, LQ).astype(np.uint8))
    np.save(folder / "holes.npy", holes & ~void)

    # the black painted over with the rock beside it: the broad colour carried out from the rock, finer near it, and
    # the rock's own unevenness made up, fixed to the world so the blocks agree
    for name in ("colour_hi.png", "colour.png"):
        if not (folder / name).exists():
            continue
        im = Image.open(folder / name).convert("RGB")
        size = im.size
        side = void.shape[0]
        c = np.asarray(im.resize((side, side), Image.BOX)).astype(np.float32)
        black = reach(void, void | (c.max(2) < BLACK))
        black = spread(black, 2)                          # the rock is darkened a little before it turns black
        # (rock only: near its edge the cliff's lit ground, not meadow or road further in)
        ok = (~black).astype(np.float64)
        fill, have = np.zeros_like(c, np.float64), np.zeros((side, side))
        for r in (3, 8, 20, 50):
            wt = look.blur(ok, r)
            part = np.dstack([look.blur(c[..., k] * ok, r) for k in range(3)]) / np.maximum(wt, 1e-6)[..., None]
            take = np.clip(wt / 0.15, 0, 1) * (1 - have)
            fill += part * take[..., None]
            have += take
        fill = np.where(have[..., None] > 1e-3, fill / np.maximum(have, 1e-3)[..., None], 90.0)
        # and dark out on the sea bed, as the open sea's is, so the water over it comes to the open sea's colour
        near = np.clip(look.blur((~void).astype(np.float64), 12) * 3, 0, 1)[..., None]
        fill = np.dstack([look.blur(fill[..., k], 2) for k in range(3)]) * near
        px = np.arange(size[0]) / size[0] * tiles
        gx, gy = np.meshgrid(x - 1 + px[::2], y - 1 + px[::2])
        grain = bounds.fbm(gx * 24.0, gy * 24.0, 5, 733).astype(np.float32)
        grain = np.asarray(Image.fromarray(grain).resize(size, Image.BILINEAR))
        soft = np.asarray(Image.fromarray(black.astype(np.uint8) * 255).resize(size, Image.BILINEAR)
                          .filter(ImageFilter.GaussianBlur(size[0] / side))).astype(np.float32) / 255
        big = np.asarray(Image.fromarray(np.clip(fill, 0, 255).astype(np.uint8)).resize(size, Image.BICUBIC)).astype(np.float32)
        a = np.asarray(im).astype(np.float32)
        a += (big * (1 + 0.22 * grain[..., None]) - a) * soft[..., None]
        Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(folder / name)
    print("islesea:", round(float(sea.mean()), 3), "of the block is sea at", LEVEL, "yards")


if __name__ == "__main__":
    main()
