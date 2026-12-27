"""Which of the game's lights a building hides from the map (lights.py): a candle in a nave lies under a roof, and drawn at
its place on the leaning picture it shone through the slates.

A lamp is hidden where the model of a building stands between it and the eye, which looks down from the south, leaning. What
such a lamp throws out through a door or an arch still lies on the ground outside: spill() finds where. In the close-ups that
take roofs off (opened.py) it shows again, if it hangs under the cut."""
import json, os, re
import numpy as np

NEAR = 14.0                     # yards a lamp's light is followed on its way out
OUT = np.array([(np.cos(a) * d, np.sin(a) * d, -1.5) for a in np.arange(24) * np.pi / 12 for d in (3, 6, 9, 12)])
ROUND = np.array([(0, 0, 0), (.5, 0, 0), (-.5, 0, 0), (0, .5, 0), (0, -.5, 0)])


def model(path):
    """A model's triangles (yards, z up), the group each is of, and the groups' names."""
    v, f, of, names = [], [], [], []
    with open(path) as lines:
        for l in lines:
            if l[:2] == "v ":
                v.append(l[2:])
            elif l[:2] == "g " or l[:2] == "o ":
                names.append(re.sub(r"\.\d+$", "", l[2:].strip().lower()))
            elif l[:2] == "f ":
                f.append([int(w.split("/")[0]) - 1 for w in l.split()[1:4]]); of.append(len(names) - 1)
    if not f:
        return np.zeros((0, 3, 3), np.float32), np.zeros(0, int), names
    v = np.array(" ".join(v).split(), np.float32).reshape(len(v), -1)[:, [0, 2, 1]] * (1, -1, 1)
    return v[np.array(f)].astype(np.float32), np.array(of), names


def flame(path, _seen={}):
    """Where a lamp's light is in its own model: up a post, under a hook, before the wall it hangs on. Its place in the game
    is where it stands or hangs, in the paving or in the wall."""
    if path not in _seen:
        lo, hi = box(path) if os.path.exists(path) else (np.zeros(3), np.zeros(3)); at = (lo + hi) / 2; lo, hi = lo[2] + 1, hi[2] - 1
        if max(abs(lo), abs(hi)) > 1.6 * min(abs(lo), abs(hi)):
            at[2] = lo + (hi - lo) * (.8 if hi > -lo else .2)
        _seen[path] = at
    return _seen[path]


def spun(w, x, y, z):
    """A quaternion as a matrix."""
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def box(path):
    """The corners of the box round a model."""
    with open(path) as lines:
        v = [l[2:] for l in lines if l[:2] == "v "]
    v = np.array(" ".join(v).split(), np.float32).reshape(len(v), -1)[:, [0, 2, 1]] * (1, -1, 1) if v else np.zeros((1, 3))
    return v.min(0) - 1, v.max(0) + 1


