"""The fog of war's old map (packages/map/src/fog.ts, the parchment look): the land under it drawn as a hand-inked fantasy
map, on the leaning page: tan paper, a pale sage sea with ripple lines along the coast, mountains as drawn peaks shaded
on their east side, hills as small humps, forests as little drawn trees, from the map's own heights and picture.

    python inkmap.py HEIGHTS_PNG RELIEF_JSON WORLD_TILES OUT.webp [px a tile, default 64] [x0 y0 x1 y1 grid tiles]

WORLD_TILES is the relief viewer's tile folder (relief_world): its level 5 is 64 px a grid tile, and tells forest, grass,
sand and snow apart. Drawn at twice the size and made smaller, so the ink is smooth."""
import json, math, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from lights import heights
import look

# How wooded each zone is, set by hand from what it is like in the game (0 open, 1 forest all over), and whether its trees
# are pines. Within a zone the trees stand where the map is darker than round about.
WOODS = {
    1411: 0, 1412: .15, 1413: .05, 1416: .25, 1417: .15, 1418: 0, 1419: 0, 1420: .45, 1421: .8, 1422: .35, 1423: .35,
    1424: .55, 1425: .6, 1426: .3, 1427: 0, 1428: .05, 1429: .5, 1430: .2, 1431: 1., 1432: .3, 1433: .35, 1434: 1.,
    1435: .45, 1436: .05, 1437: .3, 1438: 1., 1439: .8, 1440: 1., 1441: .1, 1442: .3, 1443: .05, 1444: .9, 1445: .3,
    1446: 0, 1447: .65, 1448: .9, 1449: .85, 1450: .65, 1451: 0, 1452: .4, 2482: .6, 2548: .3, 2652: 1.,
}
PINES = {1416, 1426, 1452, 1430, 1440, 2652}
SAND = {1413: .5, 1418: .6, 1427: .3, 1441: .7, 1443: .4, 1446: 1., 1451: 1., 1419: .3, 1411: .5}      # stippled: desert and dry ground
MARSH = {1445: 1., 1435: 1., 1437: .6}                                             # tufts of reed
SS = 2                                  # drawn at twice the size
SCALE = 1.                              # px a tile / 64: the ink's widths grow with it, so the lines keep their weight
def LW(w):
    return max(1, int(round(w * SS * SCALE)))
INK = (52, 34, 20)
HATCH = (96, 66, 40)                   # the hatching's ink, lighter, or a face went to a dark block


def leaning(up, lean, steps, *more):
    """Heights laid onto the leaning page, as fog.py lays them (a cliff's face is what stands on top of it), and what
    else is given over the same flat grid with them."""
    h, wide = up.shape; tall = int(h * lean["cos"]) + 1
    outs = [np.zeros((tall, wide), np.float32) for _ in range(1 + len(more))]; there = np.zeros((tall, wide), bool); cols = np.arange(wide)
    for r in range((h - 1) * 4):
        j, f = divmod(r, 4); f /= 4; zz = up[j] * (1 - f) + up[j + 1] * f
        vv = np.clip((j + f - zz * lean["rise"] * steps) * lean["cos"], 0, tall - 1.001).astype(int)
        for o, a in zip(outs, (up,) + more):
            o[vv, cols] = a[j] * (1 - f) + a[j + 1] * f
        there[vv, cols] = True
    for r in range(1, tall):
        for o in outs:
            o[r] = np.where(there[r], o[r], o[r - 1])
    return outs


def noise(shape, scale, seed, octaves=3):
    rng = np.random.RandomState(seed); out = np.zeros(shape, np.float32); a = 1.; t = 0.
    for k in range(octaves):
        out += look.blur(rng.rand(*shape).astype(np.float32), max(.6, scale / 2 ** k)) * a; t += a; a *= .5
    out /= t
    return np.clip((out - out.mean()) / (out.std() + 1e-6) * .17 + .5, 0, 1)


