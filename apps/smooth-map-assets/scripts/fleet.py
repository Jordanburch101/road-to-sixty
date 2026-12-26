"""The boats' and zeppelins' courses for Smooth Map, on the picture: build/fleet.json, which living.py puts in its table.

  python scripts/fleet.py <live folder> <TaxiPathNode.csv> [preview.png]

The game has a path for each (TaxiPathNode, https://wago.tools/db2/TaxiPathNode/csv?build=<build>), round trip, with the
stops at its piers. But it only has the ends of a crossing: out at sea a boat jumps to the other continent. In between, one
is found here: a boat's keeps to the open water, off the coasts, Zephras Isle's fog and the Maelstrom; a zeppelin's goes
straight, but round the Maelstrom's storm. <live folder> is living.py's, for where the water is. A course is closed: its last point leads to its first."""
import collections
import csv
import heapq
import json
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build import BUILD, HEIGHT, WIDTH, write

TILE, UNIT = 1600 / 3, 512
COS, SIN = math.cos(math.radians(35)), math.sin(math.radians(35))
GRID = {0: (28, -14), 1: (-17, -5), 2991: (10, -10)}        # as Data.lua's maps have them
# The paths the game's boats and zeppelins take, and what each is. (Others in the file stop too: scenes and older ways.)
BOATS, ZEPPELINS = (241, 292, 293, 295, 303, 11167, 11391, 11616), (285, 301, 302, 11398, 11457)
CELL = 64                           # picture units a square of the sea that a way is looked for in
EYE, ISLE = (29300, 15700, 4600), (28900, 9400, 4700)       # kept away from, by this far
STORM = 5200                        # how far from the eye a zeppelin stays: clear of the clouds that turn round it
STEP = 90                           # picture units between a course's points


def spot(c, x, y, z):
    dx, dy = GRID[c]
    return (32 - y / TILE + dx + 17) * UNIT, (32 - x / TILE + dy + 6) * UNIT * COS - z * SIN * UNIT / TILE


def sea(folder):
    """What a square costs to cross: 1 far out, more by the shore and round what is kept away from, and nothing on land."""
    wide, high = math.ceil(WIDTH / CELL), math.ceil(HEIGHT / CELL)
    open_ = np.zeros((high, wide), bool)
    for f in (Path(folder) / "water" / "2").glob("*.webp"):
        x, y = (int(v) * 256 for v in f.stem.split("_"))
        kind = np.asarray(Image.open(f).convert("RGB"))[..., 2] // 32 == 2
        part = kind[:max(0, high - y), :max(0, wide - x)]
        open_[y:y + part.shape[0], x:x + part.shape[1]] = part
    near, free = np.zeros((high, wide)), open_.copy()
    for _ in range(14):                             # how many squares from the land, as far as it matters
        near += free
        p = np.pad(free, 1, constant_values=True)
        free = free & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    cost = np.where(open_, 1 + 7 * np.exp(-near / 3.5), np.inf)
    y, x = (np.mgrid[0:high, 0:wide] + 0.5) * CELL
    for ex, ey, far in (EYE, ISLE):
        cost += 12 * np.clip(1.25 - np.hypot(x - ex, (y - ey) / COS) / far, 0, 1)
    return cost


def way(cost, a, b):
    """The cheapest way over the squares from one spot to another."""
    ends = [min(((abs(i - p[0] / CELL) + abs(j - p[1] / CELL)), i, j) for i in range(int(p[0] / CELL) - 3, int(p[0] / CELL) + 4)
                for j in range(int(p[1] / CELL) - 3, int(p[1] / CELL) + 4) if np.isfinite(cost[j, i]))[1:] for p in (a, b)]
    start, goal = ends
    best, from_, heap = {start: 0.0}, {}, [(0.0, start)]
    while heap:
        _, at = heapq.heappop(heap)
        if at == goal:
            break
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1), (1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)):
            x, y = at[0] + dx, at[1] + dy
            if not (0 <= x < cost.shape[1] and 0 <= y < cost.shape[0]) or not np.isfinite(cost[y, x]):
                continue
            g = best[at] + math.hypot(dx, dy / COS) * (cost[y, x] + cost[at[1], at[0]]) / 2
            if g < best.get((x, y), math.inf):
                best[(x, y)], from_[(x, y)] = g, at
                heapq.heappush(heap, (g + math.hypot(x - goal[0], (y - goal[1]) / COS), (x, y)))
    out = [goal]
    while out[-1] != start:
        out.append(from_[out[-1]])
    out = np.array(out[::-1], float) * CELL + CELL / 2
    for _ in range(30):                             # its corners worn off
        out[1:-1] = out[1:-1] * 0.5 + (out[:-2] + out[2:]) * 0.25
    return [tuple(p) for p in out[2:-2:6]]


