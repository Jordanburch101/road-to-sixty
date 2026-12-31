"""The real map turned into parchment by filters alone (prototypes for the fog of war's look, #373): no drawn marks, only
the map's own picture toned, inked by its own edges, washed, hatched by its own darkness, on aged paper.

    python parchfx.py RELIEF_TILES OUT_FOLDER [level, default 6] [x0 y0 x1 y1 grid tiles]

Writes a.png ... e.png, one a treatment, and sheet.png beside each other, then f.png ... i.png and sheet2.png, round two. Level 6 is 128 px a grid tile."""
import io, math, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import look


def picture(folder, level, x0, y0, x1, y1):
    """The site's picture of the map over grid tiles x0..x1, y0..y1, at one of its levels (blocks.py's files)."""
    per = 2 ** (level - 3)                       # 256 px tiles a grid tile is 1/per of... : level 5 has 4 grid tiles a tile
    span = 4 * 2 ** (5 - level)                  # grid tiles a 256 px tile
    px = 256 / span
    out = Image.new("RGB", (int((x1 - x0) * px), int((y1 - y0) * px)), (17, 43, 60))
    for f in (Path(folder) / str(level)).glob("*.bin"):
        data = f.read_bytes(); n = struct.unpack_from("<I", data, 0)[0]
        for i in range(n):
            z, tx, ty, at, size = struct.unpack_from("<5I", data, 4 + i * 20)
            if z != level or not (x0 / span - 1 <= tx <= x1 / span + 1 and y0 / span - 1 <= ty <= y1 / span + 1): continue
            out.paste(Image.open(io.BytesIO(data[at:at + size])).convert("RGB"), (int(tx * 256 - x0 * px), int(ty * 256 - y0 * px)))
    return np.asarray(out).astype(np.float32) / 255, px


def noise(shape, scale, seed, octaves=3):
    rng = np.random.RandomState(seed); out = np.zeros(shape, np.float32); a = 1.; t = 0.
    for k in range(octaves):
        out += look.blur(rng.rand(*shape).astype(np.float32), max(.6, scale / 2 ** k)) * a; t += a; a *= .5
    out /= t
    return np.clip((out - out.mean()) / (out.std() + 1e-6) * .17 + .5, 0, 1)


def paper(shape, u, seed=1, fine=True):
    """Aged paper's unevenness: mottle at three sizes, fibres, foxing, a few broad stains (1 is plain paper)."""
    h, w = shape; rng = np.random.RandomState(seed)
    t = 1 + (noise(shape, 70 * u, seed) - .5) * .20 + (noise(shape, 12 * u, seed + 1) - .5) * .10
    if fine:      # (grain a pixel wide: left out of the print, whose pixels close by are the screen's several, the shader's own grain there)
        t += (noise(shape, 1.5, seed + 2, 2) - .5) * .07
        fib = look.blur(rng.rand(h, w).astype(np.float32), .6)
        t *= 1 + (fib - .5) * .05
    stain = look.blur((noise(shape, 140 * u, seed + 3, 2) > .70).astype(np.float32), 22 * u)
    fox = look.blur((rng.rand(h, w) > .9994).astype(np.float32), 2.5 * u) * 40
    return t * (1 - .12 * np.clip(stain, 0, 1)) * (1 - .07 * np.clip(fox, 0, 1))      # (foxing light: dark, it read as burnt holes)


def gradient_map(v, stops):
    """v (0..1) through colour stops [(at, (r, g, b)), ...]."""
    out = np.zeros(v.shape + (3,), np.float32); at = [s[0] for s in stops]; cols = np.array([s[1] for s in stops], np.float32) / 255
    for c in range(3):
        out[..., c] = np.interp(v, at, cols[:, c])
    return out


