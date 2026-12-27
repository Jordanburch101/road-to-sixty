"""Ground the game left unfinished under a building: behind Stormwind's wall, where nobody can go, the land is a flat pit sixty yards
under the keep's rooms. Filled to the rooms' floors, up to where the hills round it rise, and the hills kept off the rooms; the new
ground is grass (colour_hi.png), as the block's own land has it, and scatter.py plants it (grove.png). stormwind.py gives the keep its
outside. Run after hires.py.
Usage: python unfinished.py folder x y n export_folder   (the block blend_prep.py made for x y n)"""
import sys
ARGS = sys.argv[1:]
import csv, math, os
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter
import cont
import bounds

Image.MAX_IMAGE_PIXELS = None
TILE = 533.33333
MAX = 51200 / 3
DX, DY = cont.DX, cont.DY
CITY = "21138_set0.obj"
# In the city model's own yards: the keep's rooms and the ways between them (x, x, y, y), the height of their floors less a step, how near the hills
# may come, and over how far they rise to their own height; and the wall the pit lies behind, the hills to the east, and those to
# the north, past which lies a valley of its own
ROOMS = [(-478, -432, 362, 408), (-434, -325, 344, 426), (-392, -344, 424, 496), (-330, -176, 345, 452), (-290, -222, 440, 502), (-279, -228, 500, 562)]
FLOOR, NEAR, EASE = 18.0, 14.0, 45.0
WALL, EAST, NORTH = 322.0, -95.0, ((-470, 596.0), (-1e9, 500.0))        # (north: from which x on, how far)
AREA = (-640, 20, 300, 700)              # all of it, and more


def placed(export, x0, y0, tiles):
    """Where the city's model stands in the block, if it does: (x, y, z), and how it is turned."""
    c0, r0 = x0 - DX, y0 - DY
    for j in range(-1, tiles + 1):
        for i in range(-1, tiles + 1):
            f = Path(export) / "maps" / cont.MAP / f"adt_{c0 + i}_{r0 + j}_ModelPlacementInformation.csv"
            if not f.exists(): continue
            for row in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
                if os.path.basename(row["ModelFile"].replace("\\", "/")) == CITY:
                    return tuple(float(row[k]) for k in ("PositionX", "PositionY", "PositionZ")), float(row["RotationY"])
    return None


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def level(x, y, z):
    """The land's height at the model's x and y, over the model's own zero, with the pit filled."""
    d = np.min([np.hypot(np.maximum(np.maximum(a - x, x - b), 0), np.maximum(np.maximum(c - y, y - e), 0)) for a, b, c, e in ROOMS], 0)
    low = np.minimum(z, FLOOR + np.maximum(z - FLOOR, 0) * smooth((d - NEAR) / EASE))
    return low + (np.maximum(low, FLOOR) - low) * smooth((y - WALL) / 16) * smooth((EAST - x) / 25) * smooth((np.select([x > a for a, _ in NORTH], [b for _, b in NORTH]) - y) / 16), d


