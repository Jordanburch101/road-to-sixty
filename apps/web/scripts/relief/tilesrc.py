"""A block of the snapshot's tiles with a margin of one tile all round, for a quick look."""
import io, numpy as np, adt, bounds
from PIL import Image
import cont
folder, DX, DY = cont.MAP, cont.DX, cont.DY
ids = adt.wdt_ids(folder)
def sunk(h, w, k):
    """A tile nearly all sea whose placeholder ground lies exactly at the sea's level, where the water stops short of the
    tile's edges (three north-east of Azshara): that ground showed as a thin line across the sea. It is sea floor."""
    flat = np.abs(h) < 0.01
    if np.isfinite(w).mean() < 0.5 or not flat.any(): return h, w, k
    cell = flat[:-1, :-1] & flat[1:, :-1] & flat[:-1, 1:] & flat[1:, 1:]; dry = cell & ~np.isfinite(w)
    if not dry.any(): return h, w, k
    return np.where(flat, -100, h).astype(h.dtype), np.where(dry, 0, w).astype(w.dtype), np.where(dry, 9, k).astype(k.dtype)
cache = {}
def tile(at):
    if at not in cache:
        f = ids.get((at[0] - DX, at[1] - DY))
        if not f: cache[at] = None
        else:
            h, w, k = adt.read(f[0])
            h, w, k = sunk(h, w, k)
            mini = np.asarray(Image.open(io.BytesIO(adt.tiles.casc(f[7]))).convert("RGB").resize((512, 512), Image.LANCZOS))
            w, k = bounds.sea_floor(h, w, k, mini)
            cache[at] = (h, w, k, mini)
    return cache[at]
made = None
MEND = True                 # placeholder mended by bounds.py; off when the terrain engine (synth.py) fills it instead
MELT = True
def use_bounds(x0, y0, x1, y1, P=None):
    """From now on, places with no terrain get made-up tiles (bounds.py) within this block and its margin."""
    global made
    made = bounds.Bounds(lambda at: real(at), x0, y0, x1, y1, P=P)
def real(at):
    return tile(at)
def any_tile(at):
    t = tile(at)
    if t is not None and made is not None:
        return made.mend(at, t) if MEND else t
    if t is None and made is not None:
        i, j = at[0] - made.x0, at[1] - made.y0
        if 0 <= i and 0 <= j and (j + 1) * bounds.R <= made.H.shape[0] and (i + 1) * bounds.R <= made.H.shape[1]:
            return made.tile(at)
    return t
def tidy_water(H, W, K, M):
    """Two fixes to a block's water. Sea that sea_floor made (kind 2) stays only where it joins the game's own water:
    a dry crater whose ground is burned black is no sea. And deep water under ground the minimap paints as land, not
    as water (the game's ocean runs on under some unplayable land), is dropped, so that land is drawn as land.
    Returns heights, water and kinds."""
    real = np.isfinite(W) & (K != 2)
    made = np.isfinite(W) & (K == 2)
    if made.any():
        keep = real.copy()
        for _ in range(512):
            grown = made & (np.roll(keep, 1, 0) | np.roll(keep, -1, 0) | np.roll(keep, 1, 1) | np.roll(keep, -1, 1)) & ~keep
            if not grown.any(): break
            keep |= grown
        drop = made & ~keep
        W = np.where(drop, np.nan, W).astype(np.float32); K = np.where(drop, 0, K).astype(np.uint16)
    n = W.shape[0]
    cell = M[:n * 4, :n * 4].astype(np.float32).reshape(n, 4, n, 4, 3).mean((1, 3))
    landish = (cell[..., 2] < cell[..., 0] + 4) & (cell.mean(2) > 70)        # sandy or green, not blue
    deep = np.isfinite(W) & (W - H[:n, :n] > 50)
    import look
    drop = deep & (look.blur(landish.astype(np.float32), 3) > 0.7)
    W = np.where(drop, np.nan, W).astype(np.float32); K = np.where(drop, 0, K).astype(np.uint16)
    # and its ground, far under the sea's level, is lifted just above it, so the land drawn there stands dry
    lift = np.pad(look.blur(drop.astype(np.float32), 4), ((0, 1), (0, 1)), mode="edge")
    H = (H * (1 - lift) + np.maximum(H, 6.0) * lift).astype(np.float32)
    return H, W, K

def block(x, y, n):
    """Tiles x..x+n-1, y..y+n-1 with a one-tile margin: heights, water, kinds, minimap."""
    m = n + 2
    H = np.full((m * 128 + 1,) * 2, np.nan, np.float32); W = np.full((m * 128,) * 2, np.nan, np.float32)
    K = np.zeros((m * 128,) * 2, np.uint16); M = np.zeros((m * 512, m * 512, 3), np.uint8)
    for j in range(m):
        for i in range(m):
            t = any_tile((x - 1 + i, y - 1 + j))
            if t is not None:
                r, q = j * 128, i * 128
                H[r:r + 129, q:q + 129] = t[0]; W[r:r + 128, q:q + 128] = t[1]; K[r:r + 128, q:q + 128] = t[2]; M[r * 4:r * 4 + 512, q * 4:q * 4 + 512] = t[3]
    # where the game has no tile at all is open sea (kind 9)
    none = np.isnan(H[:-1, :-1])
    W = np.where(none, 0.0, W).astype(np.float32); K = np.where(none, 9, K).astype(np.uint16)
    H = np.where(np.isnan(H), np.nanmin(H), H)
    H, W, K = tidy_water(H, W, K, M)
    if made is not None and MELT:
        H, M = bounds.melt_walls(H, M, (x - 1, y - 1), made.P, W)
    return H, W, K, M
