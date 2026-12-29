"""The bridges, piers and floating islands that stand well over the land, or over nothing: SmoothMap/DeckHeights.lua.

  python scripts/decks.py <wow.export folder> <Smooth Map Assets' Data.lua>          (half a minute)

The assets' heights are the land's and the water's alone. By them whoever stood on Zephras Isle's docks was drawn at the foot of
its cliffs, four hundred yards under them, and on the rope bridges of Thousand Needles at the bottom of the canyon.

A place counts where a floor that can be walked to from the land lies more than OVER yards above it. Of a bridge or a pier it is
its own lowest floor (the higher ones are the roofs of its gates), whatever lies under it; of an island, its ground. Houses are
left out: of the ones on the land the game doesn't say on which floor one is."""
import collections
import glob
import math
import os
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "web" / "scripts" / "relief"))
from floors import triangles                    # noqa: E402
from lights import HALF, rows, turned           # noqa: E402

TILE, CELLS = 1600 / 3, 128                     # a cell is 4.17 yards
OVER = 3
HOLE = 4                                        # cells
FOLDERS = {0: "azeroth", 1: "kalimdor", 2991: "2991"}
# Bridges and piers by their models' names (Gilneas can't be gone to), and Zephras Isle's, which have numbers only: its piers
# and the roads to them, its two stone bridges, and the terrace round its great hall.
BRIDGE = re.compile(r"^(?!gilneas|worgen).*(bridge(?!brick)|dock(?!spylon|sbeam|splank)|boardwalk|thandolspan|elevator|dwarvendam)", re.I)
ISLE = re.compile(r"^(20779|20780|20781|20782|19199|19200|21029)_")
# What floats beside the isle, under its piers.
ISLANDS = re.compile(r"^(20544|20545|20546)_")
OUT = HERE.parent / "SmoothMap" / "DeckHeights.lua"
DIGITS = np.zeros(256, int)
DIGITS[[c for c in range(32, 127) if c not in (34, 92)]] = range(93)


def lands(data):
    """{map: its land's (or water's) height in every cell}, from the assets' own table (Relief.lua has its form)."""
    out, tiles = {}, {}
    text = Path(data).read_text(encoding="latin-1")
    step, lowest = float(re.search(r"step = ([\d.]+)", text)[1]), float(re.search(r"lowest = (-?[\d.]+)", text)[1])
    for line in text.splitlines():
        if m := re.match(r"\s+\[(\d+)\] = \{ dx = -?\d+, dy = -?\d+, sea = (-?\d+)", line):
            tiles = out[int(m[1])] = {"sea": float(m[2])}
        elif m := re.match(r'\s+\["(-?\d+)_(-?\d+)"\] = "(.*)"', line):
            d = DIGITS[np.frombuffer(m[3].encode("latin-1"), np.uint8)]
            tiles[int(m[1]), int(m[2])] = (lowest + step * (d[::2] * 93 + d[1::2])).reshape(33, 33)
    at = (np.arange(CELLS) + .5) / CELLS * 32
    i = at.astype(int)
    f = at - i
    for m, tiles in out.items():
        up = np.full((64 * CELLS, 64 * CELLS), tiles.pop("sea"), np.float32)
        for (c, r), s in tiles.items():
            a = s[i] * (1 - f)[:, None] + s[i + 1] * f[:, None]
            up[r * CELLS:(r + 1) * CELLS, c * CELLS:(c + 1) * CELLS] = a[:, i] * (1 - f) + a[:, i + 1] * f
        out[m] = up
    return out


def placed(export, m):
    """{a model: [(its turn and size, its place)]} of all that is wanted, and the roads and houses that lead onto it."""
    by, seen = collections.defaultdict(list), set()
    for path in glob.glob(f"{export}/maps/{FOLDERS[m]}/adt_*_ModelPlacementInformation.csv"):
        for r in rows(path):
            key, name = (r["Type"], r["ModelId"]), r["ModelFile"].replace("\\", "/")
            if key in seen or r["Type"] != "wmo" and not BRIDGE.search(os.path.basename(name)):
                continue
            seen.add(key)
            turn = HALF @ turned(math.radians(float(r["RotationZ"])), math.radians(float(r["RotationX"])), math.radians(90 + float(r["RotationY"])))
            by[os.path.normpath(os.path.join(os.path.dirname(path), name))].append(
                (turn * float(r["ScaleFactor"] or 1), np.array([float(r["PositionX"]), -float(r["PositionZ"]), float(r["PositionY"])])))
    return by


