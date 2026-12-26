"""The creatures that fly the flight paths, for the site's map (packages/map/src/flyers.ts):

    python flyers.py TAXI HEIGHTS_PNG RELIEF_JSON OUT/relief-live/flyers [rounds] [<kind> ...]      (RELIEF_EXPORT as for the renders)

TAXI is a folder with TaxiNodes.csv, TaxiPath.csv and TaxiPathNode.csv from wago.tools (the build's own). Writes:

  <kind>.bin   zipped: a creature as it flaps and as it glides, each point's place in each picture of the two, for the graphics
               card to draw in between them. JSON's length (uint32), then JSON {points, flap, glide, seconds: [flap, glide],
               size, wide, triangles}, then for every picture and point its place (int16 x, y, z: 32767 is size yards) and which
               way it faces (int8 x, y, z), then the points' places on the skin (uint16 u, v), then the triangles (uint16)
  <kind>.webp  its skin, its two sheets side by side
  rounds.json  the same for those that fly round and round one place (ROUNDS), whose last point is their first
  veil_<name>.webp  what stands before one of those on the far side of its round (VEILS): clear where it is
  paths.json   every path: which kind, how long (seconds), and each STEP yards its place [x, y on the grid, height, the
               ground's height, how much of it the eye can see], all in one row of whole numbers, each less the one before

With "rounds" only rounds.json and the veils are made, and the kinds named after it: some seconds.

How a creature flies is the model's own animation (Fly, and its second kind where it glides), worked out here point by point:
its bones turn, and each point goes with up to four of them."""
import csv, gzip, io, json, math, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image

EXPORT = Path(os.environ.get("RELIEF_EXPORT", "."))
# by the creature the game's flight masters name: the model's file, its two skins
KINDS = {
    "gryphon": (124290, "gryphon/gryphon_skin01", "gryphon/gryphon_skin02"), "wyvern": (126530, "wyvern/wyvernskin01", "wyvern/wyvernskin02"),
    "hippogryph": (124387, "hippogryph/hippogryphskin01", "hippogryph/hippogryphskin02"), "bat": (123830, "felbat/batskin01", "felbat/batskin02"),
}
# and one that is nobody's to ride, whose skins are the game's own files: what she flies by is numbered otherwise, and she is larger than her model
WILD = {"onyxia": (123465, 123466, 123467, 123468), "nefarian": (123461, 123462, 123463, 123464), "devilsaw": (126225, 126226, 126227, 126226)}
FLIES, GROWN = {"onyxia": 234, "devilsaw": 4}, {"onyxia": 1.8, "nefarian": 2, "devilsaw": 2.5}      # (the devilsaw walks)
WALKS = ("devilsaw",)                    # what goes on foot stands on its own ground: its place is between its feet
COATS = {"devilsaw_iron": ("devilsaw", 126232, 126233, 126232), "devilsaw_mosh": ("devilsaw", 126230, 126231, 126230)}      # and others of a kind, in other skins
RIDDEN = {541: "gryphon", 308: "gryphon", 2224: "wyvern", 3837: "hippogryph", 3574: "bat"}
FLY, FRAMES = 135, 20
STEP, SPEED = 18.0, 32.0             # yards between a path's points, and a second


def tracks(d, base, at, seq, kind):
    """A track's times and values in one animation (or None: it stands still)."""
    _, whole, nt, ot, nv, ov = struct.unpack_from("<2h4I", d, at)
    seq = 0 if whole >= 0 else seq
    if seq >= nt: return None
    n, o = struct.unpack_from("<2I", d, base + ot + seq * 8); m, p = struct.unpack_from("<2I", d, base + ov + seq * 8)
    if not n or not m: return None
    times = np.frombuffer(d, np.uint32, n, base + o).astype(float)
    if kind == "turn":
        q = np.frombuffer(d, np.int16, m * 4, base + p).reshape(m, 4).astype(float)
        return times, np.where(q < 0, q + 32768, q - 32767) / 32767
    return times, np.frombuffer(d, np.float32, m * 3, base + p).reshape(m, 3).astype(float)


