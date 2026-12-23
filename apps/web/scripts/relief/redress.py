"""Ground the game left bare because nobody walks there, dressed as the ground beside it (hires.py, after a block's own
textures are laid). Teldrassil's cliffs and the back of its rim show the plain dirt under everything: bark goes over it where
it is steep, grass where it is gentle, each as bright as the game's own nearby. Which dirt, which bark and grass, and where
(game tiles, from and to) are preset.json's "redress"."""
import json, os
import numpy as np
from PIL import Image
import cont, filltex, look


SIDE = 5              # chunks: the patch of the game's own ground taken as a pattern
_patch = {}


def patch(want, r, px, export):
    """The evenest patch of finished ground there is whose chunks all have these textures (exactly them, for bark): the game's
    own mix of them, as it lies on its land. Mirrored each way, so it repeats without a seam."""
    key = tuple(want), px
    if key not in _patch:
        best = None; c = px // 16
        for tx in range(*r["x"]):
            for ty in range(*r["y"]):
                f = filltex.tilesrc.ids.get((tx, ty)); p = os.path.join(export, "maps", cont.MAP, f"tex_{tx}_{ty}.png")
                if not f or not f[3] or not os.path.exists(p):
                    continue
                ok = np.array([set(want) == set(l) if want is r["steep"] else set(want) <= set(l) for l in filltex.layers(f[3])]).reshape(16, 16)
                spots = [(a, b) for a in range(17 - SIDE) for b in range(17 - SIDE) if ok[a:a + SIDE, b:b + SIDE].all()]
                if not spots:
                    continue
                im = Image.open(p).convert("RGB").resize((px, px), Image.LANCZOS)
                lo = np.asarray(im.resize((64, 64), Image.BOX)).astype(np.float32)
                for a, b in spots:
                    v = lo[a * 4:(a + SIDE) * 4, b * 4:(b + SIDE) * 4].std((0, 1)).sum()
                    if best is None or v < best[0]:
                        best = v, np.asarray(im.crop((b * c, a * c, (b + SIDE) * c, (a + SIDE) * c))).astype(np.float32)
        if best is None:
            _patch[key] = None
        else:
            q = best[1]; q = np.concatenate([q, q[::-1]], 0); _patch[key] = np.concatenate([q, q[:, ::-1]], 1)
    return _patch[key]


def tiled(p, px, at):
    """A patch laid over a tile, fixed to the world, and a second time shifted, the two mixed by a soft pattern, so that its
    repeats do not show."""
    import bounds
    n = p.shape[0]; ys, xs = np.arange(px) + int(at[1] * px), np.arange(px) + int(at[0] * px)
    a = p[np.ix_(ys % n, xs % n)]; b = p[np.ix_((ys + n // 3) % n, (xs + n * 2 // 5) % n)]
    yy, xx = np.mgrid[0:px:8, 0:px:8] / px
    w = bounds.fbm((xx + at[0]) * 7.0, (yy + at[1]) * 7.0, 3, 411) * 0.5 + 0.5
    w = np.asarray(Image.fromarray(np.clip((w - 0.44) / 0.12, 0, 1).astype(np.float32)).resize((px, px), Image.BILINEAR))[..., None]
    return a * (1 - w) + b * w


def redress(out, H, x, y, tiles, px, cid, export):
    """out: the block's picture (PIL), H its heights, its first tile x - 1, y - 1 on the grid; changed in place."""
    D = filltex.tilesrc.DX, filltex.tilesrc.DY
    rules = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "preset.json")))["continent"].get("redress", [])
    done = 0
    for r in [r for r in rules if r["continent"] == cid]:
        steep, flat, dirt = r["steep"], r["flat"], r["dirt"]
        for j in range(tiles):
            for i in range(tiles):
                gx, gy = x - 1 + i, y - 1 + j; t = gx - D[0], gy - D[1]
                f = filltex.tilesrc.ids.get(t)
                if not (r["x"][0] <= t[0] < r["x"][1] and r["y"][0] <= t[1] < r["y"][1]) or not f or not f[3]:
                    continue
                ls = filltex.layers(f[3]); one = lambda want: np.array([want(set(c)) for c in ls]).reshape(16, 16)
                # chunks of the dirt with nothing but bark over it, and those round them, where it is blended out
                bare = one(lambda c: dirt in c and not c - {dirt, *steep})
                if not bare.any():
                    continue
                grown = np.pad(bare, 1); grown = np.maximum.reduce([np.roll(np.roll(grown, a, 0), b, 1) for a in (-1, 0, 1) for b in (-1, 0, 1)])[1:-1, 1:-1]
                own = np.asarray(out.crop((i * px, j * px, (i + 1) * px, (j + 1) * px))).astype(np.float32)
                q = px // 4; small = np.asarray(Image.fromarray(own.astype(np.uint8)).resize((q, q), Image.BOX)).astype(np.float32)
                small = np.dstack([look.blur(small[..., k], q / 220) for k in range(3)])
                # the dirt by its colour: neither green nor pink (its own brightness is let vary)
                lum = small.mean(2) + 1; green = (small[..., 1] - small[..., 0]) / lum; pink = (small[..., 0] - small[..., 1]) / lum; blue = (small[..., 2] - small[..., 1]) / lum
                m = look.smooth(green, 0.13, 0.05) * look.smooth(pink, 0.20, 0.10) * look.smooth(blue, -0.04, -0.14)
                near = np.asarray(Image.fromarray(grown.astype(np.float32)).resize((q, q), Image.BILINEAR))
                m = look.blur(m * np.clip(near * 1.6, 0, 1), q / 300)
                m = np.asarray(Image.fromarray(m.astype(np.float32)).resize((px, px), Image.BILINEAR))[..., None]
                h = H[j * 128:(j + 1) * 128 + 1, i * 128:(i + 1) * 128 + 1].astype(np.float32)
                sy, sx = np.gradient(h, 533.333 / 128); s = look.blur(look.smooth(np.hypot(sx, sy)[:128, :128], 0.9, 1.7), 1.0)
                s = np.asarray(Image.fromarray(s.astype(np.float32)).resize((px, px), Image.BILINEAR))[..., None]
                bark, grass = patch(steep, r, px, export), patch(flat, r, px, export)
                if bark is None or grass is None:
                    continue
                bark, grass = tiled(bark, px, (gx, gy)), tiled(grass, px, (gx, gy))
                # (not the sea bed between the roots: only what stands well above it)
                up = look.smooth(np.asarray(Image.fromarray(h[:128, :128]).resize((px, px), Image.BILINEAR)), r["above"], r["above"] + 20)[..., None]
                m = m * up
                for x0, y0, x1, y1 in r.get("keep", []):            # (game tiles: Darnassus' lake bed and streets)
                    ty_, tx_ = (np.arange(px) + 0.5) / px + t[1], (np.arange(px) + 0.5) / px + t[0]
                    away = np.maximum(np.maximum(x0 - tx_, tx_ - x1)[None, :], np.maximum(y0 - ty_, ty_ - y1)[:, None])
                    m = m * np.clip(away / 0.03, 0, 1)[..., None].astype(np.float32)
                new = own * (1 - m) + (bark * s + grass * (1 - s)) * m
                out.paste(Image.fromarray(np.clip(new, 0, 255).astype(np.uint8)), (i * px, j * px)); done += float(m.mean())
    if done:
        print("bare ground dressed:", round(done, 2), "tiles")
