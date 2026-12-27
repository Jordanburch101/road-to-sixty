"""Taverns with long rooms under the ground (Stormwind's Slaughtered Lamb over its crypt, the Blue Recluse, the inn behind the Park), each dug
open in a pit of its own as the caves are (cavepit.py, cavelay.py), and laid into its city's opened picture by city.py ("pits").

    python taverns.py WORK MAP [name ...]        WORK/<city>/ prepared already: the pits are dug in its ground, as unfinished.py filled it

A cave has a model to itself; these are some of a city's rooms ("only"), so each is listed here and not in caves.json."""
import json, os, shutil, subprocess, sys
from pathlib import Path

# name: the city, its rooms (their groups), and a box round them in the model's own yards (x, x, y, y)
TAVERNS = {
    "lamb": dict(city="stormwind", only=r"^(crypthall|cryptrm0[1-5]|stairs02|warlock0[1-8])$", box=(-302, -238, -506, -382)),
    "recluse": dict(city="stormwind", only=r"^(commonroom05|cellar05|taventrance2[1-4])$", box=(-106, -34, -352, -299)),
    "parkinn": dict(city="stormwind", only=r"^(commonroom07|taventrance(29|3[0-2]))$", box=(-438, -368, -408, -350)),
    # the crypts under the Cathedral, where they run out from under it ("under": the opened city, cut as it is, stands before them)
    "crypts": dict(city="stormwind", only=r"^(cryptrm(07|09|1[0-6])|stairs1[1-9]|cathbadpeople0[12]|cathside0[34])$", box=(-592, -457, -76, 100), under=True),
}
MODEL, UID, ORIGIN, TURN = "21138_set0.obj", 10047, (16527.377, 25998.301), 128.5       # where Stormwind stands, and how it is turned (unfinished.py's placed)


def entries():
    """The two of each that city.py and cavelay.py know a cave by: its rooms and pit, and its place."""
    import math
    from caves import LOOK, TALL
    out = []
    for name, t in TAVERNS.items():
        x0, x1, y0, y1 = t["box"]; a = math.radians(TURN); at = [((ORIGIN[0] - (x * math.cos(a) - y * math.sin(a))) / 533.33333, (ORIGIN[1] + x * math.sin(a) + y * math.cos(a)) / 533.33333) for x in (x0, x1) for y in (y0, y1)]
        x, y = min(p[0] for p in at) - .02, min(p[1] for p in at) - .02; rect = [round(v, 3) for v in (x, y, max(p[0] for p in at) + .02 - x, max(p[1] for p in at) + .02 - y)]
        same = dict(continent=0, model=MODEL, uid=UID)
        out += [dict(name=name + "-in", cut=True, part=True, pit=rect, rect=[round(rect[0] - .12, 3), round(rect[1] - .12, 3), round(rect[2] + .24, 3), round(rect[3] + .24, 3)], height=100, look=dict(LOOK, only=t["only"], over=-200, liquids=0), px=2048, **same),
                dict(name=name, rect=rect, height=100, low=60, px=2048, set_in=name + "-in", cave=True, whole="all", **same)]
    return out


def large(M, least=.05):
    """A mask's own pieces, without the crumbs: those a twentieth as large as the largest, and more, with a little round them."""
    import numpy as np
    from PIL import Image, ImageDraw, ImageFilter
    im = Image.fromarray((M * 255).astype(np.uint8)).copy(); sizes = {}; k = 0
    while True:
        a = np.asarray(im); left = np.argwhere(a == 255)
        if not len(left) or k == 250: break
        k += 1; ImageDraw.floodfill(im, (int(left[0][1]), int(left[0][0])), k); sizes[k] = int((np.asarray(im) == k).sum())
    most = max(sizes.values(), default=0); keep = np.isin(np.asarray(im), [q for q, n in sizes.items() if n >= least * most])
    return np.asarray(Image.fromarray((keep * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9))) > 0