def xdog(lum, s1, k=1.6, p=22., eps=.0, phi=60.):
    """Lines where the picture's light changes, as a pen would draw them (extended difference of Gaussians): 1 paper, 0 ink."""
    g1, g2 = look.blur(lum, s1), look.blur(lum, s1 * k)
    d = (1 + p) * g1 - p * g2
    return np.where(d >= eps, 1., 1 + np.tanh(phi * (d - eps))).astype(np.float32)


def kuwahara(img, r):
    """A painterly smoothing: each pixel takes the mean of whichever of its four quarter windows is the most even."""
    lum = img @ np.array([.3, .55, .15], np.float32)
    def boxmean(a):
        k = 2 * r + 1; c = np.cumsum(np.cumsum(np.pad(a, ((r + 1, r), (r + 1, r)), mode="edge"), 0), 1)
        return (c[k:, k:] - c[:-k, k:] - c[k:, :-k] + c[:-k, :-k]) / (k * k)
    m, m2 = boxmean(lum), boxmean(lum * lum); var = m2 - m * m
    cm = [boxmean(img[..., c]) for c in range(3)]
    best = None; bestv = None
    for dy, dx in ((-r, -r), (-r, r), (r, -r), (r, r)):
        sh = lambda a: np.roll(np.roll(a, dy // 2, 0), dx // 2, 1)
        v = sh(var); col = np.stack([sh(c) for c in cm], -1)
        if best is None: best, bestv = col, v
        else:
            take = v < bestv; best = np.where(take[..., None], col, best); bestv = np.where(take, v, bestv)
    return best


def print_look(folder, level, box, seed=1):
    """Treatment F, the one picked: the map's picture toned as an old sepia print, the zones' own brightness mostly taken
    out (each spot against the land round it), the coast's dark rim on the land, the sea a pale sage wash with a darker
    band along the coast and an inked coastline, on aged paper. RGBA: its alpha is the paper, clear over the open sea."""
    img, px = picture(folder, level, *box); u = px / 64; H, W = img.shape[:2]
    lum = img @ np.array([.3, .55, .15], np.float32); del_ = None
    r_, g_, b_ = img[..., 0], img[..., 1], img[..., 2]
    sea = ((b_ > r_ * 1.25) & (b_ > g_ * .95) & (lum < .35))
    # (and the pale still fog painted on the sea round Zephras Isle: bluish white where the land's heights say open
    # sea, the fog's own land.webp beside the tiles; a beach is yellow, and stays land)
    lw = Path(folder).parent / "relief-live" / "explore" / "land.webp"
    if lw.exists():
        dry = np.asarray(Image.open(lw))[..., 3].astype(np.float32) / 255
        x0, y0 = box[0], box[1]
        ys = np.clip(((y0 + (np.arange(H) + .5) / px) * 32).astype(int), 0, dry.shape[0] - 1)
        xs = np.clip(((x0 + (np.arange(W) + .5) / px) * 32).astype(int), 0, dry.shape[1] - 1)
        low = Image.fromarray(np.where(dry < .5, 255, 0).astype(np.uint8)).convert("L"); ImageDraw.floodfill(low, (0, 0), 128)
        opened = (np.asarray(low) == 128).astype(np.float32)      # (the open sea only: low land walled in is land)
        wet = look.blur(opened[np.ix_(ys, xs)], 2 * u) > .6
        sea |= wet & (b_ >= r_ * .98)
    sea = look.blur(sea.astype(np.float32), 2 * u) > .5
    del img, r_, g_, b_
    seaf = sea.astype(np.float32); landw = 1 - seaf
    pap = paper((H, W), u, seed, fine=False)
    PAPER = [(0, (60, 38, 20)), (.28, (118, 82, 46)), (.55, (182, 140, 88)), (.8, (214, 180, 126)), (1, (232, 206, 158))]
    land_l = np.where(sea, np.median(lum[~sea]) if (~sea).any() else .4, lum)
    eq = np.clip((land_l - np.percentile(land_l, 3)) / (np.percentile(land_l, 99) - np.percentile(land_l, 3) + 1e-6), 0, 1)
    r = 40 * u; wsum = np.maximum(look.blur(landw, r), 1e-3)
    m = look.blur(lum * landw, r) / wsum
    sd = np.sqrt(np.maximum(look.blur((lum - m) ** 2 * landw, r) / wsum, 1e-5))
    L1 = np.clip(.5 + (lum - m) / (sd * 4.0), 0, 1); del m, sd, wsum
    v = L1 * .7 + np.minimum(eq, .7) * .3; del L1, eq                  # (the snow and the sand's own brightness capped,
    v = v - .12 * np.clip((v - .62) / .38, 0, 1) ** 2                  # and the palest tones eased: they bleached flat)
    col = gradient_map(np.clip(.22 + v * .73, 0, 1), PAPER) * pap[..., None]
    rim = np.clip(look.blur(seaf, 6 * u) * 2.2, 0, 1) * landw
    col = col * (1 - .35 * rim[..., None]) + np.array([.42, .27, .14], np.float32) * .35 * rim[..., None]
    band = np.clip(look.blur(landw, 7 * u) * 2.4, 0, 1) * seaf
    sc = (np.array([186, 196, 172], np.float32) / 255) * pap[..., None] * (1 - .18 * band[..., None])
    col = np.where(sea[..., None], sc, col)
    coast = np.clip(1 - np.abs(look.blur(seaf, 1.2 * u) - .5) * 5, 0, 1)
    col = col * (1 - .85 * coast[..., None]) + np.array([.22, .14, .08], np.float32) * .85 * coast[..., None]
    # the paper covers the land and its lakes; the open sea (the water joined to the picture's edge) is left clear, for
    # the map's own sea to show round it, the inked coastline the sheet's edge
    low = Image.fromarray(np.where(sea, 255, 0).astype(np.uint8)).convert("L")
    for x, y in ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)):
        if low.getpixel((x, y)) == 255: ImageDraw.floodfill(low, (x, y), 128)
    opened = (np.asarray(low) == 128).astype(np.float32)
    bo = look.blur(opened, 1.2 * u)
    alpha = 1 - np.clip((bo - .70) / .15, 0, 1)
    return (np.clip(np.concatenate([col, alpha[..., None]], -1), 0, 1) * 255).astype(np.uint8)


