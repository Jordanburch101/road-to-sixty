"""Ground the game left unfinished under a building: behind Stormwind's wall, where nobody can go, the land is a flat pit sixty yards
under the keep's rooms. Filled to the rooms' floors, up to where the hills round it rise, and the hills kept off the rooms; the new
ground is grass (colour_hi.png), as the block's own land has it, and scatter.py plants it (grove.png). stormwind.py gives the keep its
outside. And south of the city, round the Mage Quarter and the Park, where the land is a pit too, with the crypt under the Slaughtered Lamb
standing open in it: raised to the foot of the walls, over the crypt, and joined to the hills (SOUTH, FEET). The same behind the Cathedral and the
harbour's wall, beside the Stockade and round Old Town's fort (AREAS), and lower between the houses (YARDS). filled.npy says which ground is new: 255, whose
trees are Elwynn's (scatter.py) and where the game's own, down in the pits, are left out (blend_render.py); 200 the pit left beside it under the city; 100 round about. Run after hires.py.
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
# The other ground of the kind, each its outline and heights: behind the Cathedral and the harbour's wall; between the Park and the Stockade; round Old
# Town's fort, whose yards were hidden under great trees; and behind the Dwarven District
WEST = [(-462, -80), (-522, -97), (-532, -60), (-556, -14), (-600, -2), (-640, -10), (-700, -20), (-797, -20), (-803, -8), (-803, 150), (-775, 172), (-745, 240), (-690, 330), (-640, 420),
        (-545, 420), (-530, 352), (-538, 330), (-536, 225), (-540, 205), (-496, 192), (-476, 186), (-474, 112), (-455, 96), (-466, 70), (-478, 44), (-478, -30), (-466, -60)]
WEST_FEET = [(-540, 0, 5.2), (-508, -42, 5.8), (-508, 60, 5.8), (-500, -78, 4), (-500, 88, 3), (-478, 150, 1), (-560, 260, 3), (-620, 40, 4), (-745, 10, 2), (-790, 90, 3), (-700, -10, 2), (-560, 380, 8)]
NORTH_PARK = [(-532, -165), (-462, -165), (-438, -176), (-450, -188), (-478, -205), (-492, -240), (-505, -262), (-528, -272), (-548, -290), (-562, -322), (-590, -322), (-590, -200), (-560, -190)]
FORT = [(-160, 325), (-132, 300), (-94, 292), (-90, 250), (-60, 240), (-58, 198), (-24, 188), (-20, 128), (70, 128), (125, 250), (110, 400), (-52, 400), (-72, 352), (-98, 338), (-150, 328)]
FORT_FEET = [(-10, 230, -2.5), (-60, 300, -2.5), (-140, 318, -3), (30, 180, 0), (70, 260, 4), (20, 350, 8), (-50, 370, 8), (0, 145, -2)]
NOOK, NOOK_FEET = [(-34, 178), (62, 182), (62, 199), (12, 196.5), (-30, 191)], [(-5, 184, 16), (28, 188, 16), (55, 191, 18)]          # (a dark slit between the hill and the wall by the front gate's tower: Jordan's note)
DWARVES = [(-424, 322), (-400, 298), (-312, 286), (-298, 322), (-318, 323), (-386, 337)]
# Where the ground beside the Park is to be thick with trees (Jordan's note), planted as the courts are
LUSH = [(-590, -200), (-532, -165), (-462, -165), (-438, -176), (-450, -188), (-478, -205), (-492, -240), (-505, -262), (-528, -272), (-548, -290), (-562, -322), (-590, -322)]
# And along the wall under the keep, on both its sides (another): some trees, and more low growth
HEDGE = [[(-226, 336), (-226, 366), (-150, 372), (-108, 350), (-108, 338), (-171, 330)], [(-141, 294), (-141, 326), (-100, 338), (-84, 322), (-96, 296)]]
# The harbour's wall, which the hill ran over: from, to, how high its walk is at either end, how far under that the ground is kept, how near, and how it rises past that
WALLED = ((-799, 14), (-799, 172), 23.2, 2.2, 9.0, 9.5, .75)
# Where buildings stand on it, and nothing grows: circles, and outlines
STANDS = [(-402, -373, 27), (-412, -263, 15), (-452, -400, 14), (-556, -366, 14), (-62, -320, 26), (-498, -264, 18), (-762, -8, 62), (-798, 90, 22), (-547, -229, 30), (-541, 330, 27), (-541, 225, 27), (52, 201, 27), (55, 328, 27),
          (-476, 185, 16), (-476, 118, 16), (-479, 334, 27), (-404, 334, 27)]
STAND = [[(-94, 182), (68, 182), (68, 342), (-30, 356), (-94, 332)], [(-526, -62), (-470, -62), (-470, 78), (-526, 78)]]
AREAS = [(WEST, WEST_FEET), (NORTH_PARK, [(-500, -200, -6)]), (FORT, FORT_FEET), (NOOK, NOOK_FEET), (DWARVES, [(-350, 310, -4)])]
# (and between the houses, under the streets: outlines and heights, no trees)
YARDS = [([(-462, -62), (-462, 86), (-400, 98), (-330, 84), (-312, 0), (-332, -72), (-400, -86)], -6.5), ([(-528, 205), (-528, 312), (-332, 312), (-302, 250), (-312, 200)], -11.0),
         ([(-206, 182), (-206, 290), (-112, 300), (-74, 250), (-62, 188)], -7.5), ([(-216, -72), (-216, 80), (-62, 92), (-62, -76)], -10.5)]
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


def raised(x, y, z, feet, mound=False):
    """The land in one of the outlines, raised to the heights along it."""
    w = [((x - a) ** 2 + (y - b) ** 2 + 60) ** -1.5 for a, b, _ in feet]; low = sum(k * h for k, (_, _, h) in zip(w, feet)) / sum(w)
    if mound: low = low + MOUND[2] * np.exp(-((x - MOUND[0]) ** 2 + (y - MOUND[1]) ** 2) / MOUND[3] ** 2)
    e = 5.0; up = np.maximum(z, low) + e * np.exp(-np.abs(z - low) / e) / 2          # (the hills run into it, no crease)
    return np.where(low + 12 > z, z + (np.maximum(up, z) - z) * (smooth((y - END[1]) / (END[0] - END[1])) if mound else 1), z)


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


def courts(export, pz, px, py, turn, land):
    """What grows in the courts between the houses (YARD, YARDS), where nobody can go: small trees where there is room, bushes where it is narrow, none
    where anything is built. A list of (plant, x, height, z, size, turned), in the game's own yards."""
    import cavepit
    model = Path(export) / "world/wmo/autogen-names/stormwindcity" / CITY; C = .5; V, F, g, out = [], [], "", []
    if not model.exists(): return out
    for l in open(model, encoding="utf-8"):
        if l.startswith("v "): a = l.split(); V.append((float(a[1]), -float(a[3]), float(a[2])))
        elif l.startswith("g "): g = l.split()[1].lower()
        elif l.startswith("f ") and not g.startswith("mountains"): F.append([int(k.split("/")[0]) - 1 for k in l.split()[1:4]])
    A = np.array(V)[np.array(F)]; rng = np.random.default_rng(23)
    # each: how far it must stand from a wall, how much of its width is its own, its least and most size, and how wide it is at size 1
    KINDS = [("elwynntreecanopy04", 5.5, .62, .20, .27, 52.7), ("elwynntreecanopy04", 3.4, .62, .12, .18, 52.7), ("elwynntreemid01", 2.6, .7, .8, 1.2, 7.6), ("elwynnbush09", 1.9, .62, .8, 1.3, 5.7), ("elwynnbush09", 1.1, .7, .45, .7, 5.7)]
    for outline, h in [(YARD, YARD_HIGH), *YARDS, (LUSH, -6.0), *((q, 0.0) for q in HEDGE)]:
        P = np.array(outline); (x0, y0), (x1, y1) = P.min(0) - 5, P.max(0) + 5; W, H = int((x1 - x0) / C), int((y1 - y0) / C); built, ring = Image.new("L", (W, H)), Image.new("L", (W, H))
        at = lambda q: [((p[0] - x0) / C, (y1 - p[1]) / C) for p in q]; ImageDraw.Draw(ring).polygon(at(outline), fill=255); d = ImageDraw.Draw(built)
        for t in A[(A[:, :, 0].max(1) > x0) & (A[:, :, 0].min(1) < x1) & (A[:, :, 1].max(1) > y0) & (A[:, :, 1].min(1) < y1) & (A[:, :, 2].max(1) > h - .3)]: d.polygon(at(t), fill=255, outline=255)
        ways = model.with_name(CITY.replace(".obj", ".walked.npy"))          # (nor where one walks: walkable.py's walk)
        W_ = np.load(ways) if ways.exists() else np.zeros((0, 4)); W_ = W_[(W_[:, 0] > x0) & (W_[:, 0] < x1) & (W_[:, 1] > y0) & (W_[:, 1] < y1) & (W_[:, 2] > h - 6)]; d.point([((x - x0) / C, (y1 - y) / C) for x, y, *_ in W_.tolist()], fill=255)
        free = (np.asarray(ring) > 0) & (np.asarray(built) == 0); r, c = cavepit.nearest(~free); v, u = np.mgrid[0:H, 0:W]; clear = np.hypot(r - v, c - u) * C * free; had = []
        for name, off, own, least, most, wide in ([("elwynntreecanopy04", 9.0, .62, .30, .40, 52.7)] if outline is LUSH else [("elwynntreecanopy04", 6.0, 1.5, .22, .30, 52.7)] if outline in HEDGE else []) + KINDS[outline in HEDGE:]:
            spots = np.argwhere(clear > off); rng.shuffle(spots)
            for j, i in spots:
                s = rng.uniform(least, most); w = wide * s * own; x, y = x0 + (i + .5) * C, y1 - (j + .5) * C
                if any(math.hypot(x - a, y - b) < (w + q) / 2 for a, b, q in had): continue
                had.append((x, y, w)); X, Z = px - (x * math.cos(turn) - y * math.sin(turn)), py + x * math.sin(turn) + y * math.cos(turn); out.append((name, X, (land(X, Z) if outline is LUSH or outline in HEDGE else pz + h) - .4, Z, s, float(rng.uniform(0, 360))))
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
    def drawn(outline, soft=0):
        im = Image.new("L", (N, N)); ImageDraw.Draw(im).polygon([((-(a * math.cos(turn) - b * math.sin(turn)) - e0) / cell, (a * math.sin(turn) + b * math.cos(turn) - s0) / cell) for a, b in outline], fill=255)
        return np.asarray(im.filter(ImageFilter.GaussianBlur(soft)) if soft else im) / 255.0
    ring = np.zeros((N, N)); low_hills = 0
    for outline, feet in [(SOUTH, FEET), *AREAS]:
        r = drawn(outline, 1.2)
        if r.any(): new = new + np.maximum(raised(mx, my, fine - pz, feet, outline is SOUTH) + pz - new, 0) * r; ring = np.maximum(ring, r)
        if outline is WEST: low_hills = r * smooth((38 - (fine - pz)) / 10)          # (its foothills, bare earth that great trees stood over)
    yard = np.zeros((N, N))
    if ring.any():
        for outline, h in [(YARD, YARD_HIGH), *YARDS]: y_ = drawn(outline); yard = np.maximum(yard, y_); new = np.where(y_ > .5, np.maximum(new, h + pz), new)
        # the game's holes in the pit's ground, over its cellars and the crypt's stair, are closed with it
        holes = np.load(folder / "holes.npy"); M = holes.shape[0]; to = (np.arange(M) * (N - 1) / M + .5).astype(int); holes[(ring > .5)[np.ix_(to, to)]] = False; np.save(folder / "holes.npy", holes)
    (ax, ay), (bx, by), h0, h1, under, near, rise = WALLED; t = np.clip((my - ay) / (by - ay), 0, 1); far = np.hypot(mx - ax, my - (ay + (by - ay) * t)); kept = h0 + (h1 - h0) * t - under + np.maximum(far - near, 0) * rise
    new = np.where(far < 60, np.minimum(new, np.maximum(kept, -40) + pz), new)
    # and nowhere over a street of the game's: a yard under the lowest one can walk on under the sky there (walkable.py's walk), but for the tram's tunnel, which runs deep under the keep's lawn
    ways = Path(export) / "world/wmo/autogen-names/stormwindcity" / CITY.replace(".obj", ".walked.npy")
    if ways.exists():
        W = np.load(ways); W = W[(W[:, 3] > 0) & ((W[:, 1] < WALL) | (W[:, 2] > 0))]; X, Z = px - (W[:, 0] * math.cos(turn) - W[:, 1] * math.sin(turn)), py + W[:, 0] * math.sin(turn) + W[:, 1] * math.cos(turn); low = np.full((N, N), 1e9)
        for a in (-1, 0, 1):
            for b in (-1, 0, 1): np.minimum.at(low, (((Z - py - s0) / cell).round().astype(int).clip(1, N - 2) + a, ((X - px - e0) / cell).round().astype(int).clip(1, N - 2) + b), W[:, 2])
        new = np.where(new > fine, np.maximum(fine, np.minimum(new, low - 1 + pz)), new)
    np.save(folder / "heights_fine.npy", new.astype(np.float32))
    changed = smooth((np.abs(new - fine) - 1) / 5)
    # (the gentle ground inside the outlines is grass too: it was the same bare earth)
    sy, sx = np.gradient(new, cell); changed = np.maximum(changed, smooth((ring - .5) * 4) * smooth((.75 - np.hypot(sx, sy)) / .3)); changed = np.maximum(changed, low_hills * smooth((1.5 - np.hypot(sx, sy)) / .5))
    print("unfinished: the pits filled,", int((changed > .5).sum() * cell * cell), "square yards of new ground")
    if not (changed > 0).any(): return             # (a block that only touches the city's: Blackrock Mountain's)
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
    # How near the middle of a wood a spot is (2 to 255; scatter.py plants woods, their edges and the glades each their own way),
    # the woods mostly at the hills' feet; 1 along the walls, for bushes only
    off = np.asarray(Image.fromarray((ring * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(13))) > 200          # (a dozen yards in from the outline)
    hill = np.asarray(Image.fromarray(((new - fine < .5) & (fine - pz > 4) * 1).astype(np.uint8) * 255).filter(ImageFilter.BoxBlur(14))) / 255.0
    gj, gi = np.mgrid[0:N // 4 + 1, 0:N // 4 + 1]; f = np.asarray(Image.fromarray(bounds.fbm((gi * 4 / N * tiles + x0) * 12, (gj * 4 / N * tiles + y0) * 12, 3, 41).astype(np.float32)).resize((N, N), Image.BICUBIC))
    thick = np.where((ring > .5) & (changed > .3), np.where(off, np.clip((f * .5 + .5 - .42) / .28 + hill * .45, .01, 1) * 255, 1), 0)
    thick = np.where(here & (changed > .3) & (d > 9) & (my > WALL + 12), np.where(room, np.clip((f * .5 + .5 - .42) / .28 + hill * .45, .01, 1) * 255, 1), thick)
    for a, b, r in STANDS: thick[np.hypot(mx - a, my - b) < r] = 0
    for outline in [*STAND, LUSH, *HEDGE]: thick[drawn(outline) > 0] = 0
    Image.fromarray(thick.astype(np.uint8)).save(folder / "grove.png")
    # (200: the pit left under the city round about, where no painted forest is to grow up through the walls)
    round_ = np.asarray(Image.fromarray(((ring > .5) * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(20))) > 0
    if yard.any():
        import json
        grown = courts(export, pz, px, py, turn, lambda X, Z: float(new[min(N - 1, max(0, round((Z - py - s0) / cell))), min(N - 1, max(0, round((X - px - e0) / cell)))])); (folder / "courts.json").write_text(json.dumps(grown)); print("between the houses:", len(grown), "trees and bushes")
    np.save(folder / "filled.npy", np.where(((ring > .5) | here) & (changed > .3), 255, np.where((yard > .5) | (ring > .5) | round_ & (new - pz < -30) & (my > -410), 200, np.where(round_, 100, 0))).astype(np.uint8))


if __name__ == "__main__":
    main()