def behind(work, out, name):
    """The rock round a tavern's rooms ends where the city stands: its walls and houses over the ground are kept, the rooms run out from under them."""
    import math
    import numpy as np
    from PIL import Image, ImageFilter
    sys.argv = ["city.py", str(work), str(out)]
    import city
    t = TAVERNS[name]; d = work / name; im = Image.open(d / "over_plain.png"); at = json.loads((d / "over_plain.json").read_text()); src = work / t["city"]; had = json.loads((src / "prepared.json").read_text())
    man = json.loads((out / "manifest.js").read_text().split("=", 1)[1].rstrip().rstrip(";")); (gx0, gy0), MP = man["grid"], man["px"]; T, DX, DY = city.T, *city.adt.tiles.CONTINENTS[0][2:]
    H = np.load(src / "heights_fine.npy"); N = len(H); cell = T * (had["n"] + 2) / (N - 1); a = math.radians(TURN); x0, x1, y0, y1 = t["box"]; k = 2048 / MP; hit, roof = np.zeros((2, im.height, im.width), bool)
    rooms = Image.open(d / "rooms.png"); V, F, g = [], {}, ""
    for l in open(city.export / "world/wmo/autogen-names/stormwindcity" / MODEL, encoding="utf-8"):
        if l.startswith("v "): p = l.split(); V.append((float(p[1]), -float(p[3]), float(p[2])))
        elif l.startswith("g "): g = l.split()[1].lower()
        elif l.startswith("f ") and not g.startswith("mountains"): F.setdefault(g, []).append([int(q.split("/")[0]) - 1 for q in l.split()[1:4]])
    V = np.array(V); cuts = json.loads((city.export / "world/wmo/autogen-names/stormwindcity" / MODEL.replace(".obj", ".cuts.json")).read_text()) if t.get("under") else []
    import re
    for g, f in F.items():
        A = V[np.array(f)]
        if t.get("under"):
            if g.startswith("over_") or re.search(t["only"].rstrip("$"), g): continue
            for c in cuts:
                if re.search(c.get("groups") or "^" + c["room"], g): A = A[A[:, :, 2].min(1) < c["plane"]]
            if not len(A): continue
        lo, hi = A.reshape(-1, 3).min(0), A.reshape(-1, 3).max(0)
        if hi[0] < x0 - 60 or lo[0] > x1 + 60 or hi[1] < y0 - 60 or lo[1] > y1 + 60: continue
        on = roof if not t.get("under") and lo[0] > x0 - 3 and hi[0] < x1 + 3 and lo[1] > y0 - 3 and hi[1] < y1 + 3 else hit          # (the rooms themselves, and the roof they have on the map: that goes)
        n = np.clip(np.ceil(np.linalg.norm(A - np.roll(A, 1, axis=1), axis=2).max(1) / .2), 1, 300).astype(int)
        for m in np.unique(n):
            ij = np.array([(i, j) for i in range(m + 1) for j in range(m + 1 - i)], np.float32) / m
            for G in np.array_split(A[n == m], max(1, (n == m).sum() * len(ij) // 2000000)):
                P = (G[:, None, 0] + ij[None, :, :1] * (G[:, None, 1] - G[:, None, 0]) + ij[None, :, 1:] * (G[:, None, 2] - G[:, None, 0])).reshape(-1, 3)
                X, Z, h = ORIGIN[0] - (P[:, 0] * math.cos(a) - P[:, 1] * math.sin(a)), ORIGIN[1] + P[:, 0] * math.sin(a) + P[:, 1] * math.cos(a), P[:, 2] + 101.957
                i, j = ((X / T + DX - had["gx"] + 1) * T / cell).round().astype(int), ((Z / T + DY - had["gy"] + 1) * T / cell).round().astype(int); ok = (i >= 0) & (j >= 0) & (i < N) & (j < N); ok[ok] &= (h[ok] > H[j[ok], i[ok]] + .3) | bool(t.get("under") and re.match("cath", g))
                u = (((X / T + DX - gx0) * MP - at[0]) * k).round().astype(int); v = (((Z / T + DY - gy0) * MP * city.cos_t - at[1] - h * city.R["exag"] * city.tan_t / T * MP * city.cos_t) * k).round().astype(int)
                ok &= (u >= 0) & (v >= 0) & (u < im.width) & (v < im.height); on[v[ok], u[ok]] = True
    hit &= ~(np.asarray(Image.fromarray((roof * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0)
    keep = Image.fromarray((hit * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(.7)); near = rooms.filter(ImageFilter.MaxFilter(7)).filter(ImageFilter.GaussianBlur(1))
    b = np.asarray(im).astype(np.float32).copy(); b[..., 3] *= 1 - np.asarray(keep) / 255 * (1 - (0 if t.get("under") else np.minimum(1, np.asarray(near) / 200))); b[..., 3] *= large(b[..., 3] > 40) if t.get("under") else 1; Image.fromarray(b.astype(np.uint8), "RGBA").save(d / "over_plain.png", compress_level=3); print(name, "kept off the city,", round(hit.mean() * 100), "% of it built on")


def main():
    work, out = Path(sys.argv[1]), Path(sys.argv[2]); here = Path(__file__).parent; names = sys.argv[3:] or list(TAVERNS)
    import numpy as np
    for n in names:
        # the city's ground, whose coarse heights take the fine ones' filled pits
        src, d = work / TAVERNS[n]["city"], work / (n + "-in"); d.mkdir(exist_ok=True); had = json.loads((src / "prepared.json").read_text())
        for f in ("colour.png", "holes.npy", "liquid.npy", "water.npy", "weight.png"): shutil.copy2(src / f, d / f)
        (d / "pools.json").write_text("[]"); low, fine = np.load(src / "heights.npy"), np.load(src / "heights_fine.npy"); k = (fine.shape[0] - 1) // (low.shape[0] - 1)
        np.save(d / "heights.npy", fine[::k, ::k].astype(low.dtype)); (d / "prepared.json").write_text(json.dumps(dict(had, cut=True)))
    subprocess.run([sys.executable, "city.py", str(work), str(out), *[n + "-in" for n in names]], cwd=here, check=True)
    subprocess.run([sys.executable, "cavelay.py", str(work), str(out), str(work / "none"), *names], cwd=here, check=True)
    for n in names: behind(work, out, n)


if __name__ == "__main__":
    main()