if __name__ == "__main__" and len(sys.argv) > 2 and sys.argv[1] == "--print":
    # python parchfx.py --print RELIEF_TILES OUT.webp level x0 y0 x1 y1
    a = print_look(sys.argv[2], int(sys.argv[4]), tuple(float(v) for v in sys.argv[5:9]))
    Image.fromarray(a, "RGBA").save(sys.argv[3], quality=88, method=6, exact=True); print("wrote", sys.argv[3], a.shape[1], a.shape[0]); sys.exit()

if __name__ == "__main__":
    folder, out = sys.argv[1], Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
    level = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    x0, y0, x1, y1 = (float(a) for a in sys.argv[4:8]) if len(sys.argv) > 7 else (72, 28, 88, 40)
    img, px = picture(folder, level, x0, y0, x1, y1); u = px / 64
    H, W = img.shape[:2]
    lum = img @ np.array([.3, .55, .15], np.float32)
    r_, g_, b_ = img[..., 0], img[..., 1], img[..., 2]
    sea = look.blur(((b_ > r_ * 1.25) & (b_ > g_ * .95) & (lum < .35)).astype(np.float32), 2 * u) > .5
    seaf = sea.astype(np.float32)
    coast = np.clip(1 - np.abs(look.blur(seaf, 1.2 * u) - .5) * 5, 0, 1)
    pap = paper((H, W), u)
    PAPER = [(0, (60, 38, 20)), (.28, (118, 82, 46)), (.55, (182, 140, 88)), (.8, (214, 180, 126)), (1, (232, 206, 158))]
    SEA_C = np.array([186, 196, 172], np.float32) / 255
    def sea_on(col, band=.18):
        b = np.clip(look.blur(1 - seaf, 7 * u) * 2.4, 0, 1) * seaf
        sc = SEA_C * pap[..., None] * (1 - band * b[..., None])
        col = np.where(sea[..., None], sc, col)
        return col * (1 - .85 * coast[..., None]) + np.array([.22, .14, .08]) * .85 * coast[..., None]
    land_l = np.where(sea, np.median(lum[~sea]) if (~sea).any() else .4, lum)
    eq = np.clip((land_l - np.percentile(land_l, 3)) / (np.percentile(land_l, 99) - np.percentile(land_l, 3) + 1e-6), 0, 1)

    # A: the picture toned as an old sepia print, on aged paper
    A = gradient_map(eq ** .9, PAPER) * pap[..., None]
    A = sea_on(A)
    # B: ink lines where the light changes (the pen), over a light wash of the land's tone
    lines = xdog(land_l, 1.1 * u) * xdog(land_l, 2.6 * u, p=18) ** .6
    wash = gradient_map(.55 + (look.blur(eq, 3 * u) - .5) * .7, PAPER)
    B = wash * pap[..., None] * (0.25 + .75 * lines[..., None]) + np.array([.2, .13, .07]) * (1 - lines[..., None]) * .0
    B = sea_on(B)
    # C: a watercolour: the picture smoothed into patches, a few tones, darker at their edges, granulated
    k = kuwahara(img, int(3 * u)); kl = k @ np.array([.3, .55, .15], np.float32)
    kl = np.where(sea, np.median(kl[~sea]), kl)
    q = np.round(np.clip((kl - np.percentile(kl, 3)) / (np.percentile(kl, 99) - np.percentile(kl, 3)), 0, 1) * 5) / 5
    q = look.blur(q, .8 * u)
    edge = np.clip(np.hypot(*np.gradient(q)) * 6 / u, 0, 1)
    gran = noise((H, W), 2.5 * u, 7, 2)
    C = gradient_map(np.clip(q * .8 + .18 - edge * .25 + (gran - .5) * .08, 0, 1), PAPER) * pap[..., None]
    C = sea_on(C)
    # D: an engraving: the land's darkness as parallel strokes, thicker where darker, over a pale tone
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ang = math.radians(-35); ph = (xx * math.cos(ang) + yy * math.sin(ang)) / (3.2 * u)
    wave = .5 + .5 * np.cos(ph * 2 * math.pi)
    dark = 1 - look.blur(eq, .7 * u)
    strokes = np.clip((dark * 1.15 - wave) * 5 + .5, 0, 1)
    ph2 = (xx * math.cos(-ang) + yy * math.sin(-ang)) / (3.2 * u); wave2 = .5 + .5 * np.cos(ph2 * 2 * math.pi)
    strokes = np.maximum(strokes, np.clip((dark * 1.15 - .45 - wave2) * 5 + .5, 0, 1) * (dark > .6))      # (cross-hatched in the darkest)
    base = gradient_map(np.full_like(eq, .85), PAPER)
    D = base * (1 - .78 * strokes[..., None]) + np.array([.24, .15, .08]) * .78 * strokes[..., None]
    D = D * pap[..., None]
    D = sea_on(D)
    # E: an old atlas: the sepia print softened, a fine pen line where the land breaks, hatching only in deep shade
    soft = gradient_map(np.clip(.35 + look.blur(eq, 1.5 * u) * .62, 0, 1), PAPER)
    pen = xdog(land_l, 1.0 * u, p=26, phi=40)
    shade = np.clip((.42 - look.blur(eq, 1.2 * u)) / .25, 0, 1)
    hatch = np.clip((shade * 1.1 - wave) * 4 + .5, 0, 1) * (shade > .05)
    E = soft * (1 - .55 * hatch[..., None]) + np.array([.28, .18, .10]) * .55 * hatch[..., None]
    E = E * (0.35 + .65 * pen[..., None]) * pap[..., None]
    E = sea_on(E)
    tiles = []
    for name, im in zip("abcde", (A, B, C, D, E)):
        pic = Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8)); pic.save(out / f"{name}.png"); tiles.append(pic)
    th = [t.resize((W // 3, H // 3), Image.LANCZOS) for t in tiles]
    orig = Image.fromarray((img * 255).astype(np.uint8)).resize((W // 3, H // 3), Image.LANCZOS)
    sheet = Image.new("RGB", (2 * (W // 3), 3 * (H // 3)))
    for i, t in enumerate([orig] + th):
        sheet.paste(t, ((i % 2) * (W // 3), (i // 2) * (H // 3)))
    sheet.save(out / "sheet.png")
    # Round two, all from A: the zones' own brightness taken out (each spot against the land round it), so only the land's
    # shape and texture are left, toned as a print, with the coast's dark rim on the land as inked maps have
    landw = (~sea).astype(np.float32)
    def local(v, r):
        m = look.blur(v * landw, r) / np.maximum(look.blur(landw, r), 1e-3)
        sd = np.sqrt(np.maximum(look.blur((v - m) ** 2 * landw, r) / np.maximum(look.blur(landw, r), 1e-3), 1e-5))
        return np.clip(.5 + (v - m) / (sd * 4.0), 0, 1)
    rim = np.clip(look.blur(seaf, 6 * u) * 2.2, 0, 1) * landw
    def print_(v, lo=.22, hi=.95, rimk=.35):
        c = gradient_map(np.clip(lo + v * (hi - lo), 0, 1), PAPER) * pap[..., None]
        c = c * (1 - rimk * rim[..., None]) + np.array([.42, .27, .14]) * rimk * rim[..., None]
        return sea_on(c)
    L1 = local(lum, 40 * u)
    F = print_(L1 * .7 + eq * .3)                                                   # F: evened out, a little of the zones kept
    G = print_(local(lum, 18 * u))                                                  # G: evened out more tightly: detail only
    L2 = local(look.blur(lum, .9 * u), 40 * u)
    pen2 = xdog(L2, 1.6 * u, p=14, phi=25)
    Hh = print_(L2 * .75 + eq * .25) * (0.55 + .45 * pen2[..., None])              # H: softer, a light pen where the land breaks
    shade2 = np.clip((.36 - look.blur(L1, 1.2 * u)) / .2, 0, 1)
    hatch2 = np.clip((shade2 * 1.1 - wave) * 4 + .5, 0, 1) * (shade2 > .05)
    I = print_(L1 * .7 + eq * .3, lo=.3, hi=.98)
    I = I * (1 - .5 * hatch2[..., None]) + np.array([.3, .19, .1]) * .5 * hatch2[..., None]      # I: lighter, hatched in deep shade
    tiles = []
    for name, im in zip("fghi", (F, G, Hh, I)):
        pic = Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8)); pic.save(out / f"{name}.png"); tiles.append(pic)
    th = [Image.open(out / "a.png").resize((W // 3, H // 3), Image.LANCZOS)] + [t.resize((W // 3, H // 3), Image.LANCZOS) for t in tiles]
    orig = Image.fromarray((img * 255).astype(np.uint8)).resize((W // 3, H // 3), Image.LANCZOS)
    sheet = Image.new("RGB", (2 * (W // 3), 3 * (H // 3)))
    for i, t in enumerate([orig] + th):
        sheet.paste(t, ((i % 2) * (W // 3), (i // 2) * (H // 3)))
    sheet.save(out / "sheet2.png")
    crop = Image.new("RGB", (1200, 1200))
    for i, n in enumerate("afhi"):
        crop.paste(Image.open(out / f"{n}.png").crop((700, 650, 1300, 1250)), ((i % 2) * 600, (i // 2) * 600))
    crop.save(out / "crop2.png")
    print("wrote", out, (W, H))
