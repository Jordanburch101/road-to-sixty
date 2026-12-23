"""Filling what the game leaves out: tiles with no terrain beyond the edge of its map, and sea floor with no water.

Missing tiles get terrain of our own, on a coarse field (R pixels a tile) over the whole block: the real heights carried
out from the edge (each empty cell takes the mean of its filled neighbours, again and again), falling away with the
distance from the real land and roughened by noise, so cut-off land ends in a ragged coast and the sea floor keeps
sinking out to the open sea. Their colour spreads out from the real minimap the same way. Fine noise is a function of
the world position, so neighbouring tiles always agree."""
import numpy as np
from PIL import Image
import look

R = 32                      # coarse field: pixels a tile
YARDS = 1600 / 3

def _hash(ix, iy, seed):
    h = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 2147483647) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0

def value_noise(x, y, seed):
    """Smooth noise from -1 to 1 at world positions x, y (in cells of the noise's own size)."""
    ix, iy = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    fx, fy = x - ix, y - iy
    sx, sy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = _hash(ix, iy, seed), _hash(ix + 1, iy, seed)
    c, d = _hash(ix, iy + 1, seed), _hash(ix + 1, iy + 1, seed)
    return (a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy) * 2 - 1

def fbm(x, y, octaves, seed):
    """Fractal noise: octaves of value noise, each half the size and half the strength."""
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + value_noise(x * 2 ** o, y * 2 ** o, seed + o) * amp
        norm += amp
        amp *= 0.5
    return total / norm

