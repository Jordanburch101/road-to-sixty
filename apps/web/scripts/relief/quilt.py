"""Filling the game's placeholder ground with pieces of real ground: image quilting. The patch is covered in overlapping
squares, each copied from real land nearby (colour and the fine shape of its heights), chosen so its edges agree
with what is already laid, and blended into it. The broad shape of the heights stays the game's, smoothed over its
walls, so the made-up ground follows the land; the detail on it is real ground's."""
import numpy as np
from PIL import Image
import look, bounds

def placeholder_mask(H, W, M):
    """Every placeholder chunk of a block's land, at minimap pixels: flat or terraced chunks, the bands along straight
    walls, and plain-coloured chunks that touch either (plain colour alone is also calm water and smooth grass)."""
    n = H.shape[0] - 1
    tiles = n // 128
    sure = np.zeros((n // 8, n // 8), bool); plain = np.zeros_like(sure)
    for j in range(tiles):
        for i in range(tiles):
            h = H[j * 128:j * 128 + 129, i * 128:i * 128 + 129]; m = M[j * 512:(j + 1) * 512, i * 512:(i + 1) * 512]
            sure[j * 16:(j + 1) * 16, i * 16:(i + 1) * 16] = bounds.placeholder(h, m)
            plain[j * 16:(j + 1) * 16, i * 16:(i + 1) * 16] = bounds.plain(m)
    colour, height = bounds.seam_lines(H, M)
    walls = (colour[:n, :n] | height[:n, :n]).reshape(n // 8, 8, n // 8, 8).any((1, 3))
    sure |= walls
    # and the chunks right beside, so a patch's own edge goes too; and plain-coloured chunks joined to a patch, up
    # to four chunks out (further, plain colour is as likely smooth real ground)
    near = sure | np.roll(sure, 1, 0) | np.roll(sure, -1, 0) | np.roll(sure, 1, 1) | np.roll(sure, -1, 1)
    for _ in range(4):
        near |= plain & (np.roll(near, 1, 0) | np.roll(near, -1, 0) | np.roll(near, 1, 1) | np.roll(near, -1, 1))
    cells = np.repeat(np.repeat(near, 8, 0), 8, 1)
    land = (H[:n, :n] > 0.5) & np.isnan(W[:n, :n])
    cells &= land
    # Rounded: the chunks make a staircase outline, which would show as steps where made-up land meets real.
    # Blurred and cut again, the outline follows no grid; a little wider, so the old edge is inside it.
    px = np.asarray(Image.fromarray(cells.astype(np.uint8) * 255).resize((n * 4, n * 4), Image.BILINEAR)).astype(np.float32) / 255
    return look.blur(px, 24) > 0.3

def quilt(H, W, M, mask, patch=96, overlap=28, tries=80, seed=1, only=None, scale=28, strength=1.6):
    """M and the heights' fine shape, with mask filled by quilting from the rest of the land (not water, not mask)."""
    rng = np.random.default_rng(seed)
    S = M.shape[0]
    Hp = look.up(H[:-1, :-1], 4)[:S, :S]                         # heights at the minimap's pixels
    broad = look.blur(bounds.smooth_over(Hp.astype(np.float64), mask, 64), scale)
    fine = Hp - look.blur(Hp, scale)                               # the shape of the ground smaller than scale pixels
    wet = np.asarray(Image.fromarray((~np.isnan(W)).astype(np.uint8) * 255).resize((S, S), Image.NEAREST)) > 0
    source = ~mask & ~wet & (look.blur(mask.astype(np.float32), 20) < 0.02)
    # where a whole patch can be taken from: its every pixel source
    ok = look.blur(source.astype(np.float32), patch / 3) > 0.995
    ys, xs = np.nonzero(ok[patch:S - patch, patch:S - patch]); ys += patch; xs += patch
    if len(ys) == 0: return M, H
    feat = fine[..., None] * 6                                      # the shape of the ground only
    out = feat.copy(); laid = ~mask.copy()
    step = patch - overlap
    ramp = np.minimum(1, np.minimum(np.arange(patch), np.arange(patch)[::-1]) / overlap + 0.001)
    weight = np.minimum.outer(ramp, ramp)[..., None]
    y_lo, y_hi, x_lo, x_hi = only or (0, S, 0, S)          # (a window to fill, in pixels; the rest stays as it is)
    for y0 in range(max(0, y_lo - patch), min(S - patch, y_hi) + 1, step):
        for x0 in range(max(0, x_lo - patch), min(S - patch, x_hi) + 1, step):
            want = mask[y0:y0 + patch, x0:x0 + patch]
            if not want.any(): continue
            have = laid[y0:y0 + patch, x0:x0 + patch]
            target = out[y0:y0 + patch, x0:x0 + patch]
            pick = rng.integers(0, len(ys), tries)
            best, best_err = None, np.inf
            for k in pick:
                cy, cx = ys[k] - patch // 2, xs[k] - patch // 2
                cand = feat[cy:cy + patch, cx:cx + patch]
                if have.any():
                    err = ((cand - target) ** 2).sum(2)[have].mean()
                else:
                    err = rng.random()
                if err < best_err: best, best_err = cand, err
            w = weight * want[..., None] if have.any() else want[..., None].astype(np.float32)
            w = np.where(have[..., None], w, np.maximum(w, want[..., None] * 1.0))
            out[y0:y0 + patch, x0:x0 + patch] = target * (1 - w) + best * w
            laid[y0:y0 + patch, x0:x0 + patch] |= want
    soft = look.blur(mask.astype(np.float32), 6)[..., None]
    # The colour: the land around, spread in smoothly (the patch's own is placeholder), with a faint grain.
    small = np.asarray(Image.fromarray(M).resize((S // 8, S // 8), Image.BOX)).astype(np.float64)
    smask = np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).resize((S // 8, S // 8), Image.BOX)) > 20
    filled, _ = bounds._fill(small, ~smask, S)
    colour = np.asarray(Image.fromarray(np.clip(filled, 0, 255).astype(np.uint8)).resize((S, S), Image.BICUBIC)).astype(np.float32)
    colour = np.stack([look.blur(colour[..., i], 6) for i in range(3)], 2)
    M2 = np.clip(M * (1 - soft) + colour * soft, 0, 255).astype(np.uint8)
    newH = broad + out[..., 0] / 6 * strength
    Hp2 = Hp * (1 - soft[..., 0]) + newH * soft[..., 0]
    small = np.asarray(Image.fromarray(Hp2.astype(np.float32), "F").resize((S // 4, S // 4), Image.BOX))
    H2 = H.copy(); H2[:-1, :-1] = small; H2[-1, :-1] = small[-1]; H2[:, -1] = H2[:, -2]
    return M2, H2