class Seen:
    """What stands over places on the way to the eye: the model turned so that way is straight up, its triangles in bins."""
    BIN, WIDE = 8.0, 64.0

    def __init__(self, T, eye):
        up = eye / np.linalg.norm(eye); a = np.cross(up, (1, 0, 0) if abs(up[0]) < .8 else (0, 1, 0)); a /= np.linalg.norm(a)
        self.R = np.array([a, np.cross(up, a), up]); self.T = T @ self.R.T.astype(np.float32); self.bins, self.wide = {}, {}
        self.lo, self.hi = self.T[..., :2].min(1), self.T[..., :2].max(1)

    def about(self, x, y):
        """The triangles in a wide square round a place, and in the next ones as far as a lamp's light is followed."""
        k = (int(x // self.WIDE), int(y // self.WIDE))
        if k not in self.wide:
            b = np.array(k) * self.WIDE; self.wide[k] = np.flatnonzero((self.lo <= b + self.WIDE + 2 * NEAR).all(1) & (self.hi >= b - 2 * NEAR).all(1))
        return self.wide[k]

    def near(self, p, far):
        i = self.about(*(self.R @ p)[:2]); q = self.R @ p; return i[((self.T[i].min(1) < q + far) & (self.T[i].max(1) > q - far)).all(1)]

    def over(self, p):
        """The triangles a place's way out goes through, and how far off each is."""
        x, y, z = self.R @ p; k = (int(x // self.BIN), int(y // self.BIN))
        if k not in self.bins:
            b = np.array(k) * self.BIN; i = self.about(x, y); self.bins[k] = i[(self.lo[i] <= b + self.BIN).all(1) & (self.hi[i] >= b).all(1)]
        i = self.bins[k]; i = i[(self.lo[i] <= (x, y)).all(1) & (self.hi[i] >= (x, y)).all(1)]; t = self.T[i].astype(np.float64)
        d = t[..., :2] - (x, y); c = [d[:, a, 0] * d[:, b, 1] - d[:, a, 1] * d[:, b, 0] for a, b in ((1, 2), (2, 0), (0, 1))]; s = sum(c)
        ok = (np.abs(s) > 1e-9) & ((np.minimum.reduce(c) >= 0) | (np.maximum.reduce(c) <= 0)); s = s[ok]
        far = sum(c[n][ok] / s * t[ok, n, 2] for n in range(3)) - z
        return i[ok][far > .3], far[far > .3]


def blocked(T, p, to):
    """Which of the straight ways from p to each of the places a triangle stands in."""
    a = T[:, 0] - p; e, g = T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]; n = np.cross(e, g); d = to - p
    with np.errstate(divide="ignore", invalid="ignore"):
        den = d @ n.T; t = (a * n).sum(1) / den; q = np.einsum("sk,st->stk", d, t) - a          # where each way meets each plane, from its corner
        ee, eg, gg = (e * e).sum(1), (e * g).sum(1), (g * g).sum(1); qe, qg = (q * e).sum(2), (q * g).sum(2); s = ee * gg - eg * eg
        u, v = (gg * qe - eg * qg) / s, (ee * qg - eg * qe) / s
        return ((t > .02) & (t < 1) & (u >= 0) & (v >= 0) & (u + v <= 1)).any(1)


def spill(T, seen, p, size):
    """Where a hidden lamp's light comes out in the open, for the eye to see: its middle and how much of it does; or None."""
    near = T[seen.near(p, NEAR / size)].astype(np.float64); to = p + OUT / size
    lit = np.flatnonzero(~blocked(near, p, to)) if len(near) else np.arange(len(to))
    lit = np.array([i for i in lit if not len(seen.over(to[i])[0])], int)
    if len(lit) < 3:
        return None
    # by the side most of it leaves on: the middle of two doors is the room between them
    way = np.bincount(lit // 4, minlength=24); wide = sum(np.roll(way, k) for k in range(-2, 3)); w = int(wide.argmax())
    mine = lit[np.abs((lit // 4 - w + 12) % 24 - 12) <= 2]
    return to[mine].mean(0), len(mine) / 20


def cuts(zones, path, T, of, names):
    """The boxes a close-up opens in a model, each with the height it is cut at: [(low corner, high corner, height), ...]. As
    blend_render.py cuts them: a zone's pieces at its plane, or each of its rooms a storey over its own floor (by_rooms)."""
    out = []; known = sorted({g["groupName"].lower() for g in json.load(open(os.path.splitext(path)[0] + ".json", encoding="utf-8"))["groups"] if g.get("groupName")}, key=len, reverse=True)
    rooms = [next((k for k in known if n.startswith(k)), n) for n in names]              # (a mesh has its group's name and a number)
    for z in zones:
        if z.get("model", "").lower() not in ("", os.path.basename(path).lower()):
            continue
        if z.get("sections"):                                # (sliced by stormwind.py: each room at its own height; and the taverns dug open, up to their ceilings)
            import taverns
            for c in json.load(open(os.path.splitext(path)[0] + ".cuts.json")):
                q = T[np.isin(of, [g for g, n in enumerate(rooms) if n == c["room"]])].reshape(-1, 3)
                if not len(q):                               # (the Cathedral's halls, several groups to a box)
                    x, y, ux, uy, w, d = c["box"]; h = c["plane"]; q = np.array([(x + ux * w * i - uy * d * j, y + uy * w * i + ux * d * j, h + v) for i in (0, 1) for j in (0, 1) for v in (-25, 40)])
                out.append((q.min(0) - 2, q.max(0) + 2, float(c["plane"])))
            for t in taverns.TAVERNS.values():
                for g, n in enumerate(names):
                    if re.search(t["only"], rooms[g]): q = T[of == g].reshape(-1, 3); out.append((q.min(0) - 2, q.max(0) + 2, float(q[:, 2].max()) - 1))
            continue
        by = {}
        for g, n in enumerate(names):
            if re.search(z.get("only") or z["groups"], rooms[g] if "only" in z else n):
                by.setdefault(rooms[g] if "only" in z else g, []).append(g)
        for gs in by.values():
            q = T[np.isin(of, gs)]
            if not len(q):
                continue
            v = q.reshape(-1, 3); m, b = v.mean(0), z.get("within")
            if b and not (b[0] <= m[0] <= b[2] and b[1] <= m[1] <= b[3]):
                continue
            plane = z.get("plane")
            if plane is None:
                n_ = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]); a = np.linalg.norm(n_, axis=1); flat = np.abs(n_[:, 2]) > .9 * np.maximum(a, 1e-9)
                h = q[flat].mean(1)[:, 2]; hist, ed = np.histogram(h, np.arange(np.floor(h.min()) - 1, h.max() + 2), weights=a[flat])
                plane = ed[np.flatnonzero(hist > .7 * hist.max())[0]] + .5 + z["up"]
            out.append((v.min(0) - 2, v.max(0) + 2, float(plane)))
    return out


def hidden(job):
    """Of the lamps round each place a model stands, those it hides: [(continent, lamp, where its light comes out and how much,
    or None, the close-up that opens its room and how far down the lamp must come to be in it, or None)]; and those in its
    opened rooms that it does not hide, "clear"."""
    path, places, lean, (city, zones) = job
    T, of, names = model(path); out = []
    if not len(T):
        return out
    lo, hi = T.reshape(-1, 3).min(0) - 1, T.reshape(-1, 3).max(0) + 1; open_ = cuts(zones, path, T, of, names) if zones else []
    for M, at, lamps in places:
        size = np.linalg.norm(M[0]); back = np.linalg.inv(M); seen = Seen(T, back @ np.array([0, -np.sin(lean), np.cos(lean)]))
        for c, i, p in lamps:
            q = back @ (p - at)
            if (q < lo).any() or (q > hi).any():
                continue
            hits = [seen.over(q + r / size) for r in ROUND]
            if sum(len(h[0]) == 0 for h in hits) >= 2:   # (hidden by none of it; but which opened room it is in, if the land is over it)
                room = any((q > a).all() and (q[:2] < b[:2]).all() and q[2] < plane for a, b, plane in open_)
                if room:
                    out.append((c, i, "clear", (city, 0)))
                continue
            shows = None
            for a, b, plane in open_:
                if (q[:2] > a[:2]).all() and (q[:2] < b[:2]).all() and a[2] < q[2]:
                    if q[2] >= plane:                    # hung over the cut, and gone with the roof: its light still falls on the room
                        shows = (city, (q[2] - plane + 5) * size)
                    elif any((q[2] + h[1] * seen.R[2, 2] > plane - .5).all() for h in hits):
                        shows = (city, 0); break
            s = spill(T, seen, q, size); out.append((c, i, (at + M @ s[0], s[1]) if s else None, shows))
    return out
