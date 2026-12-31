"""The fog of war's paper for Smooth Map (#373): the website's sepia print cut into one piece for each part of the map the
game uncovers by itself (an overlay of a zone's map, a zone with none, Zephras Isle), packed on sheets: Fog/ and Fog.lua.

  python scripts/fog.py PIECES PRINTS [ADDON]

PIECES is a folder of the website's fog.py run with FOG_PIECES=1: its fog.webp (on the leaning picture, 32 samples a game
tile, from the picture's corner: each spot's piece in its red and the low bits of its green) and fog-pieces.json (each
piece's key). PRINTS is the folder with the website's parchfx.py prints, print-west.webp and print-east.webp (PRINTS below
says where each lies). ADDON is the built Smooth Map Assets folder, by default this one's.

A piece is the print where its part lies, its edge soft and a pixel or two wider than the part, so that two pieces side
by side overlap: the same print under both, they show no seam. Clear over the open sea, as the print is. Smooth Map shows
the pieces of what the character has not uncovered and fades each away as they do.

The table:
  SmoothMapAssets.fog = { size = SHEET, px = picture units a sheet pixel, keys = { [n] = { map = uiMapID, file = the
  overlay's first FileDataID } or { map = uiMapID } (a zone without overlays) or { isle = continent } },
  cell = CELL, cells = { [row] = "key:col;key:col;...": by rows of CELL picture units from the top, runs of a part (0 for
  none) up to a column }, near = { [key] = "key,key,...": the parts it borders }, pieces = { "key,sheet,u,v,w,h,x,y", ... } } with u, v, w, h in
  sheet pixels and x, y the piece's corner in picture units."""
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from blp import dxt5, halve, HEADER, DXT
import struct
from build import ADDON, BUILD, replace, slow_down

PRINTS = [("print-west.webp", 24, 8, 60), ("print-east.webp", 70, 12, 90)]     # each print's left, top and right, in game tiles
UNITS = 512                         # picture units a game tile
SAMPLES = 32                        # the pieces' map's samples a game tile
SHEET = 2048
CELL = 128                          # picture units a cell of the table's `cells` (a quarter of a game tile)
GAP = 6                             # pixels between pieces on a sheet (their mipmaps blur into the gap, not each other)
SOFT = 2.5                          # pixels of the edge's softness (and what smooths the parts' steps away: 4 pixels a sample)
RAGGED = (5., 14., 1.8, 4.)         # how far the edge wanders broadly, the size of that, how far finely, its size (pixels)
BAND = 12                           # game tiles: pieces are packed band by band from the north, west to east in each, so that
                                    # a view needs few sheets (the tallest first in each, as shelves pack best)


def blur(a, r):
    """Gaussian blur by FFT (wrap-around at the edges: callers pad)."""
    h, w = a.shape
    fy, fx = np.fft.fftfreq(h)[:, None], np.fft.fftfreq(w)[None, :]
    g = np.exp(-2 * (np.pi * r) ** 2 * (fx * fx + fy * fy))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g)).astype(np.float32)


