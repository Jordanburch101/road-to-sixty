"""The colours of the game's own lights, for the map's night (lights.py). Four places in its files hold them: a map's list of
lights set down by hand (its _lgt.wdt, chunk MPL3), a building's own list (its WMO's chunk MNLD), the light a model carries itself (its MD20 header's lights), and the soft
spot of light painted round a lamp (its halo), the colour one sees: Duskwood's lamp posts light the road gold like any other,
but burn a sick yellow green. Read as
wowdev.wiki documents them; checked by where they stand: half the lamps we place have one within five yards."""
import io, json, struct
import numpy as np
from PIL import Image
import adt

TILE = 1600 / 3
WORLDS = {"azeroth": "Azeroth", "kalimdor": "Kalimdor", "2991": "2991"}


def placed(folder):
    """A map's lights: where each is (yards from the corner of its first tile: east, north, up), colour (0 to 255), how far
    it reaches in yards and how strong it is."""
    f = WORLDS[folder]
    wdt = adt.tiles.casc(next(iter(json.loads(adt.tiles.fetch(f"https://wago.tools/api/files?search=world/maps/{f}/{f}.wdt&version={adt.tiles.BUILD}", f"{adt.tiles.BUILD}-{f}-wdt.json")))))
    lgt = next(struct.unpack_from("<2I", wdt, at)[1] for tag, at, _ in adt.chunks(wdt) if tag == "MPHD")
    out = []
    if not lgt:
        return out
    data = adt.tiles.casc(lgt)
    for tag, at, size in adt.chunks(data):
        for k in range(size // 56 if tag == "MPL3" else 0):
            b, g, r = data[at + k * 56 + 4:at + k * 56 + 7]; x, y, z, _, far, strong = struct.unpack_from("<6f", data, at + k * 56 + 8)
            if strong > .02 and far > 1 and max(r, g, b) > 24:
                out.append((np.array([32 * TILE - y, x - 32 * TILE, z]), (r, g, b), far, strong))
    return out


def built(file_id):
    """A building's own lights, in its own yards: where, colour, reach and strength, as placed() has them."""
    out = []
    try: data = adt.tiles.casc(file_id)
    except Exception: return out
    for tag, at, size in adt.chunks(data):
        for k in range(size // 184 if tag == "MNLD" else 0):
            b, g, r = data[at + k * 184 + 16:at + k * 184 + 19]; p = struct.unpack_from("<3f", data, at + k * 184 + 20); _, far, strong = struct.unpack_from("<3f", data, at + k * 184 + 44)
            if strong > .02 and far > 1 and max(r, g, b) > 24: out.append((np.array(p), (r, g, b), far, strong))
    return out


def carried(file_id, _seen={}):
    """The colour of the light a model carries, the strongest of them, or None."""
    if file_id not in _seen:
        _seen[file_id] = None
        try:
            d = adt.tiles.casc(file_id); d = d[8:] if d[:4] == b"MD21" else d; n, at = struct.unpack_from("<2I", d, 0x108); best = 0
            def mean(track, form):
                lists, first = struct.unpack_from("<2I", d, track + 12); got = []
                for k in range(lists):
                    many, where = struct.unpack_from("<2I", d, first + k * 8); got += [struct.unpack_from(form, d, where + q * struct.calcsize(form)) for q in range(many)]
                return np.mean(got, 0) if got else np.zeros(struct.calcsize(form) // 4)
            for k in range(n if d[:4] == b"MD20" else 0):
                colour, strong = mean(at + k * 0x9C + 56, "<3f"), float(mean(at + k * 0x9C + 76, "<f")[0]); much = strong * float(colour.max())
                if much > max(best, .05) and np.isfinite(colour).all():
                    best = much; _seen[file_id] = tuple(int(v) for v in np.clip(colour / colour.max() * 255, 0, 255))
        except Exception as e:
            print("no light read from", file_id, type(e).__name__)
    return _seen[file_id]


def halo(file_id, _seen={}):
    """The colour of the spot of light painted round a lamp, at its heart, or None: of its model's textures the one that is
    bright in the middle and fades evenly to black."""
    if file_id not in _seen:
        _seen[file_id] = None
        try:
            data, best = adt.tiles.casc(file_id), 0
            for tag, at, size in ((data[i:i + 4], i + 8, s) for i, s in blocks(data)):
                for t in struct.unpack_from(f"<{size // 4}I", data, at) if tag == b"TXID" else ():
                    if not t: continue
                    try: im = Image.open(io.BytesIO(adt.tiles.casc(t))).convert("RGB")
                    except Exception: continue           # (a picture the game's files name but don't hold)
                    if min(im.size) < 32: continue
                    a = np.asarray(im.resize((32, 32), Image.BOX)).astype(np.float32); v = a.max(2); rim = np.concatenate([v[0], v[-1], v[:, 0], v[:, -1]])
                    heart, half = v[14:18, 14:18].mean(), np.concatenate([v[14:18, 8], v[14:18, 23], v[8, 14:18], v[23, 14:18]]).mean()
                    if rim.max() > 40 or heart < 110 or not 1.15 * half < heart: continue
                    c = a[14:18, 14:18].mean((0, 1)); vivid = 1 + float(c.max() - c.min())
                    if vivid > best: best = vivid; c = c - c.min() * .4; _seen[file_id] = tuple(int(q) for q in c / c.max() * 255)      # (its heart is the palest of it)
        except Exception as e:
            print("no halo read from", file_id, type(e).__name__)
    return _seen[file_id]


def blocks(data):
    """A model file's chunks (their names are not turned round, as a map's are): where each starts and its size."""
    i = 0
    while i + 8 <= len(data):
        s = struct.unpack_from("<I", data, i + 4)[0]; yield i, s; i += 8 + s


class Near:
    """Places in bins, to find the nearest to another."""
    def __init__(self, P, wide=6.0):
        self.P, self.wide, self.bins = P, wide, {}
        for i, p in enumerate(P): self.bins.setdefault((int(p[0] // wide), int(p[1] // wide)), []).append(i)

    def find(self, p, far):
        """The nearest within far yards (no more than a bin's width), or None."""
        a, b = int(p[0] // self.wide), int(p[1] // self.wide); best = None
        for u in (a - 1, a, a + 1):
            for v in (b - 1, b, b + 1):
                for i in self.bins.get((u, v), ()):
                    d = float(np.linalg.norm(self.P[i] - p))
                    if d < far: far, best = d, i
        return best
