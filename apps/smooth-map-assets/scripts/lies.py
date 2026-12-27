"""Where there is anything on Smooth Map's see-through pictures, so that the addon paints only there: Lies.lua.

  python scripts/lies.py

A picture laid over the map costs the graphics card its whole square, also where nothing of it shows, and most of these are
mostly empty: a brook had the window painted four times. Read from the finished pictures (run it last, after build.py and
living.py), so what counts as empty is what the game itself would draw nothing of, and the map looks the same to the pixel.

  water, lava, fel  the masks of those, by square     night  the lamps' light, by square, the open cities' too
  slopes, mist  their masks, which are one each over the whole picture, in blocks of BLOCK picture units

Each is a string of boxes, four letters a box: left, top, right, bottom in PARTS of the square, "0" and up. The boxes of a
square never overlap, or what is under both would be drawn twice. As few as pays: one more texture costs something too, so
two become one where that paints little more (EXTRA parts)."""
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build import ADDON, BUILD, GUTTER, HEIGHT, INNER, WIDTH, WORKERS, replace, slow_down

PARTS = 32                          # of a square, each way
BLOCK = 4096                        # picture units: a block of the slopes and the mist
EXTRA = {"water": 12, "lava": 20, "fel": 20, "night": 80, "slopes": 40, "mist": 20}
OVERALL = {"slopes": ("east", "west", "north", "steep"), "mist": ("thick", "thin")}


def boxes(there, extra):
    """The parts there are as boxes that don't overlap: the runs of each row, joined downwards, then any two into one where
    the box round both paints at most `extra` parts more and holds no piece of another."""
    out, above = [], {}
    for y, row in enumerate(there):
        edges = np.flatnonzero(np.diff(np.concatenate(([0], row.astype(np.int8), [0]))))
        runs = {}
        for x1, x2 in zip(edges[::2].tolist(), edges[1::2].tolist()):
            box = above.get((x1, x2))
            if box: box[3] = y + 1
            else: out.append(box := [x1, y, x2, y + 1])
            runs[x1, x2] = box
        above = runs
    a = np.array(out, np.int32).reshape(-1, 4)
    while len(a) > 1:
        lo, hi = np.minimum(a[:, None, :2], a[None, :, :2]), np.maximum(a[:, None, 2:], a[None, :, 2:])
        size = (a[:, 2] - a[:, 0]) * (a[:, 3] - a[:, 1])
        more = (hi - lo).prod(2) - size[:, None] - size[None]
        more[np.tril_indices(len(a))] = 1 << 20
        done = False
        for n in np.argsort(more, None)[:60]:
            i, j = divmod(int(n), len(a))
            if more[i, j] > extra + 10 * extra: break
            l, t, r, b = *lo[i, j], *hi[i, j]
            touch = (a[:, 0] < r) & (a[:, 2] > l) & (a[:, 1] < b) & (a[:, 3] > t)
            within = (a[:, 0] >= l) & (a[:, 2] <= r) & (a[:, 1] >= t) & (a[:, 3] <= b)
            if (touch & ~within).any(): continue
            # (the others within go too: as many textures fewer, and their parts were painted already)
            if (r - l) * (b - t) - size[within].sum() > extra * (within.sum() - 1): continue
            a = np.vstack([a[~within], [[l, t, r, b]]])
            done = True
            break
        if not done: break
    return a


def lies(alpha, at, extra):
    """at: where the square's parts begin in the picture's pixels. A pixel more each way: the card mixes neighbours."""
    n = len(at) - 1
    most = np.zeros((n, n), bool)
    for y in range(n):
        band = alpha[max(0, int(at[y][1]) - 1):int(np.ceil(at[y + 1][1])) + 1].max(0, initial=0)
        for x in range(n):
            most[y, x] = band[max(0, int(at[x][0]) - 1):int(np.ceil(at[x + 1][0])) + 1].max(initial=0) > 0
    return "".join(chr(48 + v) for v in boxes(most, extra).ravel()), int(most.sum())


INSIDE = [(GUTTER + INNER * k / PARTS,) * 2 for k in range(PARTS + 1)]


def one(job):
    kind, key, path = job
    im = np.asarray(Image.open(path).convert("RGBA"))
    return kind, key, *lies(im[..., :3].max(2) if kind == "night" else im[..., 3], INSIDE, EXTRA[kind])


def overall(job):
    kind, name = job
    alpha = np.asarray(Image.open(ADDON / "Living" / kind / f"{name}.blp").convert("RGBA"))[..., 3]
    h, w = alpha.shape
    out = {}
    for row in range(-(-HEIGHT // BLOCK)):
        for col in range(-(-WIDTH // BLOCK)):
            at = [((col + k / PARTS) * BLOCK / WIDTH * w, (row + k / PARTS) * BLOCK / HEIGHT * h) for k in range(PARTS + 1)]
            text, _ = lies(alpha, at, EXTRA[kind])
            if text: out[f"{col}_{row}"] = text
    return kind, name, out


def main():
    slow_down()
    living = ADDON / "Living"
    jobs = []
    for kind in ("water", "lava", "fel"):
        for path in sorted((living / kind).glob("*/*.blp")):
            jobs.append((kind, f"{path.parent.name}_{path.stem}", path))
    for path in sorted((living / "night").rglob("*.blp")):
        jobs.append(("night", "_".join(path.relative_to(living / "night").with_suffix("").parts), path))
    found = {kind: {} for kind in ("water", "lava", "fel", "night")}
    with ProcessPoolExecutor(WORKERS, initializer=slow_down) as pool:
        whole = pool.map(overall, [(kind, name) for kind, names in OVERALL.items() for name in names])
        for kind, key, text, parts in pool.map(one, jobs, chunksize=8):
            found[kind][key] = text
        whole = list(whole)
    lines = ["-- Generated by scripts/lies.py: do not edit, and do not commit. Its header has the form.",
             "SmoothMapAssets.lies = {", f"    parts = {PARTS}, block = {BLOCK},"]
    for kind in found:
        lines += [f"    {kind} = {{"] + [f'        ["{key}"] = "{text}",' for key, text in found[kind].items()] + ["    },"]
        print(f"{kind}: {len(found[kind])} squares, {sum(map(len, found[kind].values())) // 4} boxes")
    for kind in OVERALL:
        lines.append(f"    {kind} = {{")
        for name, blocks in ((n, b) for k, n, b in whole if k == kind):
            lines += [f"        {name} = {{"] + [f'            ["{key}"] = "{text}",' for key, text in blocks.items()] + ["        },"]
            print(f"{name}: {len(blocks)} blocks, {sum(map(len, blocks.values())) // 4} boxes")
        lines.append("    },")
    new = BUILD / "Lies.lua"
    new.write_text("\n".join(lines + ["}", ""]), encoding="utf-8", newline="\n")
    replace(new, ADDON / "Lies.lua")


if __name__ == "__main__":
    main()