def round_storm(a, b):
    """The points between, for one that flies straight from a to b: none, or those of its way round the storm, by the side that
    is shorter, but not through Zephras Isle's fog if the other is clear of it."""
    ex, ey, _ = EYE
    flat = lambda p: np.array([p[0] - ex, (p[1] - ey) / COS])
    p, q = flat(a), flat(b)
    t = np.clip(-(p @ (q - p)) / max((q - p) @ (q - p), 1), 0, 1)
    if np.linalg.norm(p + (q - p) * t) >= STORM or min(np.linalg.norm(p), np.linalg.norm(q)) <= STORM:
        return []
    ways = []
    for side in (1, -1):                            # along the line that just touches it, round, and off along the other
        from_, to = (math.atan2(v[1], v[0]) + turn * side * math.acos(STORM / np.linalg.norm(v)) for v, turn in ((p, 1), (q, -1)))
        turn = ((to - from_) * side) % (2 * math.pi)
        arc = [np.array([math.cos(g), math.sin(g)]) * STORM for g in from_ + side * np.linspace(0, turn, max(2, round(turn / 0.2) + 1))]
        fog = any(np.hypot(v[0] + ex - ISLE[0], v[1] - (ISLE[1] - ey) / COS) < ISLE[2] * 0.8 for v in arc)
        ways.append((fog, STORM * turn + math.sqrt(p @ p - STORM ** 2) + math.sqrt(q @ q - STORM ** 2), [(v[0] + ex, v[1] * COS + ey) for v in arc]))
    return min(ways, key=lambda w: w[:2])[2]


def curve(points):
    """A smooth closed line through points (centripetal, so it never loops), every STEP: x, y; and where each point is on it."""
    p, n = np.array(points), len(points)
    keep, marks = [], []
    for i in range(n):
        p0, p1, p2, p3 = p[i - 1], p[i], p[(i + 1) % n], p[(i + 2) % n]
        marks.append(len(keep))
        long = np.linalg.norm(p2 - p1)
        if long < 1:
            continue
        t0, t1, t2 = (max(np.linalg.norm(b - a) ** 0.5, 1e-3) for a, b in ((p0, p1), (p1, p2), (p2, p3)))
        m1 = (p1 - p0) / t0 - (p2 - p0) / (t0 + t1) + (p2 - p1) / t1
        m2 = (p2 - p1) / t1 - (p3 - p1) / (t1 + t2) + (p3 - p2) / t2
        steps = max(1, round(long / STEP))
        for k in range(steps):
            u = k / steps
            keep.append((2 * u ** 3 - 3 * u ** 2 + 1) * p1 + (u ** 3 - 2 * u ** 2 + u) * t1 * m1 + (3 * u ** 2 - 2 * u ** 3) * p2 + (u ** 3 - u ** 2) * t1 * m2)
    return keep, marks


def main():
    cost, paths = sea(sys.argv[1]), collections.defaultdict(list)
    for r in csv.DictReader(open(sys.argv[2])):
        paths[int(r["PathID"])].append((int(r["NodeIndex"]), int(r["ContinentID"]), *(float(r[f"Loc_{i}"]) for i in range(3)), int(r["Delay"])))
    out = {}
    for path in BOATS + ZEPPELINS:
        nodes, points, stops = sorted(paths[path]), [], []
        for a, b in zip(nodes, nodes[1:] + nodes[:1]):
            here, there = spot(*a[1:5]), spot(*b[1:5])
            if a[5]:
                stops.append(len(points))
            points.append(here)
            if a[1] != b[1] and path in BOATS:
                points += way(cost, here, there)
            elif path in ZEPPELINS:
                points += round_storm(here, there)
        keep, marks = curve(points)
        out[path] = {"boat": path in BOATS, "stops": [marks[s] for s in stops], "points": [[round(float(x)), round(float(y))] for x, y in keep]}
    write(BUILD / "fleet.json", json.dumps(out).encode())
    print("fleet:", {k: (len(v["points"]), v["stops"]) for k, v in out.items()})
    if len(sys.argv) > 3:
        from PIL import ImageDraw
        Image.MAX_IMAGE_PIXELS = None
        im = Image.open(sys.argv[3]).convert("RGB")
        k, d = im.width / WIDTH, ImageDraw.Draw(im)
        for v in out.values():
            p = [(x * k, y * k) for x, y in v["points"]]
            d.line(p + p[:1], fill=(255, 240, 160) if v["boat"] else (255, 140, 90), width=2)
            for s in v["stops"]:
                d.ellipse([p[s][0] - 5, p[s][1] - 5, p[s][0] + 5, p[s][1] + 5], outline=(255, 255, 255), width=2)
        im.save(sys.argv[3])


if __name__ == "__main__":
    main()
