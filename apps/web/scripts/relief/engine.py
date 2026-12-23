"""One tile of our map with everything: relief and lean (look3.py), sea floor as sea and made-up land and sea where
the game has no tiles (bounds.py, set up once with use_bounds), and the terrain engine (synth.py) in placeholder
patches. A tile with patches is worked out on a block two tiles wider each way, so the engine sees the same land
around a place from either side of a tile edge."""
import json, os
from pathlib import Path
import numpy as np
from PIL import Image
import tilesrc, look3, quilt, synth, playable, cont
import look
tilesrc.MEND = False; tilesrc.MELT = False
MARGIN = 32
P = dict(look3.P); P.update(json.load(open(Path(__file__).with_name("model2.json"))))

def _drop_small(a, least):
    """a without its 4-connected groups of fewer than least cells."""
    seen = np.zeros_like(a); out = a.copy(); h, w = a.shape
    for j0, i0 in zip(*np.nonzero(a)):
        if seen[j0, i0]: continue
        group = [(j0, i0)]; seen[j0, i0] = True; k = 0
        while k < len(group):
            j, i = group[k]; k += 1
            for jj, ii in ((j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)):
                if 0 <= jj < h and 0 <= ii < w and a[jj, ii] and not seen[jj, ii]:
                    seen[jj, ii] = True; group.append((jj, ii))
        if len(group) < least:
            for j, i in group: out[j, i] = False
    return out

def _models(x0, y0, tiles, cells):
    """How many of the game's own models (wow.export's placement lists) stand in each chunk of the tiles x0.., y0..,
    on a cells-square grid; zeros without the export (RELIEF_EXPORT)."""
    import csv
    out = np.zeros((cells, cells), np.float32)
    export = os.environ.get("RELIEF_EXPORT")
    if not export:
        return out
    k = cells / tiles
    for j in range(tiles):
        for i in range(tiles):
            f = os.path.join(export, "maps", cont.MAP, f"adt_{x0 + i - cont.DX}_{y0 + j - cont.DY}_ModelPlacementInformation.csv")
            if not os.path.exists(f):
                continue
            for r in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
                ci = int((float(r["PositionX"]) / TILE_YD + cont.DX - x0) * k)
                cj = int((float(r["PositionZ"]) / TILE_YD + cont.DY - y0) * k)
                if 0 <= ci < cells and 0 <= cj < cells:
                    out[cj, ci] += 1
    return out


TILE_YD = 1600 / 3


REAL = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "preset.json")))["continent"].get("real", [])