def world_picture(folder, x0, y0, x1, y1):
    """The site's own picture of the map over grid tiles x0..x1, y0..y1 at 64 px a tile: its level 5 (4 grid tiles a
    256 px tile), read out of the blocks of 4 by 4 tiles blocks.py writes (folder: relief-tiles)."""
    import io, struct
    out = Image.new("RGB", ((x1 - x0) * 64, (y1 - y0) * 64), (17, 43, 60))
    for f in (Path(folder) / "5").glob("*.bin"):
        data = f.read_bytes(); n = struct.unpack_from("<I", data, 0)[0]
        for i in range(n):
            z, tx, ty, at, size = struct.unpack_from("<5I", data, 4 + i * 20)
            if z != 5 or not (x0 // 4 - 1 <= tx <= x1 // 4 + 1 and y0 // 4 - 1 <= ty <= y1 // 4 + 1): continue
            out.paste(Image.open(io.BytesIO(data[at:at + size])).convert("RGB"), (tx * 256 - x0 * 64, ty * 256 - y0 * 64))
    return np.asarray(out).astype(np.float32) / 255


def placed(score, spacing, rng, tries=1):
    """Points over score (0..1), the best first, none nearer each other than spacing (pixels, per point)."""
    h, w = score.shape; cell = max(2, int(spacing.min())) if np.ndim(spacing) else max(2, int(spacing))
    ys, xs = np.nonzero(score > 0)
    if not len(ys): return []
    order = np.argsort(-(score[ys, xs] + rng.rand(len(ys)) * .35))
    grid = {}; out = []
    for i in order:
        y, x = ys[i], xs[i]; sp = spacing[y, x] if np.ndim(spacing) else spacing
        gx, gy = int(x // cell), int(y // cell); r = int(math.ceil(sp / cell)); ok = True
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                for (px, py, ps) in grid.get((gx + dx, gy + dy), ()):
                    if (px - x) ** 2 + (py - y) ** 2 < (max(ps, sp) * .5 + min(ps, sp) * .5) ** 2:
                        ok = False; break
                if not ok: break
            if not ok: break
        if ok:
            grid.setdefault((gx, gy), []).append((x, y, sp)); out.append((x, y))
    return out


def jagged(a, b, rough, rng, depth=4):
    """A line from a to b broken into rock: midpoint displacement, each step half as rough."""
    pts = [a, b]
    for k in range(depth):
        out = [pts[0]]
        for p, q in zip(pts, pts[1:]):
            L = math.hypot(q[0] - p[0], q[1] - p[1]); nx, ny = -(q[1] - p[1]) / (L + 1e-6), (q[0] - p[0]) / (L + 1e-6)
            o = rng.uniform(-1, 1) * rough * L * .5 ** k
            out += [((p[0] + q[0]) / 2 + nx * o, (p[1] + q[1]) / 2 + ny * o), q]
        pts = out
    return pts


def along(pts, t):
    """The point a fraction t of the way along a polyline."""
    seg = [math.hypot(q[0] - p[0], q[1] - p[1]) for p, q in zip(pts, pts[1:])]; tot = sum(seg) or 1; want = t * tot
    for (p, q), L in zip(zip(pts, pts[1:]), seg):
        if want <= L:
            f = want / (L or 1); return (p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f)
        want -= L
    return pts[-1]


def mountain(d, x, y, w, hgt, rng, paper, second=True):
    """A peak as an engraver draws one: a rocky outline, open at its foot; a main ridge down from the summit and spurs off
    it; the face turned from the light (east) shaded with close fine strokes running down the slope, broken here and
    there; a few strokes on the lit face; thin ink throughout. Some have a lower peak behind."""
    if second and rng.rand() < .4:
        sx = x + w * rng.choice([-.36, .36]); mountain(d, sx, y - hgt * .05, w * rng.uniform(.6, .78), hgt * rng.uniform(.55, .75), rng, paper, second=False)
    top = (x + rng.uniform(-.14, .14) * w, y - hgt)
    l, r = (x - w / 2 * rng.uniform(.85, 1.05), y), (x + w / 2 * rng.uniform(.85, 1.05), y)
    # each side bulges out at a shoulder, so the peak is a mass of rock and not a spike
    ls = (x - w * rng.uniform(.24, .34), y - hgt * rng.uniform(.38, .55)); rs = (x + w * rng.uniform(.22, .32), y - hgt * rng.uniform(.34, .5))
    left = jagged(top, ls, .14, rng, 3) + jagged(ls, l, .14, rng, 3)[1:]; right = jagged(top, rs, .14, rng, 3) + jagged(rs, r, .14, rng, 3)[1:]
    d.polygon(left[::-1] + right[1:], fill=paper)
    # the main ridge, from the summit down to a little east of the middle of the foot; the shaded face east of it
    foot = (x + w * rng.uniform(.02, .16), y)
    ridge = jagged(top, foot, .12, rng, 3)
    d.polygon(ridge + right[::-1], fill=tuple(int(c * .9) for c in paper))
    n = max(6, int(w / (1.25 * SS * SCALE)))
    for k in range(1, n):
        t = k / n
        if rng.rand() < .12: continue                                   # (a stroke left out here and there)
        a_ = along(ridge, t); e_ = along(right, min(1, t * rng.uniform(.92, 1.04)))
        f = rng.uniform(.7, 1.0); e2 = (a_[0] + (e_[0] - a_[0]) * f, a_[1] + (e_[1] - a_[1]) * f)
        mid = ((a_[0] + e2[0]) / 2 + rng.uniform(-.01, .01) * w, (a_[1] + e2[1]) / 2 + hgt * .02)
        d.line([a_, mid, e2], fill=(82, 56, 34), width=LW(.6))
    # spurs off the ridge on the lit face, each with a short run of shading under it
    for k in range(rng.randint(1, 3)):
        t = rng.uniform(.25, .65); s0 = along(left, t); s1 = (s0[0] + w * rng.uniform(.08, .16), s0[1] + hgt * rng.uniform(.25, .45))
        sp = jagged(s0, s1, .15, rng, 2); d.line(sp, fill=INK, width=LW(.6))
        for j in range(3):
            q = along(sp, (j + 1) / 4); d.line([q, (q[0] + w * .05, q[1] + hgt * .03)], fill=HATCH, width=LW(.5))
    if getattr(mountain, "snow", False) and second:
        snowcap(d, top, along(left, .3), along(right, .3), 1., paper)
    d.line(left, fill=INK, width=LW(1.25)); d.line(right, fill=INK, width=LW(1.25)); d.line(ridge, fill=INK, width=LW(.85))
    # the foot: a few broken strokes, not a closed line
    for k in range(rng.randint(2, 4)):
        fx = x + rng.uniform(-.45, .35) * w; d.line([(fx, y + hgt * .01), (fx + w * rng.uniform(.06, .14), y + hgt * .02)], fill=HATCH, width=LW(.55))


def snowcap(d, peak, l, r, frac, paper):
    """The top of a peak left white, its lower edge ragged."""
    a = (peak[0] + (l[0] - peak[0]) * frac, peak[1] + (l[1] - peak[1]) * frac)
    b = (peak[0] + (r[0] - peak[0]) * frac, peak[1] + (r[1] - peak[1]) * frac)
    mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2 - (b[0] - a[0]) * .12)
    d.polygon([peak, a, ((a[0] + mid[0]) / 2, (a[1] + mid[1]) / 2 + (b[0] - a[0]) * .1), mid, ((b[0] + mid[0]) / 2, (b[1] + mid[1]) / 2 + (b[0] - a[0]) * .08), b], fill=(236, 226, 204))
    d.line([a, ((a[0] + mid[0]) / 2, (a[1] + mid[1]) / 2 + (b[0] - a[0]) * .1), mid], fill=HATCH, width=LW(.8))


def tick(d, x, y, s, rng):
    """A tuft of grass: two or three short strokes."""
    for k in range(rng.randint(2, 4)):
        a = x + (k - 1) * s * .35; d.line([(a, y), (a + rng.uniform(-.15, .25) * s, y - s * rng.uniform(.5, .9))], fill=(128, 94, 58), width=LW(.7))


def reeds(d, x, y, s, rng):
    """A tuft of reeds over a short line of water."""
    d.line([(x - s * .7, y + s * .12), (x + s * .7, y + s * .12)], fill=HATCH, width=LW(.8))
    for k in range(5):
        a = x + (k - 2) * s * .22; d.line([(a, y), (a + (k - 2) * s * .08, y - s * rng.uniform(.6, 1.1))], fill=HATCH, width=LW(.7))


def town(d, x, y, s, rng, paper, big):
    """A little drawn settlement: a few houses with pitched roofs, a tower for the bigger ones, inked round."""
    n = 3 if big else 2
    for k in range(n):
        hx = x + (k - (n - 1) / 2) * s * .55 + rng.uniform(-.08, .08) * s; hw = s * rng.uniform(.32, .42); hh = s * rng.uniform(.25, .35); hy = y + rng.uniform(-.1, .1) * s
        body = [(hx - hw / 2, hy), (hx + hw / 2, hy), (hx + hw / 2, hy - hh), (hx - hw / 2, hy - hh)]
        roof = [(hx - hw / 2 - hw * .1, hy - hh), (hx, hy - hh - hw * .55), (hx + hw / 2 + hw * .1, hy - hh)]
        d.polygon(body, fill=paper, outline=INK, width=LW(.9)); d.polygon(roof, fill=(150, 92, 58), outline=INK, width=LW(.9))
    if big:
        tx = x + s * .1; tw = s * .2; th = s * .75
        d.rectangle([tx - tw / 2, y - th, tx + tw / 2, y], fill=paper, outline=INK, width=LW(.9))
        d.polygon([(tx - tw * .7, y - th), (tx, y - th - tw * 1.2), (tx + tw * .7, y - th)], fill=(150, 92, 58), outline=INK, width=LW(.9))


def hill(d, x, y, w, rng, paper):
    """A low rounded rise in the engraver's way: an uneven outline open at its foot, its east side shaded with a few
    fine strokes."""
    hgt = w * rng.uniform(.22, .32); pts = []
    for k in range(13):
        t = k / 12; a = math.pi * (1 - t)
        pts.append((x + math.cos(a) * w / 2, y - math.sin(a) ** .8 * hgt * rng.uniform(.9, 1.08)))
    d.polygon(pts, fill=paper)
    for k in range(4):
        t = .55 + k * .1; p_ = pts[int(t * 12)]; d.line([p_, (p_[0] - w * .04, p_[1] + hgt * .45)], fill=(82, 56, 34), width=LW(.55))
    d.line(pts[1:-1], fill=INK, width=LW(.9))


def tree(d, x, y, s, rng, kind, paper):
    """A little drawn tree: a round crown (or a pine), shaded on its east side, on a short trunk."""
    if kind == "pine":
        pts = [(x, y - s * 1.5), (x - s * .55, y - s * .1), (x + s * .55, y - s * .1)]
        d.polygon(pts, fill=tuple(int(c * .9) for c in paper)); d.line(pts + [pts[0]], fill=INK, width=LW(1))
        d.line([(x, y - s * .1), (x, y + s * .25)], fill=INK, width=LW(1)); return
    # a crown of three lobes, the east one in shade
    r = s * rng.uniform(.34, .42)
    d.line([(x, y - r * .3), (x, y + s * .35)], fill=INK, width=LW(1))
    lobes = [(x - r * .75, y - r * 1.0), (x + r * .75, y - r * 1.0), (x, y - r * 1.9)]
    shade = tuple(int(c * .78) for c in paper)
    for k, (lx, ly) in enumerate(lobes):
        d.ellipse([lx - r, ly - r, lx + r, ly + r], fill=shade if k == 1 else paper)
    for lx, ly in lobes:
        d.arc([lx - r, ly - r, lx + r, ly + r], 0, 360, fill=INK, width=LW(1))
    for k, (lx, ly) in enumerate(lobes):      # (the lines inside the crown hidden again: only its outline is inked)
        rr = r * .78; d.ellipse([lx - rr, ly - rr, lx + rr, ly + rr], fill=shade if k == 1 else paper)


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); lean = w["lean"]; steps = lean["steps"]
    px = int(sys.argv[5]) if len(sys.argv) > 5 else 64
    SCALE = px / 64
    flat = heights(sys.argv[1], lean); zf = np.maximum(flat, 0)
    # how far the land stands over the land round it, near and wide, worked out flat (on the leaning page cliffs are steps)
    near_ = zf - look.blur(zf, 6); wide_ = zf - look.blur(zf, 26)
    import playable
    h_, w_ = flat.shape; of = {z_["id"]: z_["c"] for z_ in w["zones"]}
    wood_f = np.zeros_like(flat); pine_f = np.zeros_like(flat); sand_f = np.zeros_like(flat); marsh_f = np.zeros_like(flat)
    fields = {}
    for zid in set(WOODS) | set(SAND) | set(MARSH):
        if zid not in of: continue
        f_ = playable.field(of[zid], -17, -6, -17 + w_ // steps, -6 + h_ // steps, steps, only=zid)      # (the maps' own grid, whose corner the picture's is: as mists.py)
        fields[zid] = np.pad(f_, ((0, max(0, h_ - f_.shape[0])), (0, max(0, w_ - f_.shape[1]))))[:h_, :w_]
    for zid, f_ in fields.items():
        wood_f = np.maximum(wood_f, f_ * WOODS.get(zid, 0)); sand_f = np.maximum(sand_f, f_ * SAND.get(zid, 0)); marsh_f = np.maximum(marsh_f, f_ * MARSH.get(zid, 0))
        if zid in PINES: pine_f = np.maximum(pine_f, f_)
    zed, stand, broad, wood, pine, sand, marsh = leaning(flat, lean, steps, look.blur(np.maximum(near_, 0), 1.5), look.blur(wide_, 4), look.blur(wood_f, 3), pine_f, look.blur(sand_f, 3), look.blur(marsh_f, 3))
    tall, wide = zed.shape
    gx0, gy0, gx1, gy1 = (int(a) for a in sys.argv[6:10]) if len(sys.argv) > 9 else (0, 0, int(math.ceil(wide / steps)), int(math.ceil(tall / steps)))
    k = px / steps
    # the page's data over the piece, at px a tile
    def piece(a, order=1):
        sub = a[gy0 * steps:gy1 * steps, gx0 * steps:gx1 * steps]
        im = Image.fromarray(sub.astype(np.float32), "F").resize((int(sub.shape[1] * k), int(sub.shape[0] * k)), Image.BILINEAR)
        return np.asarray(im)
    z = np.maximum(zed, 0)
    low = zed <= 0
    lowim = Image.fromarray((low * 255).astype(np.uint8)).convert("L"); ImageDraw.floodfill(lowim, (0, 0), 128)      # (a copy: on the picture that shares the array's memory it filled nothing)
    low = np.asarray(lowim) == 128                                        # (low ground joined to the open sea, from the page's corner)
    Z, ST, BR, WOOD, PINE, SAND_, MARSH_, SEA = piece(z), piece(stand), piece(broad), piece(wood), piece(pine) > .5, piece(sand), piece(marsh), piece(look.blur(low.astype(np.float32), 1.0)) > .5
    H, W = Z.shape
    pic = world_picture(sys.argv[3], gx0, gy0, gx1, gy1)      # (relief-tiles)
    pic = np.asarray(Image.fromarray((pic * 255).astype(np.uint8)).resize((W, H), Image.BILINEAR)).astype(np.float32) / 255
    rng = np.random.RandomState(4)
    # the paper and the sea, with the coast's dark rim on the land and ripple lines off it
    paper = np.array([201, 164, 108], np.float32); sea = np.array([196, 206, 186], np.float32)
    tone = 1 + (noise((H, W), 60 * px / 64, 1) - .5) * .18 + (noise((H, W), 9 * px / 64, 2) - .5) * .10 + (noise((H, W), 2, 3, 2) - .5) * .06
    def dist(inside, n):
        d_ = np.where(inside, 0., float(n)).astype(np.float32)
        for _ in range(n):
            for dy, dx, c in ((0, 1, 1), (0, -1, 1), (1, 0, 1), (-1, 0, 1), (1, 1, 1.414), (1, -1, 1.414), (-1, 1, 1.414), (-1, -1, 1.414)):
                s_ = np.full_like(d_, n); hh, ww = d_.shape
                s_[max(dy, 0):hh + min(dy, 0), max(dx, 0):ww + min(dx, 0)] = d_[max(-dy, 0):hh + min(-dy, 0), max(-dx, 0):ww + min(-dx, 0)]
                d_ = np.minimum(d_, s_ + c)
        return d_
    unit = px / 64
    # lakes and rivers: the map's own water (its dark teal) inland, drawn as the sea is
    pr, pg, pb = pic[..., 0], pic[..., 1], pic[..., 2]
    wet = (pb > pr * 1.35) & (pb > .07) & (pg > pr * 1.1) & ~SEA
    wet = look.blur(wet.astype(np.float32), .9 * unit) > .5
    WATER = SEA | wet
    # the land's shape in a light sepia wash, lit from the north-west as the map is: so the ground between the drawn marks
    # still rises and falls
    zz = look.blur(Z, 2.2 * unit); gy_, gx_ = np.gradient(zz); yards = 533.333 / px
    nx, ny = -gx_ / yards * 2.2, -gy_ / yards * 2.2
    litv = (nx * -.6 + ny * -.6 + 1) / np.sqrt(nx * nx + ny * ny + 1)
    hshade = look.blur(np.clip((litv - .85) * 2.4, -1, 1), .8 * unit) * (~WATER)
    seaf = WATER.astype(np.float32)
    def edge_at(sigma, level):
        """an ink line where the sea, softened over sigma pixels, crosses level: crisp and smooth however the coast runs"""
        m = look.blur(seaf, sigma); gy_, gx_ = np.gradient(m); gr = np.hypot(gx_, gy_) + 1e-6
        return np.clip(1.25 - np.abs(m - level) / gr / (.75 * unit), 0, 1)
    coast = edge_at(1.2 * unit, .5)
    ripple = np.maximum.reduce([edge_at(s_ * unit, lv) * a_ * SEA for s_, lv, a_ in ((3, .70, .9), (6, .78, .7), (10, .85, .45))])
    ripple = np.maximum(ripple, edge_at(2.2 * unit, .70) * .6 * (WATER & ~SEA))      # (one ripple round a lake)
    near_sea = look.blur(seaf, 10 * unit)
    col = np.where(WATER[..., None], sea, paper) * tone[..., None]
    sh = np.clip(-hshade, 0, 1)[..., None]
    col = col * (1 - .30 * sh) + np.array([120, 82, 46]) * .30 * sh + np.clip(hshade, 0, 1)[..., None] * 10
    rim = np.clip(near_sea * 2.2, 0, 1) * (~WATER)                          # the land darker towards the coast, as inked maps are
    col = col * (1 - .20 * rim[..., None]) + np.array([140, 95, 52]) * .20 * rim[..., None]
    deep = 1 - np.clip(look.blur(1 - seaf, 30 * unit) * 3, 0, 1)
    col = np.where(WATER[..., None], col * (1 - .08 * deep[..., None]), col)
    # the sea darker in a band along the coast, as an engraver's wash
    band = np.clip(look.blur(1 - seaf, 6 * unit) * 2.4, 0, 1) * seaf
    col = col * (1 - .14 * band[..., None])
    base = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).resize((W * SS, H * SS), Image.BICUBIC)
    ink_a = np.clip(np.maximum(ripple * .7, coast), 0, 1)
    inkim = Image.fromarray((ink_a * 255).astype(np.uint8)).resize((W * SS, H * SS), Image.BICUBIC)
    base = Image.composite(Image.new("RGB", base.size, INK), base, inkim); d = ImageDraw.Draw(base)
    # what each spot is, by the map's picture: forest (dark green), snow (white), or open
    r_, g_, b_ = pic[..., 0], pic[..., 1], pic[..., 2]; lum = pic @ np.array([.3, .55, .15])
    # trees: where the zone is wooded, and the map darker than round about (woods are darker than the open ground by them)
    dark = look.blur(look.blur(lum, 40 * px / 64) - lum, 2 * px / 64)
    forest = (WOOD * (.55 + dark * 6) + (noise((H, W), 14 * px / 64, 8, 2) - .5) * .5 > .55) & ~SEA
    forest = look.blur(forest.astype(np.float32), 1.5 * px / 64) > .5
    snow = PINE | ((lum > .72) & (np.abs(r_ - b_) < .08) & ~SEA)
    # mountains: where the land stands well over the land round it, bigger the more it does
    tile = px                                                             # pixels a grid tile
    mscore = np.clip((ST - 22) / 60, 0, 1) * np.clip((BR - 20) / 80, 0, 1) * (~SEA)
    msize = np.clip(.32 + BR / 260, .32, 1.15) * tile
    peaks = placed(mscore, msize * .48, rng)
    hscore = np.clip((ST - 8) / 20, 0, 1) * (mscore < .02) * (~SEA) * (~forest)
    humps = placed(hscore * (rng.rand(H, W) < .3), tile * .22, rng)
    treescore = forest.astype(np.float32) * (mscore < .2)
    fw = look.blur(forest.astype(np.float32), 1.2 * unit)[..., None]      # (a light wash under the woods, so they read as a mass)
    wash_ = np.asarray(base.resize((W, H), Image.BILINEAR)).astype(np.float32)
    wash_ = wash_ * (1 - .12 * fw) + np.array([110, 96, 52]) * .12 * fw
    base.paste(Image.fromarray(np.clip(wash_, 0, 255).astype(np.uint8)).resize(base.size, Image.BICUBIC)); d = ImageDraw.Draw(base)
    col = np.asarray(Image.fromarray(np.clip(wash_, 0, 255).astype(np.uint8))).astype(np.float32)
    trees = placed(treescore, tile * .062, rng)
    open_ = (~WATER) & (~forest) & (mscore < .02)
    sandy = np.clip(SAND_, 0, 1) * open_
    ticks = placed((open_ & (SAND_ < .3) & (MARSH_ < .3) & (rng.rand(H, W) < .004)).astype(np.float32), tile * .30, rng)
    tufts = placed(((MARSH_ > .3) * open_ * (rng.rand(H, W) < .03)).astype(np.float32), tile * .22, rng)
    # towns: the map's own (relief.json's places of kind town), on the leaning page by the land's height there
    towns = []
    for pl in w["places"]:
        if pl.get("kind") != "town" or str(pl["c"]) not in w["continents"]: continue
        d0 = w["continents"][str(pl["c"])]; gx = 32 - pl["y"] / 533.333 + d0["dx"]; gyf = 32 - pl["x"] / 533.333 + d0["dy"]
        zf_ = float(flat[int(np.clip(gyf * steps, 0, h_ - 1)), int(np.clip(gx * steps, 0, w_ - 1))])
        gy = (gyf - max(zf_, 0) * lean["rise"]) * lean["cos"]
        X_, Y_ = (gx - gx0) * px, (gy - gy0) * px
        if 0 <= X_ < W and 0 <= Y_ < H: towns.append((int(X_), int(Y_), pl["text"]))
    print("mountains", len(peaks), "hills", len(humps), "trees", len(trees), "grass", len(ticks), "reeds", len(tufts), "towns", len(towns))
    # the sand stippled: dots, denser where it is sandier
    dots = (rng.rand(H, W) < .010 * sandy) & (look.blur(np.zeros_like(sandy), 1) == 0)
    for y_, x_ in zip(*np.nonzero(dots)):
        r0 = SS * SCALE * rng.uniform(.35, .6); d.ellipse([x_ * SS - r0, y_ * SS - r0, x_ * SS + r0, y_ * SS + r0], fill=HATCH)
    clear = np.zeros((H, W), bool)                                       # (round each town the marks give way)
    for x_, y_, _ in towns:
        clear[max(0, y_ - int(tile * .36)):y_ + int(tile * .10), max(0, x_ - int(tile * .32)):x_ + int(tile * .32)] = True
    things = [(y, "m", x) for x, y in peaks if not clear[y, x]] + [(y, "h", x) for x, y in humps if not clear[y, x]] + [(y, "t", x) for x, y in trees if not clear[y, x]]
    things += [(y, "g", x) for x, y in ticks if not clear[y, x]] + [(y, "r", x) for x, y in tufts if not clear[y, x]] + [(y, "c", x) for x, y, _ in towns]
    things.sort()                                                         # from the north: what stands south overlaps
    for y, what, x in things:
        X, Y = x * SS, y * SS; pc = tuple(int(c) for c in col[y, x])
        if what == "m":
            wd = msize[y, x] * SS * rng.uniform(.85, 1.15); mountain.snow = bool(Z[y, x] > 420 or (snow[y, x] and Z[y, x] > 150))
            mountain(d, X, Y + wd * .22, wd, wd * rng.uniform(.42, .62), rng, pc)
        elif what == "h":
            hill(d, X, Y, tile * .17 * SS * rng.uniform(.8, 1.2), rng, pc)
        elif what == "t":
            tree(d, X, Y, tile * .085 * SS * rng.uniform(.8, 1.25), rng, "pine" if snow[y, x] or Z[y, x] > 250 else "round", pc)
        elif what == "g":
            tick(d, X, Y, tile * .045 * SS, rng)
        elif what == "r":
            reeds(d, X, Y, tile * .06 * SS, rng)
        else:
            town(d, X, Y, tile * .30 * SS, rng, pc, rng.rand() < .45)
    out = base.resize((W, H), Image.LANCZOS)
    # aged: foxing and a few stains over all of it, ink and all
    a = np.asarray(out).astype(np.float32)
    stain = look.blur((noise((H, W), 120 * px / 64, 5, 2) > .70).astype(np.float32), 18 * px / 64)
    fox = look.blur((rng.rand(H, W) > .9993).astype(np.float32), 2.5 * px / 64) * 40
    a *= (1 - .10 * np.clip(stain, 0, 1) - .12 * np.clip(fox, 0, 1))[..., None]
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(sys.argv[4], quality=90, method=6)
    print("wrote", sys.argv[4], (W, H))
