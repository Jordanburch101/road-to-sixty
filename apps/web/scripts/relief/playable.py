"""Is every place a player can stand in Stormwind still as the game has it? The city's own model, as exported from Forever (21138_set0.own.obj),
is walked from its Trade District: every floor that can be reached with a step up and room for a head. Then the same places in the finished model
(stormwind.py's, with Mists' roofs and walls) and on the ground as unfinished.py filled it: is the floor still there, does anything new stand in the way.

    python playable.py EXPORT [WORK/stormwind] [plan.png] [--open]        (--open: the city as it is when opened, its roofs lifted and its cuts in)

Prints how much was walked and every patch that differs; the plan shows them red (blocked), blue (no floor) and orange (under our ground)."""
import json, math, re, sys
from collections import deque
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image

C, UP = .5, .25             # a cell's side and height, in yards
STEP, HEAD = 5, 8           # in those heights: the highest step, and how much room a player needs (two yards)
STARTS = [(-250, -20), (-150, 60), (-440, 8), (-60, -10)]          # places in the open streets to walk from; whichever has a floor
OURS = ("roofs_", "castle_", "over_", "section_")


def load(path):
    V, F, G, names, g, skip, n, stuff = [], [], [], {}, 0, False, "", ""
    for l in open(path, encoding="utf-8"):
        if l.startswith("v "): a = l.split(); V.append((float(a[1]), -float(a[3]), float(a[2])))
        elif l.startswith("g "): n = l.split()[1].lower(); skip = n.startswith("mountains"); g = names.setdefault((n, stuff), len(names))          # (the hills round it are the map's own ground)
        elif l.startswith("usemtl"): stuff = l.split()[1].lower(); g = names.setdefault((n, stuff), len(names))
        elif l.startswith("f ") and not skip: F.append([int(k.split("/")[0]) - 1 for k in l.split()[1:4]]); G.append(g)
    return np.array(V)[np.array(F)], np.array(G), list(names)