def grass(col, px, size):
    """A lawn of that size out of the block's own grass: pieces of its greenest and most even ground, laid over one another at random, soft-edged."""
    a = np.asarray(col.resize((col.size[0] // 8, col.size[1] // 8), Image.BOX)).astype(np.float32); s = max(4, int(px / 8 * 40 / TILE)); found = []
    for j in range(0, a.shape[0] - s, s // 2):
        for i in range(0, a.shape[1] - s, s // 2):
            b = a[j:j + s, i:i + s]; m = b.mean((0, 1)); found.append((float(m[1] - (m[0] + m[2]) / 2 - 2 * b.std((0, 1)).mean()), i, j))
    found.sort(reverse=True); w = s * 8; pieces = [col.crop((i * 8, j * 8, i * 8 + w, j * 8 + w)) for _, i, j in found[:16]]
    even = np.mean([np.asarray(p).mean((0, 1)) for p in pieces], 0)
    pieces = [Image.fromarray(np.clip(np.asarray(p) + even - np.asarray(p).mean((0, 1)), 0, 255).astype(np.uint8)) for p in pieces]
    y, x = np.mgrid[0:w, 0:w] / (w - 1) * 2 - 1; soft = Image.fromarray((smooth((1 - np.hypot(x, y)) / .5) * 255).astype(np.uint8))
    out = Image.new("RGB", size, tuple(int(v) for v in even)); rng = np.random.default_rng(11)
    turns = [None, Image.ROTATE_90, Image.ROTATE_180, Image.ROTATE_270, Image.FLIP_LEFT_RIGHT, Image.FLIP_TOP_BOTTOM]
    step = w * .32; at = [(i, j) for j in np.arange(-w, size[1], step) for i in np.arange(-w, size[0], step)]; rng.shuffle(at)
    for i, j in at:
        p, t = pieces[rng.integers(len(pieces))], turns[rng.integers(6)]
        out.paste(p if t is None else p.transpose(t), (int(i + rng.uniform(-.2, .2) * w), int(j + rng.uniform(-.2, .2) * w)), soft)
    return out


def main():
    folder, x, y, n, export = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3]), ARGS[4]
    tiles, x0, y0 = n + 2, x - 1, y - 1
    at = placed(export, x0, y0, tiles) if cont.ID == 0 else None
    fine = np.load(folder / "heights_fine.npy").astype(np.float64); N = fine.shape[0]; cell = TILE * tiles / (N - 1)
    if at:
        # as blend_render places it (wow.export's add-on, in our frame), the other way about: from the land to the model's yards
        (px, pz, py), turn = (at[0][0], at[0][1], at[0][2]), math.radians(90 + at[1])
        e0, s0 = (x0 - DX) * TILE - px, (y0 - DY) * TILE - py
        jj, ii = np.mgrid[0:N, 0:N]; u, w = -(e0 + ii * cell), s0 + jj * cell
        # (the model's x lies turned by turn from west, its y from south)
        mx, my = u * math.cos(turn) + w * math.sin(turn), -u * math.sin(turn) + w * math.cos(turn)
        here = (mx > AREA[0]) & (mx < AREA[1]) & (my > AREA[2]) & (my < AREA[3])
    if not at or not here.any():
        print("no unfinished ground in this block")
        return
    new, d = level(mx, my, fine - pz); new = np.where(here, new + pz, fine)
    np.save(folder / "heights_fine.npy", new.astype(np.float32))
    changed = smooth((np.abs(new - fine) - 1) / 5)
    print("unfinished: the pit filled,", int((changed > .5).sum() * cell * cell), "square yards of new ground")
    js, is_ = np.nonzero(changed > 0); col = Image.open(folder / "colour_hi.png").convert("RGB"); size = col.size[0]; k = size / (N - 1)
    box = (max(0, int(is_.min() * k) - 8), max(0, int(js.min() * k) - 8), min(size, int(is_.max() * k) + 8), min(size, int(js.max() * k) + 8))
    layer = grass(col, size // tiles, (box[2] - box[0], box[3] - box[1]))
    # lighter and darker in broad patches, so that its repeats don't show
    gj, gi = np.mgrid[0:layer.size[1] // 8 + 1, 0:layer.size[0] // 8 + 1]; f = bounds.fbm((gi * 8 + box[0]) / size * tiles * 9, (gj * 8 + box[1]) / size * tiles * 9, 4, 77)
    f = np.asarray(Image.fromarray(((f * .5 + .5).clip(0, 1) * 255).astype(np.uint8)).resize(layer.size, Image.BICUBIC)).astype(np.float32)[..., None] / 255
    layer = Image.fromarray(np.clip(np.asarray(layer) * (.78 + .44 * f), 0, 255).astype(np.uint8))
    m = Image.fromarray((changed * 255).astype(np.uint8)).resize((int(N * k), int(N * k)), Image.BILINEAR).crop(box).filter(ImageFilter.GaussianBlur(3 * k))
    col.paste(Image.composite(layer, col.crop(box), m), box[:2]); col.save(folder / "colour_hi.png")
    # where trees may stand: on the new ground, clear of the rooms and thicker towards the hills, but not on its steep edges
    room = here & (changed > .3) & (d > 22) & (my > WALL + 26)
    Image.fromarray(np.where(room, np.clip(60 + (d - 22) * 4, 0, 255), 0).astype(np.uint8)).save(folder / "grove.png")


if __name__ == "__main__":
    main()