def _shift(a, dy, dx):
    """a moved dy down and dx right, with zeros coming in at the edges (np.roll would wrap them round)."""
    out = np.zeros_like(a)
    h, w = a.shape[:2]
    out[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = a[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return out

def _fill(field, known, steps):
    """Each unknown cell takes the mean of its known neighbours, step by step outwards; returns the field and how many
    steps out each cell is (0 for known)."""
    f = np.where(known[..., None] if field.ndim == 3 else known, field, 0.0).astype(np.float64)
    k = known.astype(np.float64)
    dist = np.where(known, 0, -1).astype(np.int32)
    for step in range(1, steps + 1):
        if k.all(): break
        s = sum(_shift(f * k[..., None] if f.ndim == 3 else f * k, dy, dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx)
        n = sum(_shift(k, dy, dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx)
        grow = (k == 0) & (n > 0)
        if f.ndim == 3:
            f = np.where(grow[..., None], s / np.maximum(n, 1)[..., None], f)
        else:
            f = np.where(grow, s / np.maximum(n, 1), f)
        dist = np.where(grow, step, dist)
        k = np.where(grow, 1.0, k)
    dist = np.where(dist < 0, steps, dist)
    return f, dist

class Bounds:
    """The made-up terrain for the block x0..x1, y0..y1 of grid tiles (plus margin), from tile(at) -> real data or None."""
    def __init__(self, tile, x0, y0, x1, y1, margin=4, P=None):
        self.P = P = dict(DEFAULTS, **(P or {}))
        self.x0, self.y0 = x0 - margin, y0 - margin
        w, h = x1 - x0 + 2 * margin, y1 - y0 + 2 * margin
        H = np.full((h * R, w * R), np.nan); C = np.full((h * R, w * R, 3), np.nan)
        FLAT = np.zeros((h * R, w * R), bool); PLAIN = np.zeros((h * R, w * R), bool)
        for j in range(h):
            for i in range(w):
                t = tile((self.x0 + i, self.y0 + j))
                if not t: continue
                hh, ww, kk, mini = t
                H[j * R:(j + 1) * R, i * R:(i + 1) * R] = hh[:128:128 // R, :128:128 // R]
                grow = lambda a: np.repeat(np.repeat(a, R // 16, 0), R // 16, 1)
                FLAT[j * R:(j + 1) * R, i * R:(i + 1) * R] = grow(placeholder(hh, mini))
                PLAIN[j * R:(j + 1) * R, i * R:(i + 1) * R] = grow(plain(mini))
                small = np.asarray(Image.fromarray(mini).resize((R, R), Image.BOX)).astype(np.float64)
                dark = small.max(2) < 14                      # the game's black: no colour to go on
                small[dark] = np.nan
                C[j * R:(j + 1) * R, i * R:(i + 1) * R] = small
        tiles = ~np.isnan(H)
        self.real, self.flat = tiles, FLAT
        known = tiles & ~FLAT
        C[PLAIN] = np.nan
        steps = margin * R + R
        fill, dist = _fill(np.nan_to_num(H), known, steps)
        gy, gx = np.mgrid[0:h * R, 0:w * R]
        wx, wy = self.x0 + gx / R, self.y0 + gy / R          # grid tiles
        yd = dist * YARDS / R
        rough = fbm(wx * P["coast_scale"], wy * P["coast_scale"], 5, 11) * P["coast_rough"]
        made = fill * np.exp(-yd / P["fade"]) - yd * P["sink"] + rough * (1 - np.exp(-yd / 120))
        inside = fill + rough * P["inside_rough"] * (1 - np.exp(-yd / 60))     # placeholder ground: hills carried in, no sea
        self.H = np.where(known, H, np.where(FLAT, inside, made))
        cknown = ~np.isnan(C).any(2)
        cfill, _ = _fill(np.nan_to_num(C), cknown, steps)
        self.C = np.clip(cfill, 0, 255)

    def coarse(self, field, at):
        i, j = at[0] - self.x0, at[1] - self.y0
        return field[j * R:(j + 1) * R + 1, i * R:(i + 1) * R + 1] if field.ndim == 2 else field[j * R:(j + 1) * R, i * R:(i + 1) * R]

    def mend(self, at, t):
        """A real tile with its placeholder mended: colour spread in where the minimap is plain, heights made up where
        it is flat as well, each blended in at its edges."""
        h, w, k, mini = t
        flat, flatc = placeholder(h, mini), plain(mini)
        if not flatc.any(): return h, w, k, mini
        P = self.P
        def soft(mask, n, s):
            m = look.blur(np.repeat(np.repeat(mask.astype(np.float32), n, 0), n, 1), s)
            return m
        if flat.any():
            sh = np.pad(soft(flat, 8, 3), ((0, 1), (0, 1)), mode="edge")
            made = look.up(self.coarse(self.H, at).astype(np.float32), 128 / R)[:129, :129]
            gy, gx = np.mgrid[0:129, 0:129]
            made = made + fbm((at[0] + gx / 128) * P["fine_scale"], (at[1] + gy / 128) * P["fine_scale"], 4, 23) * P["fine_rough"]
            h = (h * (1 - sh) + made * sh).astype(np.float32)
        col = np.asarray(Image.fromarray(self.coarse(self.C, at).astype(np.uint8)).resize((512, 512), Image.BICUBIC)).astype(np.float32)
        gy, gx = np.mgrid[0:512, 0:512]
        grain = fbm((at[0] + gx / 512) * 40, (at[1] + gy / 512) * 40, 3, 5)
        col = col * (1 + grain[..., None] * P["grain"])
        sc = soft(flatc, 32, 10)[..., None]
        mini = np.clip(mini * (1 - sc) + col * sc, 0, 255).astype(np.uint8)
        return h, w, k, mini

    def tile(self, at):
        """A made-up tile at a grid place with no terrain: heights (129 x 129), water (sea level), kinds, minimap."""
        P = self.P
        c = self.coarse(self.H, at)
        if c.shape != (R + 1, R + 1):
            c = np.pad(c, ((0, R + 1 - c.shape[0]), (0, R + 1 - c.shape[1])), mode="edge")
        h = look.up(c.astype(np.float32), 128 / R)[:129, :129]
        gy, gx = np.mgrid[0:129, 0:129]
        wx, wy = at[0] + gx / 128, at[1] + gy / 128
        h = h + fbm(wx * P["fine_scale"], wy * P["fine_scale"], 4, 23) * P["fine_rough"]
        water = np.zeros((128, 128), np.float32)              # the sea, at its level, over every made-up cell
        kinds = np.full((128, 128), 2, np.uint16)
        col = self.coarse(self.C, at).astype(np.uint8)
        mini = np.asarray(Image.fromarray(col).resize((512, 512), Image.BICUBIC)).astype(np.float32)
        gy, gx = np.mgrid[0:512, 0:512]
        grain = fbm((at[0] + gx / 512) * 40, (at[1] + gy / 512) * 40, 3, 5)
        mini = np.clip(mini * (1 + grain[..., None] * P["grain"]), 0, 255).astype(np.uint8)
        return h.astype(np.float32), water, kinds, mini

DEFAULTS = dict(inside_rough=0.8, fade=420, sink=0.05, coast_scale=1.6, coast_rough=38, fine_scale=9, fine_rough=6, grain=0.12)

CHUNK = 8                  # height cells in one of the game's terrain chunks (33.3 yards)

def plain(mini):
    """Chunks whose minimap is painted one plain colour, with none of the fine texture real ground has (under 1.5 of
    detail, against 2 or more for real ground and 3 to 20 for a city): the game's placeholder colour. 16 x 16."""
    m = mini.astype(np.float32).mean(2)
    detail = np.abs(m - look.blur(m, 2))
    return detail.reshape(16, 32, 16, 32).mean((1, 3)) < 1.5

def placeholder(h, mini):
    """Placeholder ground: plain colour and flat as well (under a yard from lowest to highest in the chunk), above the
    sea. Its heights are made up too; plain chunks with real hills keep them. 16 x 16."""
    c = h[:128, :128].reshape(16, CHUNK, 16, CHUNK)
    flat = (c.max((1, 3)) - c.min((1, 3))) < 1.0
    level = c.mean((1, 3))
    # Terraces: flat chunks beside flat chunks at another level, in steps no real slope makes.
    step = np.zeros_like(flat)
    for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
        nf = np.roll(np.roll(flat, dy, 0), dx, 1); nl = np.roll(np.roll(level, dy, 0), dx, 1)
        step |= nf & (np.abs(nl - level) > 3)
    return flat & (level > 0.5) & (plain(mini) | step)

def seam_lines(h, mini, run=4, reach=3):
    """The game's placeholder walls: straight lines along its chunk grid, four chunks or more in a row. Real ground
    jumps at a chunk's edge now and then (a cliff, a coast), never in a long straight line. h is (n + 1) x (n + 1)
    height cells starting on a chunk corner, mini n * 4 pixels square, so a block of tiles works and lines along the
    tiles' own edges are found. Returns two masks of h's shape, over the band either side of each line, reach cells
    wide: colour, where the minimap jumps (its copied strips and squares), and height, where the height jumps along the
    same line as the colour (a terrace's wall) and no water is near (a real coast is often straight for a while)."""
    n = h.shape[0] - 1
    c = mini.astype(np.float32).mean(2)
    dx, dy = np.abs(np.diff(h, axis=1)), np.abs(np.diff(h, axis=0))
    usual = np.median(np.concatenate([dx.ravel(), dy.ravel()])) + 0.3
    cx, cy = np.abs(np.diff(c, axis=1)), np.abs(np.diff(c, axis=0))
    cus = np.median(np.concatenate([cx.ravel(), cy.ravel()])) + 1
    pieces_n = n // CHUNK
    colour, height = np.zeros(h.shape, bool), np.zeros(h.shape, bool)
    def band(mask, vertical, g, i, j):
        a0, z = i * CHUNK, j * CHUNK + 1
        if vertical: mask[a0:z, max(g - reach, 0):g + reach + 1] = True
        else: mask[max(g - reach, 0):g + reach + 1, a0:z] = True
    def runs(pieces):
        i = 0
        while i < pieces_n:
            if not pieces[i]: i += 1; continue
            j = i
            while j < pieces_n and pieces[j]: j += 1
            if j - i >= run: yield i, j
            i = j
    for b in range(1, pieces_n):
        g, p = b * CHUNK, b * CHUNK * 4
        for vertical in (True, False):
            # A wall's jump is far bigger than the jumps just beside the line: comparing with those, not with the
            # tile's usual jump, keeps rough ground (which jumps everywhere, grid lines included) out.
            if vertical:
                hj = [dx[i * 8:i * 8 + 8, g - 1].mean() > 3 * (np.mean([dx[i * 8:i * 8 + 8, g - 1 + o].mean() for o in (-3, -2, 2, 3)]) + 0.2)
                      and dx[i * 8:i * 8 + 8, g - 1].mean() / usual > 3 for i in range(pieces_n)]
                cj = [cx[i * 32:i * 32 + 32, p - 1].mean() > 3 * (np.mean([cx[i * 32:i * 32 + 32, p - 1 + o].mean() for o in (-6, -3, 3, 6)]) + 0.5)
                      for i in range(pieces_n)]
            else:
                hj = [dy[g - 1, i * 8:i * 8 + 8].mean() > 3 * (np.mean([dy[g - 1 + o, i * 8:i * 8 + 8].mean() for o in (-3, -2, 2, 3)]) + 0.2)
                      and dy[g - 1, i * 8:i * 8 + 8].mean() / usual > 3 for i in range(pieces_n)]
                cj = [cy[p - 1, i * 32:i * 32 + 32].mean() > 3 * (np.mean([cy[p - 1 + o, i * 32:i * 32 + 32].mean() for o in (-6, -3, 3, 6)]) + 0.5)
                      for i in range(pieces_n)]
            for i, j in runs(cj):
                band(colour, vertical, g, i, j)
            for i, j in runs([a and b_ for a, b_ in zip(hj, cj)]):
                band(height, vertical, g, i, j)
    return colour, height

def smooth_over(field, mask, steps):
    """field with the masked part filled in from around it (each cell the mean of its filled neighbours), then
    softened so no edge shows."""
    f, _ = _fill(field, ~mask, max(steps, 4 * max(mask.shape)))     # (it stops once every cell is filled)
    soft = look.blur(mask.astype(np.float32), 2)
    blurred = look.blur(f, 3) if f.ndim == 2 else np.stack([look.blur(f[..., i], 3) for i in range(f.shape[2])], 2)
    return field * (1 - soft[..., None] if f.ndim == 3 else 1 - soft) + blurred * (soft[..., None] if f.ndim == 3 else soft)

def melt_walls(H, M, at, P, W=None):
    """Melts the placeholder walls of a block (heights H, minimap M, water W, its top left tile at): the band either side
    of each wall is filled in from the ground around it, the heights roughened by noise of the world's position."""
    colour, height = seam_lines(H, M)
    if W is not None:
        wet = np.zeros(H.shape, bool); wet[:-1, :-1] = ~np.isnan(W)
        near = look.blur(wet.astype(np.float32), 6) > 0.01
        height &= ~near
    if height.any():
        gy, gx = np.mgrid[0:H.shape[0], 0:H.shape[1]]
        rough = fbm((at[0] + gx / 128) * P["fine_scale"], (at[1] + gy / 128) * P["fine_scale"], 4, 31) * P["fine_rough"] * 0.5
        H = (smooth_over(H.astype(np.float64), height, 12) + rough * look.blur(height.astype(np.float32), 2)).astype(np.float32)
    if colour.any():
        n = M.shape[0] // 4
        wm = np.asarray(Image.fromarray(colour[:n, :n].astype(np.uint8) * 255).resize(M.shape[1::-1], Image.NEAREST)) > 0
        M = np.clip(smooth_over(M.astype(np.float64), wm, 48), 0, 255).astype(np.uint8)
    return H, M

def sea_floor(h, w, kinds, mini=None):
    """The game gives no water over some sea floor (its black squares): ground under the sea's level with no liquid,
    where the minimap is dark too, becomes sea there. A deep basin the minimap paints as land stays land."""
    hh = h[:128, :128]
    dry = np.isnan(w) & (hh < -1)
    if mini is not None:
        dark = np.asarray(Image.fromarray(mini).resize((128, 128), Image.BOX)).max(2) < 30
        dry &= dark
    w = np.where(dry, 0.0, w).astype(np.float32)
    kinds = np.where(dry & (kinds == 0), 2, kinds).astype(np.uint16)
    return w, kinds