def floors_of(job):
    """The cells (row, column) and heights of a model's floors, everywhere it stands."""
    path, places = job
    T = triangles(path) if os.path.exists(path) else np.zeros((0, 3, 3))
    out = [np.zeros((0, 3), np.int32)]
    for M, at in places if len(T) else ():
        q = T @ M.T + at
        c, r, z = q[..., 0] / TILE * CELLS, -q[..., 1] / TILE * CELLS, q[..., 2]
        # each triangle by points laid over it, as many as its size asks for
        n = np.clip(np.ceil(np.maximum(np.ptp(c, 1), np.ptp(r, 1)) * 2).astype(int) + 1, 2, 400)
        for k in np.unique(n):
            a, b = np.meshgrid((np.arange(k) + .33) / k, (np.arange(k) + .33) / k)
            a, b = a[a + b < 1][None], b[a + b < 1][None]
            which = np.flatnonzero(n == k)
            many = max(1, 3000000 // a.size)
            for s in range(0, len(which), many):
                i = which[s:s + many]
                pc, pr, pz = (w[i, :1] * (1 - a - b) + w[i, 1:2] * a + w[i, 2:] * b for w in (c, r, z))
                out.append(np.unique(np.stack([np.floor(pr).ravel(), np.floor(pc).ravel(), np.round(pz).ravel()], 1).astype(np.int32), axis=0))
    return os.path.basename(path), np.unique(np.concatenate(out), axis=0)


def decks(found, land):
    """{(row, column): height}: see above."""
    kinds = [np.full(len(q), 2 if BRIDGE.search(n) or ISLE.search(n) else 1 if ISLANDS.search(n) else 0) for n, q in found]
    q, kind = np.concatenate([q for _, q in found]), np.concatenate(kinds)
    ok = ((q[:, :2] >= 0) & (q[:, :2] < 64 * CELLS)).all(1)
    q, kind = q[ok], kind[ok]
    off = q[:, 2] - land[q[:, 0], q[:, 1]]
    ok = off > -4
    q, kind, off = q[ok], kind[ok], off[ok]
    at = collections.defaultdict(list)
    cells, z = [tuple(v) for v in q[:, :2].tolist()], q[:, 2].tolist()
    for i, c in enumerate(cells):
        at[c].append(i)
    # Walked to from the land, step by step: stairs rise as much as the cells are wide.
    todo = collections.deque(np.flatnonzero(np.abs(off) < 3).tolist())
    seen = np.zeros(len(q), bool)
    seen[list(todo)] = True
    while todo:
        i = todo.popleft()
        r, c = cells[i]
        for v in (-1, 0, 1):
            for u in (-1, 0, 1):
                for j in at.get((r + v, c + u), ()):
                    if not seen[j] and abs(z[j] - z[i]) <= 4:
                        seen[j] = True
                        todo.append(j)
    out = {}
    for c, floors in at.items():
        for wanted in (2, 1):
            of = [i for i in floors if seen[i] and kind[i] == wanted]
            low = min(of, key=lambda i: z[i]) if of else None
            if of and off[low] > OVER:
                out[c] = z[low]
            if of:
                break
    # A small hole is a gap between planks, or two halves that meet (Thandol Span's do in the middle).
    for r, c in list(out):
        for v, u in ((0, 1), (1, 0)):
            wide = next((k for k in range(1, HOLE + 2) if (r + v * k, c + u * k) in out), None)
            if wide and wide > 1 and abs(out[r + v * wide, c + u * wide] - out[r, c]) < 8:
                for k in range(1, wide):
                    z = round(out[r, c] + (out[r + v * wide, c + u * wide] - out[r, c]) * k / wide)
                    if z - land[r + v * k, c + u * k] > OVER:
                        out[r + v * k, c + u * k] = z
    return out


def main():
    export, data = sys.argv[1:3]
    lines = ["local _, ns = ...", "", "-- Generated by scripts/decks.py: do not edit. Decks.lua has the form.", "ns.DECKS = {"]
    land = lands(data)
    for m in FOLDERS:
        jobs = sorted(placed(export, m).items(), key=lambda j: -os.path.getsize(j[0]) if os.path.exists(j[0]) else 0)
        with ProcessPoolExecutor(6) as pool:
            found = list(pool.map(floors_of, jobs, chunksize=1))
        out = decks(found, land[m])
        lines.append(f"    [{m}] = {{")
        by = collections.defaultdict(list)
        for (r, c), z in sorted(out.items()):
            runs = by[r]
            if runs and runs[-1][0] + len(runs[-1][1]) == c:
                runs[-1][1].append(z)
            else:
                runs.append((c, [z]))
        for r, runs in sorted(by.items()):
            lines.append(f'        [{r}] = "' + ";".join(f"{c}:" + ",".join(map(str, zs)) for c, zs in runs) + '",')
        lines.append("    },")
        print(m, len(out), "cells", flush=True)
    OUT.write_text("\n".join(lines + ["}", ""]), encoding="utf-8", newline="\n")
    print(OUT.name, round(OUT.stat().st_size / 1000), "kB")


if __name__ == "__main__":
    main()
