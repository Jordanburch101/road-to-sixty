"""Ground the game left unfinished under a building: behind Stormwind's wall, where nobody can go, the land is a flat pit sixty yards
under the keep's rooms. Filled to the rooms' floors, up to where the hills round it rise, and the hills kept off the rooms; the new
ground is grass (colour_hi.png), as the block's own land has it, and scatter.py plants it (grove.png). stormwind.py gives the keep its
outside. And south of the city, round the Mage Quarter and the Park, where the land is a pit too, with the crypt under the Slaughtered Lamb
standing open in it: raised to the foot of the walls, over the crypt, and joined to the hills (SOUTH, FEET). filled.npy says which ground is
new: 128 behind the keep, 255 in the south (and 200 beside it, under the city), whose trees are Elwynn's (scatter.py) and where the game's own, down in the pit, are left out
(blend_render.py). Run after hires.py.
Usage: python unfinished.py folder x y n export_folder   (the block blend_prep.py made for x y n)"""
import sys
ARGS = sys.argv[1:]
import csv, math, os
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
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
# The south: its outline, along the city's walls (within their thickness) and out past the pit, over the hills; how high the ground lies at places
# along it, evened out between them; and the crypt's mound: middle, how much higher, how wide
SOUTH = [(-380, -252), (-405, -256), (-447, -280), (-424, -310), (-422, -345), (-438, -385), (-470, -403), (-500, -409), (-540, -398), (-560, -430), (-440, -520), (0, -520), (0, -160),
         (-46, -150), (-46, -60), (-125, -60), (-125, -120), (-112, -165), (-88, -200), (-84, -232), (-90, -262), (-84, -290), (-84, -320), (-98, -345), (-122, -358), (-152, -362),
         (-168, -384), (-192, -394), (-220, -394), (-245, -384), (-272, -384), (-298, -368), (-314, -350), (-318, -330), (-316, -306), (-340, -302), (-372, -303), (-386, -300)]
FEET = [(-322, -330, 0), (-317, -352, 6), (-300, -370, 12), (-245, -388, 16), (-190, -398, 14), (-165, -388, 14), (-120, -362, 17), (-78, -320, 26), (-52, -332, 24), (-80, -290, 13), (-80, -230, 11),
        (-85, -200, 3), (-108, -150, 0), (-60, -110, -8), (-110, -70, -9), (-400, -270, -6), (-420, -300, -6), (-418, -345, -6), (-435, -388, -6), (-500, -415, -6), (-380, -305, -6), (-345, -310, -4),
        (-380, -420, 0), (-300, -450, 8), (-200, -450, 10), (-100, -420, 14), (-30, -300, 16), (-30, -200, 8)]
# (and between the Mage Quarter's houses, under its streets: its outline and height, no trees)
YARD, YARD_HIGH = [(-245, -325), (-245, -265), (-215, -200), (-120, -190), (-105, -260), (-112, -325), (-160, -345), (-215, -360)], -1.0
MOUND, END = (-268, -405, 24, 40), (-472, -508)             # (END: over which stretch, southwards, the fill gives way to the hills' far side)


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


def south(x, y, z):
    """The land south of the city, raised: its new height, where the outline takes it in (0 to 1)."""
    w = [((x - a) ** 2 + (y - b) ** 2 + 60) ** -1.5 for a, b, _ in FEET]; low = sum(k * h for k, (_, _, h) in zip(w, FEET)) / sum(w)
    low = low + MOUND[2] * np.exp(-((x - MOUND[0]) ** 2 + (y - MOUND[1]) ** 2) / MOUND[3] ** 2)
    e = 5.0; up = np.maximum(z, low) + e * np.exp(-np.abs(z - low) / e) / 2          # (the hills run into it, no crease)
    return np.where(low + 12 > z, z + (np.maximum(up, z) - z) * smooth((y - END[1]) / (END[0] - END[1])), z)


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
    # the south, its outline drawn on the block's grid (from the model's yards to the land: the other way about once more)
    at_ = [((-(a * math.cos(turn) - b * math.sin(turn)) - e0) / cell, (a * math.sin(turn) + b * math.cos(turn) - s0) / cell) for a, b in SOUTH]
    ring = Image.new("L", (N, N)); ImageDraw.Draw(ring).polygon(at_, fill=255); ring = np.asarray(ring.filter(ImageFilter.GaussianBlur(1.2))) / 255.0
    new = new + (south(mx, my, fine - pz) + pz - fine) * ring
    yard = np.zeros((N, N))
    if ring.any():
        yard = Image.new("L", (N, N)); ImageDraw.Draw(yard).polygon([((-(a * math.cos(turn) - b * math.sin(turn)) - e0) / cell, (a * math.sin(turn) + b * math.cos(turn) - s0) / cell) for a, b in YARD], fill=255)
        yard = np.asarray(yard) / 255.0; new = np.where(yard > .5, np.maximum(new, YARD_HIGH + pz), new)
        # the game's holes in the pit's ground, over its cellars and the crypt's stair, are closed with it
        holes = np.load(folder / "holes.npy"); M = holes.shape[0]; to = (np.arange(M) * (N - 1) / M + .5).astype(int); holes[(ring > .5)[np.ix_(to, to)]] = False; np.save(folder / "holes.npy", holes)
    np.save(folder / "heights_fine.npy", new.astype(np.float32))
    changed = smooth((np.abs(new - fine) - 1) / 5)
    print("unfinished: the pits filled,", int((changed > .5).sum() * cell * cell), "square yards of new ground")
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
    thick = np.where(room, np.clip(60 + (d - 22) * 4, 0, 255), 0)
    # and in the south: how near the middle of a wood a spot is (2 to 255; scatter.py plants woods, their edges and the glades each their own way),
    # the woods mostly at the hills' feet; 1 along the walls, for bushes only
    off = np.asarray(Image.fromarray((ring * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(13))) > 200          # (a dozen yards in from the outline)
    hill = np.asarray(Image.fromarray(((new - fine < .5) & (fine - pz > 4) & (my < WALL) * 1).astype(np.uint8) * 255).filter(ImageFilter.BoxBlur(14))) / 255.0
    gj, gi = np.mgrid[0:N // 4 + 1, 0:N // 4 + 1]; f = np.asarray(Image.fromarray(bounds.fbm((gi * 4 / N * tiles + x0) * 12, (gj * 4 / N * tiles + y0) * 12, 3, 41).astype(np.float32)).resize((N, N), Image.BICUBIC))
    thick = np.where((ring > .5) & (changed > .3), np.where(off, np.clip((f * .5 + .5 - .42) / .28 + hill * .45, .01, 1) * 255, 1), thick)
    Image.fromarray(thick.astype(np.uint8)).save(folder / "grove.png")
    # (200: the pit left under the city round about, where no painted forest is to grow up through the walls)
    round_ = np.asarray(Image.fromarray(((ring > .5) * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(20))) > 0
    np.save(folder / "filled.npy", np.where((ring > .5) & (changed > .3), 255, np.where((yard > .5) | round_ & (new - pz < -30) & (my > -410), 200, np.where(changed > .3, 128, 0))).astype(np.uint8))


if __name__ == "__main__":
    main()