def wild_mask(H, W, M, x0, y0, tiles):
    """Unplayable land of a block (tiles x0.., y0.. square), at minimap pixels; and how far into it each pixel lies
    (0 at its edge, 1 a tile or more in), for the hills. Unplayable is outside every zone of the game (their coarse
    shapes closed and rounded), not under water. Near playable land only the game's placeholder paint counts (plain
    colour), so real art at a zone's edge, a rock face say, is never cut through; and plain, flat placeholder next
    to unplayable land joins it, up to six chunks out, as the zones' coarse shapes take in strips of it."""
    import bounds
    f = playable.field(cont.ID, x0, y0, x0 + tiles, y0 + tiles, 128)
    f = look.blur(f, 3)
    grown = look.blur((f > 0.5).astype(np.float32), 10) > 0.05
    closed = look.blur(grown.astype(np.float32), 10) > 0.95
    n = tiles * 128
    land = np.isnan(W[:n, :n])
    plain = np.zeros((n // 8, n // 8), bool); flat = np.zeros_like(plain); detail_all = np.zeros((n // 8, n // 8))
    for j in range(tiles):
        for i in range(tiles):
            h = H[j * 128:j * 128 + 129, i * 128:i * 128 + 129]; m = M[j * 512:(j + 1) * 512, i * 512:(i + 1) * 512]
            # weakly textured: the game's placeholder paint scores about 2.7 here, evenly; real rock 3.3 to 4.7
            lum = m.astype(np.float32).mean(2)
            detail = np.abs(lum - look.blur(lum, 2)).reshape(16, 32, 16, 32).mean((1, 3))
            plain[j * 16:(j + 1) * 16, i * 16:(i + 1) * 16] = detail < 3.2
            detail_all[j * 16:(j + 1) * 16, i * 16:(i + 1) * 16] = detail
            c = h[:128, :128].reshape(16, 8, 16, 8)
            flat[j * 16:(j + 1) * 16, i * 16:(i + 1) * 16] = (c.max((1, 3)) - c.min((1, 3))) < 6
    grow8 = lambda a: np.repeat(np.repeat(a, 8, 0), 8, 1)
    near = look.blur(closed.astype(np.float32), 40) > 0.02                    # within about a tile of playable land
    # only the game's placeholder paint, anywhere: finished land outside the classic zones' shapes (Gilneas, Booty
    # Bay's coast, Forever's own) is the game's, never ours to grow over
    wild = ~closed & land & grow8(plain)
    chunks = wild.reshape(n // 8, 8, n // 8, 8).mean((1, 3)) > 0.5
    # Placeholder strips the zones took in: weakly textured chunks whose texture is as even as paint (real ground's
    # varies from chunk to chunk), spreading from unplayable land, up to 24 chunks (about two thirds of a tile).
    # Paint is one colour laid evenly: its chunks' mean colours barely change from one to the next, where real
    # ground's do, so a chunk is placeholder when its texture is weak and its colour matches its neighbours'.
    colour = M[:n * 4, :n * 4].astype(np.float32).reshape(n // 8, 32, n // 8, 32, 3).mean((1, 3))
    cvar = sum(look.blur((colour[..., k] - look.blur(colour[..., k], 1.0)) ** 2, 1.0) for k in range(3))
    even = (detail_all < 3.7) & (cvar < 6.0)
    for _ in range(24):
        chunks |= even & (np.roll(chunks, 1, 0) | np.roll(chunks, -1, 0) | np.roll(chunks, 1, 1) | np.roll(chunks, -1, 1))
    # The paint's edge, where the game blended it into real art, is less even: take in chunks there whose colour is
    # still the paint's own (its median), a few chunks out.
    if chunks.any():
        paint = np.median(colour[chunks & even], 0) if (chunks & even).any() else np.median(colour[chunks], 0)
        like = np.sqrt(((colour - paint) ** 2).sum(-1)) < 14
        for _ in range(4):
            chunks |= like & (np.roll(chunks, 1, 0) | np.roll(chunks, -1, 0) | np.roll(chunks, 1, 1) | np.roll(chunks, -1, 1))
    # Small islands of it inside playable land are a meadow, not unplayable land: dropped.
    chunks = _drop_small(chunks, 48)
    # Land the game peopled with its own models (trees, rocks, houses) is finished, however plain its paint looks:
    # Hillsbrad's and Tirisfal's meadows hold about twelve models to every 66 yards, the placeholder about 0.3.
    peopled = look.blur(_models(x0, y0, tiles, n // 8), 2) > 0.6
    cells = (wild | grow8(chunks)) & land & ~grow8(peopled)
    px = np.asarray(Image.fromarray(cells.astype(np.uint8) * 255).resize((n * 4, n * 4), Image.BILINEAR)).astype(np.float32) / 255
    mask = look.blur(px, 16) > 0.5
    # (ground that is the game's however even it is, by hand: preset.json's "real", grid tiles. Tanaris' dunes are as smooth
    # as placeholder paint, and hills had been grown over them, note 71)
    for r in REAL:
        if r["continent"] == cont.ID:
            (ax, ay, bx, by), k = r["box"], n * 4 / tiles
            mask[max(0, int((ay - y0) * k)):max(0, int((by - y0) * k)), max(0, int((ax - x0) * k)):max(0, int((bx - x0) * k))] = False
    inside = np.clip(look.blur(mask.astype(np.float32), 160) * 2 - 1, 0, 1)   # 0 at the edge, 1 deep inside
    return mask, inside

def wild_tile(x, y):
    """A tile drawn with unplayable land as our own mountains (synth.WILD, paint_unified)."""
    if tilesrc.any_tile((x, y)) is None: return None
    H, W, K, M = tilesrc.block(x - 1, y - 1, 3)
    off = 256
    mask, _ = wild_mask(H, W, M, x - 2, y - 2, 5)
    if mask.any():
        cells = np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).resize((H.shape[1] - 1, H.shape[0] - 1), Image.BOX)) > 127
        cells = np.pad(cells, ((0, 1), (0, 1)), mode="edge")
        origin = (x - 2, y - 2)
        H = synth.grow(H, cells, origin, synth.WILD)
        M = synth.paint_unified(M, H, mask, dict(synth.WILD, origin=origin))
    a, z = off - MARGIN, off + 128 + MARGIN
    around = look.blur(look.blur(H[:-1, :-1].astype(np.float64), 0.5), P["lean_base"] / 4)[a:z, a:z]
    rgb, al = look3.paint(H[a:z + 1, a:z + 1], W[a:z, a:z], K[a:z, a:z], M[a * 4:z * 4, a * 4:z * 4], dict(P, lean_around=around))
    return Image.fromarray(np.dstack([rgb, al]), "RGBA").crop((MARGIN * 4, MARGIN * 4, MARGIN * 4 + 512, MARGIN * 4 + 512))

def calm(H, mask_px, inside, origin, amp, hills):
    """The middle path's relief for unplayable land: the game's own heights kept, a gentle roll on all of it, and in
    big flat placeholder plains rolling hills, stronger the further in from the edge, so a plain isn't empty."""
    n = H.shape[0]
    gy, gx = np.mgrid[0:n, 0:n]
    wx, wy = origin[0] + gx / 128, origin[1] + gy / 128
    small = lambda a: np.pad(np.asarray(Image.fromarray(a.astype(np.float32), "F").resize((n - 1, n - 1), Image.BOX)), ((0, 1), (0, 1)), mode="edge")
    soft = look.blur(small(mask_px.astype(np.float32)), 4)
    deep = small(inside)
    flat = 1 - look.smooth(np.hypot(*np.gradient(look.blur(H.astype(np.float64), 3))), 0.15, 1.0)
    roll = synth.rolling(wx * 3.2, wy * 3.2, 5, 91) * amp
    hill = (synth.rolling(wx * 1.4, wy * 1.4, 5, 93) * 0.6 + (synth.ridged(wx * 1.8, wy * 1.8, 4, 95) - 0.45) * 0.8) * hills
    # The plains' own thin walls (the giant letters the game's builders left there) are no landform: in mostly flat
    # ground the heights are smoothed out before the hills go on.
    plainness = look.smooth(look.blur(flat, 8), 0.5, 0.8)
    base = H + soft * plainness * (look.blur(H.astype(np.float64), 10) - H)
    return (base + soft * (roll * (0.35 + 0.65 * flat) + hill * plainness * deep)).astype(np.float32)

def calm_tile(x, y, amp=10, hills=120):
    """A tile with unplayable land drawn the middle way: real heights, a gentle roll, our own calm colour."""
    if tilesrc.any_tile((x, y)) is None: return None
    H, W, K, M = tilesrc.block(x - 1, y - 1, 3)
    off = 256
    mask, inside = wild_mask(H, W, M, x - 2, y - 2, 5)
    if mask.any():
        origin = (x - 2, y - 2)
        H = calm(H, mask, inside, origin, amp, hills)
        M = synth.paint_unified(M, H, mask, dict(synth.WILD, origin=origin, inside=inside))
    a, z = off - MARGIN, off + 128 + MARGIN
    around = look.blur(look.blur(H[:-1, :-1].astype(np.float64), 0.5), P["lean_base"] / 4)[a:z, a:z]
    rgb, al = look3.paint(H[a:z + 1, a:z + 1], W[a:z, a:z], K[a:z, a:z], M[a * 4:z * 4, a * 4:z * 4], dict(P, lean_around=around))
    return Image.fromarray(np.dstack([rgb, al]), "RGBA").crop((MARGIN * 4, MARGIN * 4, MARGIN * 4 + 512, MARGIN * 4 + 512))

def tile(x, y):
    if tilesrc.any_tile((x, y)) is None: return None
    H, W, K, M = tilesrc.block(x, y, 1)
    a4, z4 = (128 - MARGIN) * 4, (256 + MARGIN) * 4
    mask = quilt.placeholder_mask(H, W, M)
    off = 128                                                 # where the tile starts in the block, in height cells
    if mask[a4:z4, a4:z4].any():
        H, W, K, M = tilesrc.block(x - 1, y - 1, 3)           # two tiles round it
        off = 256
        mask = quilt.placeholder_mask(H, W, M)
        cells = np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).resize((H.shape[1] - 1, H.shape[0] - 1), Image.BOX)) > 127
        cells = np.pad(cells, ((0, 1), (0, 1)), mode="edge")
        origin = (x - 2, y - 2)
        H = synth.grow(H, cells, origin, synth.P)
        b4, e4 = (off - MARGIN) * 4, (off + 128 + MARGIN) * 4
        M = synth.paint(M, H, mask, dict(synth.P, only=(b4, e4, b4, e4), origin=origin))
    a, z = off - MARGIN, off + 128 + MARGIN
    # the lean's surrounding land, measured on the whole block (look3 measures it in pixels, 4 to a height cell)
    import look
    around = look.blur(look.blur(H[:-1, :-1].astype(np.float64), 0.5), P["lean_base"] / 4)[a:z, a:z]
    rgb, al = look3.paint(H[a:z + 1, a:z + 1], W[a:z, a:z], K[a:z, a:z], M[a * 4:z * 4, a * 4:z * 4], dict(P, lean_around=around))
    im = Image.fromarray(np.dstack([rgb, al]), "RGBA").crop((MARGIN * 4, MARGIN * 4, MARGIN * 4 + 512, MARGIN * 4 + 512))
    return im