def cells(T, own=None):
    """The cells a mesh's faces go through: as one number each, sorted (and which face's group each is of)."""
    n = np.clip(np.ceil(np.linalg.norm(T - np.roll(T, 1, axis=1), axis=2).max(1) / .3), 1, 400).astype(int); out, of = [], []
    for k in np.unique(n):
        ij = np.array([(i, j) for i in range(k + 1) for j in range(k + 1 - i)], np.float32) / k; at = np.flatnonzero(n == k)
        for I in np.array_split(at, max(1, len(at) * len(ij) // 3000000)):
            G = T[I]; P = G[:, None, 0] + ij[None, :, :1] * (G[:, None, 1] - G[:, None, 0]) + ij[None, :, 1:] * (G[:, None, 2] - G[:, None, 0]); K = key(P.reshape(-1, 3)); u, f = np.unique(K, return_index=True); out.append(u)
            if own is not None: of.append(own[I][f // len(ij)])
    K = np.concatenate(out) if out else np.zeros(0, np.int64); u, f = np.unique(K, return_index=True)
    return (u, np.concatenate(of)[f]) if own is not None else u


def key(P): q = np.floor(P / (C, C, UP)).astype(np.int64) + (4096, 4096, 2048); return (q[:, 0] << 26) | (q[:, 1] << 13) | q[:, 2]


def place(K): return np.stack([((K >> 26) - 4096 + .5) * C, (((K >> 13) & 8191) - 4096 + .5) * C, ((K & 8191) - 2048 + .5) * UP], 1)


def has(sorted_, K):
    if not len(sorted_): return np.zeros(len(K), bool)
    i = np.searchsorted(sorted_, K); return sorted_[np.minimum(i, len(sorted_) - 1)] == K


def upright(T): n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); return n[:, 2] / np.maximum(np.linalg.norm(n, axis=1), 1e-9)


def walked(T):
    """Every cell of floor that can be reached."""
    up = upright(T); floor = cells(T[up > .64]); wall = cells(T[up <= .64]); free = np.ones(len(floor), bool)
    for d in range(STEP, HEAD + 1): free &= ~has(wall, floor + d) & ~(has(floor, floor + d) & (d > STEP))
    ok = set(floor[free].tolist()); seen = set(); q = deque()
    for x, y in STARTS:
        c = key(np.array([[x, y, 0.0]]))[0] & ~8191; here = [k for k in range(c + 2048 - 60, c + 2048 + 40) if k in ok]
        if here: q.append(here[0]); seen.add(here[0])
    side = [(a << 26) + (b << 13) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))]; rise = [d for k in range(STEP + 1) for d in ((k, -k) if k else (0,))]
    while q:
        k = q.popleft()
        for s in side:
            for d in rise:
                m = k + s + d
                if m in ok:
                    if m not in seen: seen.add(m); q.append(m)
                    break
    return np.array(sorted(seen), np.int64)


def patches(K):
    """Cells that lie together, the largest first."""
    left = {}
    for k in K.tolist(): left.setdefault(k >> 13, []).append(k)
    out = []
    while left:
        s, ks = left.popitem(); q, got = [s], list(ks)
        while q:
            c = q.pop()
            for a in (-2, -1, 0, 1, 2):
                for b in (-2, -1, 0, 1, 2):
                    m = c + (a << 13) + b
                    if m in left: got += left.pop(m); q.append(m)
        out.append(np.array(got))
    return sorted(out, key=len, reverse=True)


def main():
    folder = Path(sys.argv[1]) / "world/wmo/autogen-names/stormwindcity"
    with ProcessPoolExecutor(2) as two: (own, og, on), (new, ng, nn) = two.map(load, [folder / "21138_set0.own.obj", folder / "21138_set0.obj"])
    if "--open" in sys.argv:
        sys.argv.remove("--open"); lifted = np.array([bool(re.match(r"over_|castle_(?!wall)", n[0])) for n in nn]); cut, cg, cn = load(folder / "21138_set0.sections.obj"); keep = ~lifted[ng]; new, ng, nn = np.concatenate([new[keep], cut]), np.concatenate([ng[keep], cg + len(nn)]), nn + cn
    print(len(own), "faces of the game's,", len(new), "of ours", flush=True)
    # (the walk itself is the game's, and only done again if its model is; stormwind.py and unfinished.py keep clear of it: x, y, z, open to the sky)
    kept = folder / "21138_set0.walked.npy"
    if not kept.exists() or kept.stat().st_mtime < (folder / "21138_set0.own.obj").stat().st_mtime:
        W = walked(own); most = {}; [most.__setitem__(k >> 13, k) for k in cells(own).tolist()]; np.save(kept, np.concatenate([place(W), np.array([[most[k >> 13] <= k + 2] for k in W.tolist()])], 1).astype(np.float32))
    kept = np.load(kept); W = key(kept[:, :3]); sky = kept[:, 3] > 0
    P = place(W); print(f"walked in Forever's own model: {len(W) * C * C:.0f} square yards, x {P[:, 0].min():.0f} to {P[:, 0].max():.0f}, y {P[:, 1].min():.0f} to {P[:, 1].max():.0f}", flush=True)
    lo, hi = P.min(0) - 3, P.max(0) + 6; near = lambda T: (T.max(1) > lo).all(1) & (T.min(1) < hi).all(1)
    had = cells(own[near(own)]); q = near(new); all_, of = cells(new[q], ng[q]); bad = {}
    # its floor, within a hand's breadth; and what stands where a body would be, that didn't before
    there = np.zeros(len(W), bool)
    for d in (0, 1, -1, 2, -2): there |= has(all_, W + d)
    bad["no floor"] = W[~there]; way = np.zeros(len(W), bool); by = np.full(len(W), -1)
    for d in range(STEP - 2, HEAD):
        i = np.minimum(np.searchsorted(all_, W + d), len(all_) - 1); hit = all_[i] == W + d
        for e in (0, 1, -1): hit &= ~has(had, W + d + e)
        by = np.where(hit & ~way, of[i], by); way |= hit
    who = dict(zip(W[way].tolist(), by[way].tolist())); at = set((W[way] >> 13).tolist()); round_ = [(a << 13) + b for a in (-1, 0, 1) for b in (-1, 0, 1)]
    # (Mists' houses are moved a little towards the map's eye, so their walls stand two feet off the game's: strips thinner than a step don't count)
    core = {k for k in at if all(k + r in at for r in round_)}; wide = np.array([any(k + r in core for r in round_) for k in (W >> 13).tolist()]) & way
    print(f"thin strips along walls: {(way & ~wide).sum() * C * C:.0f} square yards"); bad["blocked"] = W[wide]
    if len(sys.argv) > 2:
        w = Path(sys.argv[2]); H, H0 = np.load(w / "heights_fine.npy").astype(float), np.load(w.parents[1] / "pristine/heights_fine.npy").astype(float); N = len(H); had_ = json.loads((w / "prepared.json").read_text()); tiles = had_["n"] + 2; a = math.radians(128.5)
        cell = 1600 / 3 * tiles / (N - 1); X, Z = 16527.377 - (P[:, 0] * math.cos(a) - P[:, 1] * math.sin(a)), 25998.301 + P[:, 0] * math.sin(a) + P[:, 1] * math.cos(a); T_ = 1600 / 3
        i, j = ((X / T_ + 28 - had_["gx"] + 1) * T_ / cell).round().astype(int).clip(0, N - 1), ((Z / T_ - 14 - had_["gy"] + 1) * T_ / cell).round().astype(int).clip(0, N - 1); g, g0 = H[j, i] - 101.957, H0[j, i] - 101.957
        # (under the open sky only: rooms, cellars and crypts lie in the ground, and the opened city clears it from them)
        bad["under our ground"] = W[sky & (g > P[:, 2] + .4) & (g > g0 + .3)]
    for name, K in bad.items():
        print(f"{name}: {len(K) * C * C:.0f} square yards")
        if name == "blocked":
            of_ = {}
            for k in (who[q] for q in K.tolist()): n_ = (nn[k][0].split("_")[0], nn[k][1]); of_[n_] = of_.get(n_, 0) + C * C
            for n_, a_ in sorted(of_.items(), key=lambda q: -q[1])[:20]: print(f"   {a_:7.0f} by", *n_)
        for p in patches(K)[:14]:
            if len(p) * C * C < 1.5: break
            m = place(p); c = np.bincount([who[k] for k in p.tolist()]) if name == "blocked" else []; print(f"   {len(p) * C * C:6.1f} at ({m[:, 0].mean():.0f}, {m[:, 1].mean():.0f}, {m[:, 2].mean():.1f}), {np.ptp(m[:, 0]) + C:.0f} by {np.ptp(m[:, 1]) + C:.0f}", *(nn[int(np.argmax(c))] if len(c) else ()))
    if len(sys.argv) > 2 and (Path(sys.argv[2]) / "courts.json").exists():
        # what we planted: no trunk where one walks
        a = math.radians(128.5); at = {}; [at.setdefault(k >> 13, k) for k in W.tolist()]; on = []
        for name, X, Y, Z, *_ in json.loads((Path(sys.argv[2]) / "courts.json").read_text()):
            u, v = 16527.377 - X, Z - 25998.301; x, y = u * math.cos(a) + v * math.sin(a), -u * math.sin(a) + v * math.cos(a); k = int(key(np.array([[x, y, 0.0]]))[0] >> 13)
            if k in at and abs(place(np.array([at[k]]))[0][2] + 101.957 - Y) < 4: on.append((name, round(x), round(y)))
        print("plants of ours where one walks:", len(on), on[:12])
    if len(sys.argv) > 3:
        s = 1 / C; x0, y1 = lo[0], hi[1]; im = np.full((int((hi[1] - lo[1]) * s) + 1, int((hi[0] - x0) * s) + 1, 3), 28, np.uint8)
        put = lambda K, c, r=0: [im.__setitem__((((y1 - place(K)[:, 1]) * s).astype(int).clip(r, len(im) - 1 - r) + a_, ((place(K)[:, 0] - x0) * s).astype(int).clip(r, im.shape[1] - 1 - r) + b_), c) for a_ in range(-r, r + 1) for b_ in range(-r, r + 1)]
        z = np.clip(150 + P[:, 2] * 1.6, 70, 235).astype(np.uint8); im[((y1 - P[:, 1]) * s).astype(int), ((P[:, 0] - x0) * s).astype(int)] = z[:, None]
        for n_, c in (("under our ground", (255, 160, 30)), ("no floor", (60, 120, 255)), ("blocked", (255, 40, 60))):
            if len(bad.get(n_, [])): put(bad[n_], c, 1)
        Image.fromarray(im).save(sys.argv[3])


if __name__ == "__main__": main()