def encode5(image):
    """An H x W x 4 picture of bytes as a BLP2 file: DXT5, with mipmaps (the pieces are drawn small from far off)."""
    h, w = image.shape[:2]
    levels = []
    f = image.astype(np.float32)
    while True:
        lv = np.rint(f).astype(np.uint8)
        if lv.shape[0] < 4 or lv.shape[1] < 4:          # (a DXT block is 4 by 4: the smallest levels repeat their pixels)
            lv = np.tile(lv, (max(1, 4 // lv.shape[0]), max(1, 4 // lv.shape[1]), 1))[:max(4, lv.shape[0]), :max(4, lv.shape[1])]
        levels.append(dxt5(lv))
        if f.shape[:2] == (1, 1) or len(levels) == 16:
            break
        # (the cover by the most of each four, not their mean: else at each smaller size the edges thinned, and two pieces
        # side by side showed the land between them from far off)
        a = f[..., 3]
        f = halve(f)
        if a.shape[0] > 1 and a.shape[1] > 1:
            f[..., 3] = np.maximum.reduce([a[0::2, 0::2], a[1::2, 0::2], a[0::2, 1::2], a[1::2, 1::2]])
    offsets, sizes, at = [0] * 16, [0] * 16, HEADER
    for i, level in enumerate(levels):
        offsets[i], sizes[i] = at, len(level)
        at += len(level)
    head = b"BLP2" + struct.pack("<I4B2I16I16I", 1, DXT, 8, 7, 1, w, h, *offsets, *sizes)
    return head + bytes(HEADER - len(head)) + b"".join(levels)


def noise(shape, size, seed):
    """Smooth noise of about one, at size pixels."""
    rng = np.random.RandomState(seed)
    n = blur(rng.standard_normal(shape).astype(np.float32), size)
    return n / (n.std() + 1e-6)


def sample(a, yy, xx):
    """a read between its pixels, straight between them."""
    h, w = a.shape
    y0, x0 = np.clip(np.floor(yy).astype(int), 0, h - 2), np.clip(np.floor(xx).astype(int), 0, w - 2)
    fy, fx = np.clip(yy - y0, 0, 1), np.clip(xx - x0, 0, 1)
    return (a[y0, x0] * (1 - fx) + a[y0, x0 + 1] * fx) * (1 - fy) + (a[y0 + 1, x0] * (1 - fx) + a[y0 + 1, x0 + 1] * fx) * fy


def cut(labels, prints):
    """Every piece: (key, picture x, picture y, RGBA array). Its edge is the parts' own, smoothed, then made to wander by a
    noise fixed to the land: as torn paper, and the same for the two pieces either side of it."""
    out = []
    for n_, (name, gx, gy, right) in enumerate(PRINTS):
        im = np.asarray(Image.open(prints / name).convert("RGBA"))
        H, W = im.shape[:2]
        per = W // (right - gx)                     # print pixels a game tile (128: level 6)
        k = per // SAMPLES
        # the labels under this print, at its size
        s0x, s0y = gx * SAMPLES, gy * SAMPLES
        sub = labels[s0y:s0y + H // k + 1, s0x:s0x + W // k + 1]
        up = np.repeat(np.repeat(sub, k, 0), k, 1)[:H, :W]
        if up.shape != (H, W):
            pad = np.full((H, W), -1, np.int32); pad[:up.shape[0], :up.shape[1]] = up; up = pad
        land = im[..., 3].astype(np.float32) / 255
        big, bigs, fine, fines = RAGGED
        wy = noise((H, W), bigs, 10 + n_) * big + noise((H, W), fines, 20 + n_) * fine
        wx = noise((H, W), bigs, 30 + n_) * big + noise((H, W), fines, 40 + n_) * fine
        for key in np.unique(up):
            if key < 0:
                continue
            ys, xs = np.nonzero(up == key)
            m = int(SOFT * 4 + big * 3 + fine * 3) + 2
            y0, y1, x0, x1 = max(ys.min() - m, 0), min(ys.max() + m + 1, H), max(xs.min() - m, 0), min(xs.max() + m + 1, W)
            mask = (up[y0:y1, x0:x1] == key).astype(np.float32)
            P = 8
            padded = np.pad(mask, P)
            soft = blur(padded, SOFT)[P:-P, P:-P]
            yy, xx = np.mgrid[0:y1 - y0, 0:x1 - x0].astype(np.float32)
            soft = sample(soft, yy + wy[y0:y1, x0:x1], xx + wx[y0:y1, x0:x1])
            # (whole up to its edge, fading only past it: the overlap, where its neighbour is whole too. Fading across the
            # edge, each was half there and the land showed through between them)
            alpha = np.clip(soft * 2, 0, 1) * land[y0:y1, x0:x1]
            if alpha.max() < .05:
                continue
            # (cropped to where there is paper: the margin is only room for the edge to wander)
            ys_, xs_ = np.nonzero(alpha > 1 / 255)
            cy0, cy1, cx0, cx1 = ys_.min(), ys_.max() + 1, xs_.min(), xs_.max() + 1
            alpha = alpha[cy0:cy1, cx0:cx1]
            y0, y1, x0, x1 = y0 + cy0, y0 + cy1, x0 + cx0, x0 + cx1
            rgba = im[y0:y1, x0:x1].copy()
            rgba[..., 3] = np.rint(alpha * 255).astype(np.uint8)
            out.append((int(key), (gx * per + x0) * UNITS / per, (gy * per + y0) * UNITS / per, rgba, UNITS / per))
        print(f"{name}: {len(out)} pieces so far")
    return out


def pack(pieces):
    """Shelves on sheets, by place (BAND): [(sheet, u, v)] for each piece, in its order, and the number of sheets."""
    order = sorted(range(len(pieces)), key=lambda i: (pieces[i][1] > 64 * UNITS, int(pieces[i][2] / UNITS // BAND), -pieces[i][3].shape[0]))
    place = [None] * len(pieces)
    sheet, x, y, shelf = 0, GAP, GAP, 0
    for i in order:
        h, w = pieces[i][3].shape[:2]
        assert w + 2 * GAP <= SHEET and h + 2 * GAP <= SHEET, f"a piece too large for a sheet: {w} x {h}"
        if x + w + GAP > SHEET:
            x, y, shelf = GAP, y + shelf + GAP, 0
        if y + h + GAP > SHEET:
            sheet, x, y, shelf = sheet + 1, GAP, GAP, 0
        place[i] = (sheet, x, y)
        x += w + GAP; shelf = max(shelf, h)
    return place, sheet + 1


def main():
    slow_down()
    folder, prints = Path(sys.argv[1]), Path(sys.argv[2])
    addon = Path(sys.argv[3]) if len(sys.argv) > 3 else ADDON
    f = np.asarray(Image.open(folder / "fog.webp")).astype(np.int32)
    labels = np.where((f[..., 1] >> 2) > 0, f[..., 0] + (f[..., 1] & 3) * 256, -1)
    labels = np.where(labels >= 1023, -1, labels)
    keys = json.loads((folder / "fog-pieces.json").read_text())["keys"]
    pieces = cut(labels, prints)
    # which parts border each other (a sample apart): where a piece's neighbour is uncovered, its charred edge shows
    near = {}
    for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
        if dx < 0:
            a = labels[dy:, :labels.shape[1] + dx]; b = labels[:labels.shape[0] - dy, -dx:]
        else:
            a = labels[dy:, dx:]; b = labels[:labels.shape[0] - dy, :labels.shape[1] - dx]
        edge = (a != b) & (a >= 0) & (b >= 0)
        for u, v in set(zip(a[edge].tolist(), b[edge].tolist())):
            near.setdefault(u, set()).add(v); near.setdefault(v, set()).add(u)
    place, sheets = pack(pieces)
    out = addon / "Fog"; out.mkdir(parents=True, exist_ok=True)
    for n in range(sheets):
        img = np.zeros((SHEET, SHEET, 4), np.uint8)
        for (key, x, y, rgba, per), (s, u, v) in zip(pieces, place):
            if s == n:
                h, w = rgba.shape[:2]
                img[v:v + h, u:u + w] = rgba
                # (the gap round it takes its edge's colour, cleared: so its mipmaps darken nothing)
                img[max(v - GAP, 0):v, u:u + w, :3] = rgba[:1, :, :3]
                img[v + h:v + h + GAP, u:u + w, :3] = rgba[-1:, :, :3]
                # (its sides once those are laid, over their height too, so that the corners have it)
                img[max(v - GAP, 0):v + h + GAP, max(u - GAP, 0):u, :3] = img[max(v - GAP, 0):v + h + GAP, u:u + 1, :3]
                img[max(v - GAP, 0):v + h + GAP, u + w:u + w + GAP, :3] = img[max(v - GAP, 0):v + h + GAP, u + w - 1:u + w, :3]
        new = BUILD / f"fog{n + 1}.blp"
        new.parent.mkdir(parents=True, exist_ok=True)
        new.write_bytes(encode5(img))
        Image.fromarray(img).save(BUILD / f"fog{n + 1}.png")          # (to look at)
        replace(new, out / f"{n + 1}.blp")
        print(f"sheet {n + 1}: {sum(1 for p in place if p[0] == n)} pieces")
    for old in out.glob("*.blp"):                  # (sheets of an earlier run that had more)
        if old.stem.isdigit() and int(old.stem) > sheets:
            old.unlink()
    per = pieces[0][4] if pieces else 4
    lines = ["-- Generated by scripts/fog.py: do not edit, and do not commit. Its header has the form.",
             "SmoothMapAssets.fog = {", f"    size = {SHEET}, px = {per:g}, sheets = {sheets},", "    keys = {"]
    for k in keys:
        lines.append("        { " + ", ".join(f"{a} = {b}" for a, b in k.items()) + " },")
    # whose each spot is, four cells a game tile (CELL picture units), for what is drawn over the paper and must not show on
    # land under it: each row runs of a part's number (0: none) and the column each goes up to
    step = CELL // (UNITS // SAMPLES)
    grid = labels[step // 2::step, step // 2::step].copy()
    # (the parts reach a game tile out to sea from their coasts, but the print is clear there: with no paper, nothing is under it)
    paper = np.zeros(grid.shape, bool)
    for name, gx, gy, right in PRINTS:
        a = np.asarray(Image.open(prints / name).convert("RGBA"))[..., 3].astype(np.float32) / 255
        k = a.shape[1] // (right - gx) * CELL // UNITS          # print pixels a cell
        h, w = a.shape[0] // k, a.shape[1] // k
        y, x = gy * UNITS // CELL, gx * UNITS // CELL
        part = a[:h * k, :w * k].reshape(h, k, w, k).mean((1, 3)) >= .2
        h, w = min(h, grid.shape[0] - y), min(w, grid.shape[1] - x)
        paper[y:y + h, x:x + w] |= part[:h, :w]
    grid[~paper] = -1
    lines += ["    },", f"    cell = {CELL},", "    cells = {"]
    for row in range(grid.shape[0]):
        runs, line = [], grid[row]
        start = 0
        for col in range(1, len(line) + 1):
            if col == len(line) or line[col] != line[start]:
                runs.append(f"{int(line[start]) + 1}:{col}")
                start = col
        if runs != [f"0:{len(line)}"]:
            lines.append(f'        [{row}] = "{";".join(runs)}",')
    lines += ["    },", "    near = {"]
    for k in sorted(near):
        lines.append(f'        [{k + 1}] = "{",".join(str(v + 1) for v in sorted(near[k]))}",')
    lines += ["    },", "    pieces = {"]
    for (key, x, y, rgba, _), (s, u, v) in zip(pieces, place):
        h, w = rgba.shape[:2]
        lines.append(f'        "{key + 1},{s + 1},{u},{v},{w},{h},{x:g},{y:g}",')
    lines += ["    },", "}", ""]
    new = BUILD / "Fog.lua"
    new.write_text("\n".join(lines), encoding="utf-8", newline="\n")
    replace(new, addon / "Fog.lua")
    print(f"{len(pieces)} pieces of {len(keys)} keys on {sheets} sheets")


if __name__ == "__main__":
    main()