def at_time(track, t, rest):
    if track is None: return rest
    times, v = track; i = int(np.searchsorted(times, t, "right")) - 1
    if i < 0: return v[0]
    if i >= len(times) - 1: return v[-1]
    k = (t - times[i]) / (times[i + 1] - times[i]); b = v[i + 1]
    if len(rest) == 4 and v[i] @ b < 0: b = -b
    out = v[i] * (1 - k) + b * k
    return out / np.linalg.norm(out) if len(rest) == 4 else out


def spun(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def soft(v, wide):
    """Each spot the mean of those up to wide away, down and across."""
    for axis in (0, 1):
        p = np.moveaxis(np.pad(v, [(wide + 1, wide) if a == axis else (0, 0) for a in range(3)], mode="edge").astype(float), axis, 0).cumsum(0); v = np.moveaxis((p[2 * wide + 1:] - p[:-2 * wide - 1]) / (2 * wide + 1), 0, axis)
    return v


def creature(name, out):
    import adt
    casc = adt.tiles.casc; file, *skins = (KINDS | WILD)[name]; d = casc(file); chunks, at = {}, 0
    while at + 8 <= len(d):
        size = struct.unpack_from("<I", d, at + 4)[0]; chunks[d[at:at + 4]] = (at + 8, size); at += 8 + size
    base = chunks[b"MD21"][0]; array = lambda o: struct.unpack_from("<2I", d, base + o)
    n, o = array(0x3C); raw = np.frombuffer(d, np.uint8, n * 48, base + o).reshape(n, 48)
    place, share, bone, faces, uv = raw[:, :12].copy().view(np.float32), raw[:, 12:16] / 255, raw[:, 16:20], raw[:, 20:32].copy().view(np.float32), raw[:, 32:40].copy().view(np.float32).copy()
    share = share / np.maximum(share.sum(1, keepdims=True), 1e-6)
    # its triangles, and which of the skins each is on
    n_, o_ = array(0x80); lookup = struct.unpack_from(f"<{n_}H", d, base + o_); nt, ot = array(0x50); types = [struct.unpack_from("<I", d, base + ot + i * 16)[0] for i in range(nt)]
    skin = casc(struct.unpack_from("<I", d, chunks[b"SFID"][0])[0]); (nv, ov), (ni, oi), _, (_, parts), (batches, batch) = (struct.unpack_from("<2I", skin, 4 + k * 8) for k in range(5))
    corners = np.frombuffer(skin, np.uint16, nv, ov)[np.frombuffer(skin, np.uint16, ni, oi)]; tris, of, seen = [], [], set()
    for k in range(batches):
        b = struct.unpack_from("<2B11H", skin, batch + k * 24)
        if b[3] in seen: continue
        p = struct.unpack_from("<6H", skin, parts + b[3] * 48); start = p[4] + (p[1] << 16); t = corners[start:start + p[5]].reshape(-1, 3)
        if p[0] % 100 > 1: continue                         # (other shapes of the same part)
        slot = lookup[b[9]] if b[9] < len(lookup) else 0; half = {11: 0, 12: 1, 13: 2, 0: 9 if 11 in types else slot}.get(types[slot], 9)
        if half >= len(skins): continue                     # (glows and the like)
        seen.add(b[3]); tris.append(t); of.append(np.full(len(t), half))
    tris, of = np.concatenate(tris).astype(int), np.concatenate(of)
    # a point is of one skin: its place goes to that half of the sheet
    keys = np.stack([tris.reshape(-1), np.repeat(of, 3)], 1); kept, tris = np.unique(keys, axis=0, return_inverse=True); tris = tris.reshape(-1, 3)
    place, share, bone, faces, uv = (a[kept[:, 0]] for a in (place, share, bone, faces, uv)); uv = np.clip(uv, 0, 1); uv[:, 0] = (uv[:, 0] + kept[:, 1]) / len(skins)
    # the bones, and the two ways it flies
    nb, ob = array(0x2C); ns, os_ = array(0x1C); ways = [(i, struct.unpack_from("<HHI", d, base + os_ + i * 64)) for i in range(ns)]
    def own(i):                                             # (one can be the same as another, and have nothing itself)
        while struct.unpack_from("<I", d, base + os_ + i * 64 + 12)[0] & 0x40 and struct.unpack_from("<H", d, base + os_ + i * 64 + 62)[0] != i: i = struct.unpack_from("<H", d, base + os_ + i * 64 + 62)[0]
        return i
    ways = [(own(i), s[2]) for i, s in ways if s[0] == FLIES.get(name, FLY)][:2]; ways = ways * 2 if len(ways) == 1 else ways
    def posed(seq, t):
        M = []
        for k in range(nb):
            a = base + ob + k * 88; parent = struct.unpack_from("<h", d, a + 8)[0]; pivot = np.array(struct.unpack_from("<3f", d, a + 76))
            go, turn, grow = (tracks(d, base, a + 16 + j * 20, seq, "turn" if j == 1 else "") for j in range(3))
            R = spun(at_time(turn, t, np.array([0, 0, 0, 1.0]))) * at_time(grow, t, np.ones(3)); m = np.eye(4); m[:3, :3] = R; m[:3, 3] = pivot + at_time(go, t, np.zeros(3)) - R @ pivot
            M.append(M[parent] @ m if parent >= 0 else m)
        M = np.array(M); W = (M[bone] * share[..., None, None]).sum(1)
        p = (W[:, :3, :3] @ place[..., None])[..., 0] + W[:, :3, 3]; q = (W[:, :3, :3] @ faces[..., None])[..., 0]
        return p, q / np.maximum(np.linalg.norm(q, axis=1, keepdims=True), 1e-6)
    pictures = [posed(seq, long * f / FRAMES) for seq, long in ways for f in range(FRAMES)]
    P, N = np.array([p for p, _ in pictures]), np.array([q for _, q in pictures]); mid = (P.min((0, 1)) + P.max((0, 1))) / 2; low = P[:FRAMES, :, 2].min(1); print(name, "stands", low.min(), low.max()); mid[2] = np.median(low) if name in WALKS else mid[2]; P = (P - mid) * GROWN.get(name, 1); size = float(np.abs(P).max())
    # how far one on foot goes in a round of its steps: what stands on the ground goes back under it by as much
    back = [np.median((b - a)[low, 0]) for a, b in zip(P[:FRAMES], np.roll(P[:FRAMES], -1, 0)) if (low := (a[:, 2] < a[:, 2].min() + .25) & (b[:, 2] < b[:, 2].min() + .35)).sum() > 3] if name in WALKS else []
    head = json.dumps(dict(**(dict(stride=round(-float(np.median(back)) * FRAMES, 2)) if back else {}), points=len(uv), flap=FRAMES, glide=FRAMES, seconds=[round(long / 1000, 3) for _, long in ways], size=round(size, 4), wide=round(float(max(np.ptp(P[..., 1]), np.ptp(P[..., 0]) if name in WALKS else 0)), 2), triangles=len(tris))).encode()
    body = b"".join([struct.pack("<I", len(head)), head, np.round(P / size * 32767).astype(np.int16).tobytes(), np.round(N * 127).astype(np.int8).tobytes(), np.round(uv * 65535).astype(np.uint16).tobytes(), tris.astype(np.uint16).tobytes()])
    (out / f"{name}.bin").write_bytes(gzip.compress(body, 9, mtime=0))
    # its skin, clear between the feathers; what is clear takes the colour next to it, or the edges would show the sheet's ground
    coat(name, skins, out, casc)
    return name, head.decode(), len(body), (out / f"{name}.bin").stat().st_size


PALER = {"nefarian": .66}             # how much of its darkness a skin keeps: black over a black mountain he was hardly seen


def coat(name, skins, out, casc):
    SKIN = 512 if name in ("onyxia", "nefarian") else 256; sheet = Image.new("RGBA", (SKIN * len(skins), SKIN))
    for k, s in enumerate(skins):
        im = Image.open(EXPORT / "creature" / f"{s}.png" if isinstance(s, str) else io.BytesIO(casc(s))).convert("RGBA"); im = im.resize((SKIN, SKIN), Image.LANCZOS); a = np.asarray(im).astype(np.float32).copy(); a[..., :3] = 255 * (a[..., :3] / 255) ** PALER.get(name, 1); c = a[..., 3:] / 255; near = a[..., :3] * c; full = c.copy()
        for wide in (2, 4, 8, 16, 32, 64):
            n_, f_ = soft(near, wide), soft(full, wide); near, full = np.where(full > .5, near, n_), np.where(full > .5, full, f_)
        sheet.paste(Image.fromarray(np.dstack([np.clip(near / np.maximum(full, 1e-3), 0, 255), a[..., 3]]).astype(np.uint8), "RGBA"), (k * SKIN, 0))
    sheet.save(out / f"{name}.webp", quality=86, method=6, exact=True)


# Paths ------------------------------------------------------------------------------------------------------------------

def smooth(P):
    """A path's points, STEP yards apart along a curve through the game's own."""
    P = np.array([p for i, p in enumerate(P) if i == 0 or np.linalg.norm(np.subtract(p, P[i - 1])) > .5], float); Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]]); out = []
    for a, b, c, d in zip(Q, Q[1:], Q[2:], Q[3:]):
        t = np.arange(0, 1, 1 / max(1, math.ceil(np.linalg.norm(c - b) / 2)))[:, None]
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    F = np.vstack([*out, P[-1:]]); far = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(F, axis=0), axis=1))]); n = max(2, round(far[-1] / STEP))
    return np.stack([np.interp(np.linspace(0, far[-1], n + 1), far, F[:, k]) for k in range(3)], 1), float(far[-1])


def hides(job):
    """Which of the points a model stands before, for the eye."""
    import roofs
    path, M, at, lean, points = job; T, _, _ = roofs.model(path)
    if not len(T): return []
    back = np.linalg.inv(M); seen = roofs.Seen(T, back @ np.array([0, -math.sin(lean), math.cos(lean)])); size = np.linalg.norm(M[0])
    # (what is less than its own height over a roof's edge is still seen)
    return [i for i, p in points if (seen.over(back @ (p - at))[1] * size > 6).any()]


def paths(taxi, table, world, out):
    import lights, roofs
    rows = lambda n: list(csv.DictReader(open(Path(taxi) / f"{n}.csv", encoding="utf-8"))); lean = world["lean"]; tilt = math.acos(lean["cos"]); n = lean["steps"]; T = lights.TILE
    nodes = {r["ID"]: [RIDDEN.get(int(r[f"MountCreatureID_{k}"])) for k in (0, 1)] for r in rows("TaxiNodes")}; at = {}
    for r in rows("TaxiPathNode"): at.setdefault(r["PathID"], []).append((int(r["NodeIndex"]), r["ContinentID"], *(float(r[f"Loc_{k}"]) for k in range(3))))
    found = []
    for r in rows("TaxiPath"):
        P = sorted(at.get(r["ID"], [])); a, b = nodes.get(r["FromTaxiNode"]), nodes.get(r["ToTaxiNode"])
        if len(P) < 2 or not a or not b or len({p[1] for p in P}) > 1 or P[0][1] not in world["continents"]: continue
        both = [k for k in (0, 1) if a[k] and b[k]]
        if not both: continue
        Q, long = smooth([(-p[3], p[2], p[4]) for p in P])                 # east, north, up
        found.append(dict(id=int(r["ID"]), kind=a[both[int(r["ID"]) % len(both)]], c=P[0][1], P=Q, long=long))
    # the ground under each, and whether the land is before it
    for f in found:
        c = world["continents"][f["c"]]; P = f["P"]; X, Y = P[:, 0] / T + 32 + c["dx"], 32 - P[:, 1] / T + c["dy"]; f["x"], f["y"] = X, Y
        def ground(x, y):
            u, v = np.clip(x * n - .5, 0, table.shape[1] - 1.01), np.clip(y * n - .5, 0, table.shape[0] - 1.01); i, j = u.astype(int), v.astype(int); u, v = u - i, v - j
            return (table[j, i] * (1 - u) + table[j, i + 1] * u) * (1 - v) + (table[j + 1, i] * (1 - u) + table[j + 1, i + 1] * u) * v
        f["g"] = ground(X, Y); f["free"] = np.ones(len(P), bool)
        for t in np.concatenate([np.arange(0, 60, 6), np.arange(60, 700, 14)]): f["free"] &= ground(X, Y + t * math.sin(tilt) / T) < P[:, 2] + t * math.cos(tilt) + 3
    # and whether a building is
    lists = {c: lights.continent((k, EXPORT.as_posix()))[1] for c, k in {"0": "azeroth", "1": "kalimdor"}.items()}; boxes, jobs = {}, []
    for c, built in lists.items():
        own = [(k, i, np.array([p[0] + 0, p[1], p[2]])) for k, f in enumerate(found) if f["c"] == c for i, p in enumerate(f["P"])]
        if not own: continue
        # (lights.py counts yards from the maps' corner, east and south)
        W = np.array([p for _, _, p in own]) + [32 * T, -32 * T, 0]
        cells = {}                                       # the points by squares of 200 yards, as there are thousands of buildings
        for i, (e, s) in enumerate(zip((W[:, 0] // 200).astype(int).tolist(), (W[:, 1] // 200).astype(int).tolist())): cells.setdefault((e, s), []).append(i)
        for path, M, spot in built:
            wide = 1500 if os.path.getsize(path) > 2e7 else 300; e, s = int(spot[0] // 200), int(spot[1] // 200); k = wide // 200 + 1
            near = np.array([i for a in range(e - k, e + k + 1) for b in range(s - k, s + k + 1) for i in cells.get((a, b), ())], int)
            if not len(near): continue
            if path not in boxes: boxes[path] = roofs.box(path)
            lo, hi = boxes[path]; q = (W[near] - spot) @ np.linalg.inv(M).T; reach = (hi[2] - lo[2]) + 5
            near = near[((q[:, :2] > lo[:2] - reach) & (q[:, :2] < hi[:2] + reach)).all(1) & (q[:, 2] < hi[2])]
            if len(near): jobs.append((path, M, spot, tilt, [(own[i][:2], W[i]) for i in near]))
    with ProcessPoolExecutor(8) as pool:
        for got in pool.map(hides, sorted(jobs, key=lambda j: -os.path.getsize(j[0])), chunksize=1):
            for k, i in got: found[k]["free"][i] = False
    out_ = []
    for f in found:
        V = np.round(np.stack([f["x"] * T * 2, f["y"] * T * 2, f["P"][:, 2] * 2, f["g"] * 2, f["free"] * 1.0], 1)).astype(int); D = np.vstack([V[:1], np.diff(V, axis=0)])
        out_.append(dict(id=f["id"], kind=f["kind"], seconds=round(f["long"] / SPEED, 1), at=D.reshape(-1).tolist()))
    (out / "paths.json").write_text(json.dumps(out_, separators=(",", ":")))
    from collections import Counter
    print("paths:", len(out_), Counter(f["kind"] for f in found), "points", sum(len(f["P"]) for f in found), "hidden", sum(int((~f["free"]).sum()) for f in found), round((out / "paths.json").stat().st_size / 1e3), "kB")


def onyxias(n=48):
    """Two unlike rounds of Onyxia over her lair in Dustwallow Marsh: out wide over the hills, and low past its mouth. (world x, y and height)"""
    out = []
    for k in range(n):
        a = 4 * math.pi * k / n; wide = 1 + .24 * math.sin(a / 2 + .6) + .10 * math.sin(a * 1.5)
        out.append((-4872 + 200 * wide * math.cos(a), -3755 + 212 * wide * math.sin(a), 178 + 40 * math.sin(a / 2 + 1.9) + 28 * math.sin(a + .4) - 22 * math.cos(1.5 * a)))
    return out + out[:1]


def nefarians(n=56):
    """Two unlike rounds of Nefarian about Blackrock Mountain, whose peak is 870 yards high: once low behind it, where he is lost to
    sight, and once with his wings over its ridge; and before it over the lava. (world x, y and height)"""
    out = []
    for k in range(n):
        a = 4 * math.pi * k / n; second = .5 - .5 * math.cos(a / 2); north = math.cos(a)                        # (0 is behind it; second: how far it is the other round)
        deep = (212 + 55 * second) if north > 0 else (440 + 70 * second)
        out.append((-7487 + deep * north, -1087 + (505 + 45 * second) * math.sin(a), 385 - 65 * north * (1 - second) + 75 * second * max(north, 0) + 18 * math.sin(a * 1.5)))
    return out + out[:1]


def on_page(*spots):
    """A way on foot, by places on the leaning page (grid tiles): on dry ground, clear of the tar, the rivers and the rocks."""
    def way(world, table):
        lean, c, T = world["lean"], world["continents"]["1"], 1600 / 3; out = []
        for x, v in spots:
            y = v / lean["cos"]
            for _ in range(8): z = float(table[int(y * lean["steps"]), int(x * lean["steps"])]); y = v / lean["cos"] + z * lean["rise"]
            out.append(((32 + c["dy"] - y) * T, (32 + c["dx"] - x) * T, z))
        return out + out[:1]
    return way


# What stands before one on the far side of its round: its peak (world x and y), how far about that is looked at (yards), and from
# which height on the land is a part of it.
VEILS = {"blackrock": ("azeroth", "0", -7487, -1087, 620, 330)}


def veil(name, world, out, wide=512):
    """The mountain's shape on the map, from the game's own land: what the eye meets on it first for each spot of a square about it.
    Gives the square (the picture's units), and how far south (yards on the grid) its peak is."""
    import adt, lights
    folder, c, x, y, reach, least = VEILS[name]; T, lean, at = lights.TILE, world["lean"], world["continents"][c]; cos = lean["cos"]; tan = lean["rise"] * T; ids = adt.wdt_ids(folder)
    c0, c1, r0, r1 = (int(v) for v in (32 - (y + reach) / T, 32 - (y - reach) / T, 32 - (x + reach) / T, 32 - (x - reach) / T)); H = np.zeros(((r1 - r0 + 1) * 128 + 1, (c1 - c0 + 1) * 128 + 1), np.float32)
    for r in range(r0, r1 + 1):
        for k in range(c0, c1 + 1): H[(r - r0) * 128:(r - r0) * 128 + 129, (k - c0) * 128:(k - c0) * 128 + 129] = np.nan_to_num(adt.read(ids[k, r][0])[0])
    top = H[int((32 - x / T - r0) * 128), int((32 - y / T - c0) * 128)]; size = reach * 2 / T * 512; mx, my = (32 - y / T + at["dx"]) * 512, (32 - x / T + at["dy"] - top / T * tan) * cos * 512
    box = [mx - size / 2, my - size * .12, size, size]; px, py = (box[0] + (np.arange(wide) + .5) / wide * size, box[1] + (np.arange(wide) + .5) / wide * size); col = (px / 512 - at["dx"] - c0) * 128; i = np.clip(col.astype(int), 0, H.shape[1] - 2); f = col - i; V = H[:, i] * (1 - f) + H[:, i + 1] * f
    open_ = np.ones((wide, wide), bool); before = np.zeros((wide, wide), bool)
    for row in range(H.shape[0] - 1, int((32 - x / T - r0) * 128 - 6), -1):                # from the south up to its ridge
        z = (r0 + row / 128 + at["dy"] - py / 512 / cos) * T / tan; hit = open_ & (V[row][None] >= z[:, None]); before |= hit & (V[row] > least); open_ &= ~hit
    # only the mountain itself, not the hills about it that are as high: what hangs together with its peak
    from PIL import ImageDraw, ImageFilter
    shape = Image.fromarray(np.where(before, 128, 0).astype(np.uint8)).copy(); ImageDraw.floodfill(shape, (wide // 2, int(before[:, wide // 2].argmax()) + 3), 255)
    seen = 255 - np.asarray(shape.point(lambda v: 255 if v == 255 else 0).filter(ImageFilter.GaussianBlur(.8))).copy()
    seen[[0, -1]] = seen[:, [0, -1]] = 255; Image.fromarray(np.dstack([np.full((wide, wide, 3), 255, np.uint8), seen]), "RGBA").save(out / f"veil_{name}.webp", lossless=True, exact=True)
    return dict(name=name, box=[round(float(v), 1) for v in box], at=round(float((32 - x / T + at["dy"]) * T), 1))


# by number: what goes round, in which coat, on which continent, its way, yards a second, and how much larger than its kind
ROUNDS = {
    9000: ("onyxia", None, "1", lambda world, table: onyxias(), 27.0, 1),
    9005: ("nefarian", None, "0", lambda world, table: nefarians(), 29.0, 1.7),
    9001: ("devilsaw", None, "1", on_page((33.0, 38.02), (33.3, 37.8), (33.62, 37.86), (33.86, 38.1), (33.84, 38.36), (33.72, 38.2), (33.42, 38.1), (33.18, 38.14)), 9.0, 1),
    9002: ("devilsaw", "devilsaw_iron", "1", on_page((33.35, 39.02), (33.8, 39.05), (34.3, 39.12), (34.9, 39.06), (35.25, 39.24), (34.85, 39.4), (34.25, 39.3), (33.75, 39.28)), 9.0, 1),
    9003: ("devilsaw", None, "1", on_page((35.36, 37.5), (35.68, 37.46), (35.98, 37.7), (35.86, 37.92), (35.5, 37.93), (35.36, 37.76)), 9.0, 1),
    9004: ("devilsaw", "devilsaw_mosh", "1", on_page((33.82, 38.5), (33.98, 38.78), (34.5, 38.78), (35.06, 38.8), (35.24, 38.42), (35.5, 38.3), (35.36, 38.6), (35.16, 38.9), (34.5, 38.92), (33.9, 38.92)), 10.0, 1.3),
}


# and those that go behind something
BEHIND = {9005: "blackrock"}


def rounds(table, world, out):
    import lights
    T, n, made = lights.TILE, world["lean"]["steps"], []
    for id_, (name, skin, c, way, speed, large) in ROUNDS.items():
        # (its ends run on into each other: drawn out both ways, and cut again)
        W = [(-y, x, z) for x, y, z in way(world, table)]; m = len(W) - 1; F, _ = smooth(W[-6:-1] + W + W[1:6]); near = lambda q: int(np.linalg.norm(F - np.array(q), axis=1).argmin())
        half_ = len(F) // 2; a = int(np.linalg.norm(F[:half_] - np.array(W[0]), axis=1).argmin()); b = half_ + int(np.linalg.norm(F[half_:] - np.array(W[0]), axis=1).argmin()); P = np.vstack([F[a:b], F[a:a + 1]])
        X, Y = P[:, 0] / T + 32 + world["continents"][c]["dx"], 32 - P[:, 1] / T + world["continents"][c]["dy"]; g = table[(Y * n).astype(int), (X * n).astype(int)]
        # (over a hill it climbs, in good time; what walks is on the ground)
        turn = lambda v, k: np.stack([np.roll(v[:-1], j) for j in range(-k, k + 1)]); ring = lambda v: np.append(v, v[0]); over = ring(turn(g, 6).max(0) + 38); over = ring(turn(over, 5).mean(0)); P[:, 2] = np.maximum(P[:, 2], over); P[:, 2] = ring(turn(g if name in WALKS else P[:, 2], 1 if name in WALKS else 4).mean(0)); g = P[:, 2] if name in WALKS else g
        print(name, len(P), "points; least over the ground", round(float((P[:, 2] - g).min())), "yards")
        V = np.round(np.stack([X * T * 2, Y * T * 2, P[:, 2] * 2, g * 2, np.ones(len(P))], 1)).astype(int)
        made.append(dict(id=id_, kind=name, round=True, **(dict(walks=True) if name in WALKS else {}), **(dict(coat=skin) if skin else {}), **(dict(large=large) if large != 1 else {}), **(dict(veil=veil(BEHIND[id_], world, out)) if id_ in BEHIND else {}), seconds=round(float(np.linalg.norm(np.diff(P, axis=0), axis=1).sum()) / speed, 1), at=np.vstack([V[:1], np.diff(V, axis=0)]).reshape(-1).tolist()))
    (out / "rounds.json").write_text(json.dumps(made, separators=(",", ":")))


if __name__ == "__main__":
    import lights
    taxi, high, world, out = sys.argv[1], sys.argv[2], json.loads(Path(sys.argv[3]).read_text()), Path(sys.argv[4]); out.mkdir(parents=True, exist_ok=True); only = sys.argv[5:]; sys.argv = sys.argv[:1]
    for name in only[1:] if only else (*KINDS, *WILD):
        print(*creature(name, out))
    import adt
    up = lights.heights(high, world["lean"])
    if not only:
        for name, (_, *skins) in COATS.items(): coat(name, skins, out, adt.tiles.casc)
        paths(taxi, up, world, out)
    rounds(up, world, out)
